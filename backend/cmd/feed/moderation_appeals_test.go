package main

import (
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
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
	// Remove from a real report, keeping evidence private.
	hide := func(kind string, target int64) int64 {
		t.Helper()
		var reportID, decisionID int64
		if e = db.QueryRow(ctx, "INSERT INTO feed_reports(reporter_id,target_type,target_id,reason) VALUES($1,$2,$3,$4) RETURNING id", ids[1], kind, target, "sensitive reporter note "+names[1]).Scan(&reportID); e != nil {
			t.Fatal(e)
		}
		req(2, "PATCH", fmt.Sprintf("/api/feed/moderation/reports/%d", reportID), `{"decision":"remove","reason":"Policy violation"}`, 200)
		if e = db.QueryRow(ctx, "SELECT id FROM moderation_decisions WHERE target_type=$1 AND target_id=$2 AND restored_at IS NULL", kind, target).Scan(&decisionID); e != nil {
			t.Fatal(e)
		}
		return decisionID
	}
	decision := hide("post", id)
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
	req(0, "POST", api+"/appeal", `{"reason":"Please review"}`, 201)
	req(0, "POST", api+"/appeal", `{"reason":"second"}`, 409)
	req(0, "GET", queue, "", 403)
	req(2, "GET", queue, "", 200)
	req(2, "PATCH", review, `{"decision":"restore"}`, 403)
	req(3, "PATCH", review, `{"decision":"restore"}`, 200)
	req(3, "PATCH", review, `{"decision":"restore"}`, 409)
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
}
