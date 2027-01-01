package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestModerationAppealsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "appeal-fixture"
	var ids [4]int64
	var names, tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("appeal_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i])
		if e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO feed_moderators(user_id) VALUES($1),($2)", ids[2], ids[3])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{
		"GET /api/posts": s.list, "GET /api/posts/{id}": s.detailPost, "PUT /api/posts/{id}/archive": s.setPostArchive,
		"PATCH /api/feed/moderation/reports/{id}": s.reviewModerationReport, "GET /api/feed/mentions": s.listPostMentions,
		"GET /api/feed/moderation/decisions/{id}": s.myModerationDecision, "GET /api/feed/moderation/decisions": s.myModerationDecisions,
		"POST /api/feed/moderation/decisions/{id}/appeal": s.submitModerationAppeal,
		"GET /api/feed/moderation/appeals":                s.moderationAppealQueue, "PATCH /api/feed/moderation/appeals/{id}": s.resolveModerationAppeal,
		"GET /api/stories": s.listStories,
	} {
		mux.Handle(pattern, authx.Middleware(secret, h))
	}
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%d %s %s got%d want%d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		if strings.HasPrefix(path, "/api/feed/moderation/decisions") && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("decision response must not be cached")
		}
		return w.Body.String()
	}
	post := func() int64 {
		t.Helper()
		var id int64
		if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'appeal fixture content','public') RETURNING id", ids[0]).Scan(&id); e != nil {
			t.Fatal(e)
		}
		return id
	}
	id := post()
	var commentID int64
	if e = db.QueryRow(ctx, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'kept comment') RETURNING id", id, ids[1]).Scan(&commentID); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO post_likes(post_id,user_id) VALUES($1,$2)", id, ids[1])
	exec("INSERT INTO comment_likes(comment_id,user_id) VALUES($1,$2)", commentID, ids[0])
	exec("INSERT INTO saved_posts(post_id,user_id) VALUES($1,$2)", id, ids[1])
	contentState := func(withVersion bool) string {
		t.Helper()
		var out string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'post',(SELECT CASE WHEN $2 THEN to_jsonb(p) ELSE to_jsonb(p)-'version' END FROM posts p WHERE id=$1),
 'comments',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY id),'[]') FROM comments c WHERE post_id=$1),
 'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY user_id),'[]') FROM post_likes l WHERE post_id=$1),
 'commentLikes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l.comment_id,l.user_id),'[]') FROM comment_likes l JOIN comments c ON c.id=l.comment_id WHERE c.post_id=$1),
 'saves',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY user_id),'[]') FROM saved_posts s WHERE post_id=$1))::text`, id, withVersion).Scan(&out); err != nil {
			t.Fatal(err)
		}
		return out
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'reports',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY id),'[]') FROM feed_reports r WHERE target_type='post' AND target_id=$1),
 'decisions',(SELECT COALESCE(jsonb_agg(to_jsonb(d) ORDER BY id),'[]') FROM moderation_decisions d WHERE target_type='post' AND target_id=$1))::text`, id).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return contentState(true) + state
	}
	channels := make([]string, len(ids))
	for i, uid := range ids {
		channels[i] = authx.UserChannel(uid)
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	checkEvents := func(actor int) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "moderation-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d err=%v", n, err)
		}
		seen := false
		for {
			msg, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if msg.Channel == channels[0] && msg.Payload == marker {
				break
			}
			if actor < 0 || seen || msg.Channel != channels[actor] || msg.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
				t.Fatal("unexpected or duplicate moderation notification")
			}
			seen = true
		}
		if seen != (actor >= 0) {
			t.Fatal("missing author moderation notification")
		}
	}
	withCommitFault := func(change, predicate string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("appeal_commit_fixture_%d", id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture moderation commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON moderation_decisions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON moderation_decisions")
		attempt()
	}
	original := contentState(false)
	var originalVersion int64
	if err := db.QueryRow(ctx, "SELECT version FROM posts WHERE id=$1", id).Scan(&originalVersion); err != nil {
		t.Fatal(err)
	}
	// Remove from a real report, keeping evidence private.
	hide := func(kind string, target int64) int64 {
		t.Helper()
		var reportID, decisionID int64
		if e = db.QueryRow(ctx, "INSERT INTO feed_reports(reporter_id,target_type,target_id,reason) VALUES($1,$2,$3,$4) RETURNING id", ids[1], kind, target, "sensitive reporter note "+names[1]).Scan(&reportID); e != nil {
			t.Fatal(e)
		}
		reportPath := fmt.Sprintf("/api/feed/moderation/reports/%d", reportID)
		const remove = `{"decision":"remove","reason":"Policy violation"}`
		if kind == "post" && target == id {
			before := snapshot()
			withCommitFault("INSERT", fmt.Sprintf("NEW.target_type='post' AND NEW.target_id=%d", id), func() {
				raw := req(2, "PATCH", reportPath, remove, 500)
				if !strings.Contains(raw, "cannot save moderation decision") || snapshot() != before {
					t.Fatal("failed removal changed content/report/decision or wrong failure phase")
				}
				req(0, "GET", fmt.Sprintf("/api/posts/%d", id), "", 200)
				req(1, "GET", fmt.Sprintf("/api/posts/%d", id), "", 200)
				checkEvents(-1)
			})
		}
		req(2, "PATCH", reportPath, remove, 200)
		if e = db.QueryRow(ctx, "SELECT id FROM moderation_decisions WHERE target_type=$1 AND target_id=$2 AND restored_at IS NULL", kind, target).Scan(&decisionID); e != nil {
			t.Fatal(e)
		}
		return decisionID
	}
	decision := hide("post", id)
	checkEvents(0)
	path := fmt.Sprintf("/api/posts/%d", id)
	req(0, "GET", path, "", 404)
	req(1, "GET", path, "", 404)
	req(0, "PUT", path+"/archive", `{"archived":false}`, 404)
	if got := req(0, "GET", "/api/posts?scope=archived", "", 200); strings.Contains(got, "appeal fixture content") {
		t.Fatal("removed post leaked in archive")
	}
	notice := req(0, "GET", "/api/feed/mentions", "", 200)
	if !strings.Contains(notice, "moderation_removed") || !strings.Contains(notice, "Policy violation") || strings.Contains(notice, names[1]) || strings.Contains(notice, "sensitive reporter note") {
		t.Fatal("invalid author notice", notice)
	}
	api := fmt.Sprintf("/api/feed/moderation/decisions/%d", decision)
	queue := "/api/feed/moderation/appeals"
	review := fmt.Sprintf("%s/%d", queue, decision)
	req(1, "GET", api, "", 404)
	req(1, "POST", api+"/appeal", `{"reason":"not mine"}`, 404)
	req(0, "GET", api, "", 200)
	before := snapshot()
	withCommitFault("UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.appeal_state='pending'", decision), func() {
		req(0, "POST", api+"/appeal", `{"reason":"Please review"}`, 503)
		if snapshot() != before {
			t.Fatal("failed appeal changed durable state")
		}
		req(1, "GET", path, "", 404)
		checkEvents(-1)
	})
	req(0, "POST", api+"/appeal", `{"reason":"Please review"}`, 201)
	checkEvents(-1)
	req(0, "POST", api+"/appeal", `{"reason":"second"}`, 409)
	req(0, "GET", queue, "", 403)
	req(2, "GET", queue, "", 200)
	req(2, "PATCH", review, `{"decision":"restore"}`, 403)
	before = snapshot()
	withCommitFault("UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.appeal_state='restored'", decision), func() {
		req(3, "PATCH", review, `{"decision":"restore"}`, 503)
		if snapshot() != before {
			t.Fatal("failed restoration changed content or decision")
		}
		req(0, "GET", path, "", 404)
		req(1, "GET", path, "", 404)
		checkEvents(-1)
	})
	req(3, "PATCH", review, `{"decision":"restore"}`, 200)
	checkEvents(0)
	if contentState(false) != original {
		t.Fatal("restoration altered original content or engagement")
	}
	var restoredVersion int64
	if err := db.QueryRow(ctx, "SELECT version FROM posts WHERE id=$1", id).Scan(&restoredVersion); err != nil || restoredVersion != originalVersion+2 {
		t.Fatal("removal and restoration must each advance the post version", err)
	}
	req(3, "PATCH", review, `{"decision":"restore"}`, 409)
	checkEvents(-1)
	if err := sub.Close(); err != nil {
		t.Fatal(err)
	}
	body := req(1, "GET", path, "", 200)
	if !strings.Contains(body, "kept comment") || !strings.Contains(body, "appeal fixture content") {
		t.Fatal("post or comment lost", body)
	}
	var likes, comments, saves int
	if e = db.QueryRow(ctx, "SELECT (SELECT count(*) FROM post_likes WHERE post_id=$1),(SELECT count(*) FROM comments WHERE post_id=$1),(SELECT count(*) FROM saved_posts WHERE post_id=$1)", id).Scan(&likes, &comments, &saves); e != nil || likes != 1 || comments != 1 || saves != 1 {
		t.Fatal("engagement lost", likes, comments, saves, e)
	}
	if got := req(0, "GET", api, "", 200); !strings.Contains(got, `"appealState":"restored"`) {
		t.Fatal(got)
	}
	// Existing post comments and story visibility are also recoverable.
	cid := hide("comment", commentID)
	if got := req(0, "GET", path, "", 200); strings.Contains(got, "kept comment") {
		t.Fatal("removed comment leaked")
	}
	ca := fmt.Sprintf("/api/feed/moderation/decisions/%d/appeal", cid)
	req(1, "POST", ca, `{"reason":"Review comment"}`, 201)
	req(3, "PATCH", fmt.Sprintf("%s/%d", queue, cid), `{"decision":"restore"}`, 200)
	if got := req(0, "GET", path, "", 200); !strings.Contains(got, "kept comment") {
		t.Fatal("comment restoration lost")
	}
	var storyID int64
	if e = db.QueryRow(ctx, "INSERT INTO stories(user_id,kind,text_content,text_background,expires_at) VALUES($1,'text','appeal story','berry',NOW()+INTERVAL '1 hour') RETURNING id", ids[0]).Scan(&storyID); e != nil {
		t.Fatal(e)
	}
	sd := hide("story", storyID)
	if got := req(0, "GET", "/api/stories?includeText=true", "", 200); strings.Contains(got, "appeal story") {
		t.Fatal("story leaked")
	}
	req(0, "POST", fmt.Sprintf("/api/feed/moderation/decisions/%d/appeal", sd), `{"reason":"Review story"}`, 201)
	req(3, "PATCH", fmt.Sprintf("%s/%d", queue, sd), `{"decision":"restore"}`, 200)
	if got := req(0, "GET", "/api/stories?includeText=true", "", 200); !strings.Contains(got, "appeal story") {
		t.Fatal("story restoration missing")
	}
	expired := hide("post", post())
	exec("UPDATE moderation_decisions SET created_at=NOW()-INTERVAL '31 days' WHERE id=$1", expired)
	req(0, "POST", fmt.Sprintf("/api/feed/moderation/decisions/%d/appeal", expired), `{"reason":"Late"}`, 409)
	single := hide("post", post())
	req(0, "POST", fmt.Sprintf("/api/feed/moderation/decisions/%d/appeal", single), `{"reason":"Only reviewer"}`, 201)
	exec("DELETE FROM feed_moderators WHERE user_id=$1", ids[3])
	// Other tests may leave moderators temporarily, so assert the exception by checking actual count.
	var count int
	if e = db.QueryRow(ctx, "SELECT count(*) FROM feed_moderators").Scan(&count); e != nil {
		t.Fatal(e)
	}
	want := 403
	if count == 1 {
		want = 200
	}
	req(2, "PATCH", fmt.Sprintf("%s/%d", queue, single), `{"decision":"keep"}`, want)
	const decisions = "/api/feed/moderation/decisions"
	page := func(actor int, query string, next int64, expected ...int64) {
		t.Helper()
		raw := req(actor, "GET", decisions+query, "", 200)
		var result struct {
			Decisions  []moderationDecision
			NextBefore *int64
		}
		if err := json.Unmarshal([]byte(raw), &result); err != nil || result.Decisions == nil {
			t.Fatal("invalid decisions envelope", err)
		}
		got := make([]int64, 0, len(result.Decisions))
		for _, d := range result.Decisions {
			got = append(got, d.ID)
		}
		if !slices.Equal(got, expected) || (next == 0 && result.NextBefore != nil) || (next != 0 && (result.NextBefore == nil || *result.NextBefore != next)) {
			t.Fatal("unexpected decision IDs or cursor")
		}
		for _, forbidden := range []string{"sensitive reporter note", "reporterId", "reporter_id", names[1]} {
			if strings.Contains(raw, forbidden) {
				t.Fatal("reporter identity or private report content leaked")
			}
		}
	}
	page(0, "?limit=2", expired, single, expired)
	page(0, fmt.Sprintf("?limit=2&before=%d", expired), 0, sd, decision)
	page(0, fmt.Sprintf("?limit=2&before=%d", decision), 0)
	page(1, "?limit=1", 0, cid)
	page(2, "", 0)
	page(3, "", 0)
	for _, query := range []string{"?limit=0", "?limit=51", "?before=0", "?before=not-an-id"} {
		req(0, "GET", decisions+query, "", 400)
	}
}
