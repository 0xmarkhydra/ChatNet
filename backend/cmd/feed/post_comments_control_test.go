package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestPostCommentsControlIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	app := "comment_control_" + uuid.NewString()
	cfg.ConnConfig.RuntimeParams["application_name"] = app
	cfg.MaxConns = 4
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "comments-control-fixture"
	var ids [2]int64
	var tokens, sessions [2]string
	for i := range ids {
		name := fmt.Sprintf("cc_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		sessions[i] = sid
		if _, e = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sid); e != nil {
			t.Fatal(e)
		}
		tokens[i], e = authx.Sign(secret, ids[i], name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	firstBucket := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for bucket := firstBucket; bucket <= end; bucket++ {
				owned = append(owned, fmt.Sprintf("chatnet:rate:feed:comment:%d:%d", bucket, uid))
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(firstBucket)...).Result(); err != nil || n != 0 {
		t.Fatal("comment control fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("comment control fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("comment control fixture keys remain", err)
		}
	}()
	var id int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'comment control fixture','public') RETURNING id", ids[0]).Scan(&id); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM posts WHERE id=$1", id)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{"GET /api/posts/{id}": s.detailPost, "GET /api/posts": s.list, "POST /api/posts/nearby": s.nearbyPosts, "POST /api/posts/{id}/comments": s.addComment, "PUT /api/posts/{id}/comments/settings": s.setPostComments} {
		mux.Handle(path, authx.CachedSessionMiddleware(secret, db, rdb, h))
	}
	base := fmt.Sprintf("/api/posts/%d", id)
	comments := base + "/comments"
	setting := comments + "/settings"
	req := func(actor int, method, path, body string, key ...string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		if len(key) > 0 {
			r.Header.Set("Idempotency-Key", key[0])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int, key ...string) []byte {
		t.Helper()
		w := req(actor, method, path, body, key...)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	channels := []string{authx.UserChannel(ids[0]), authx.UserChannel(ids[1])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	checkEvents := func(want bool) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "comment-control-fixture-" + uuid.NewString()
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
			if !want || seen || msg.Channel != channels[0] || msg.Payload != `{"type":"feed.notification.updated","conversationId":0}` {
				t.Fatal("unexpected or duplicate comment notification")
			}
			seen = true
		}
		if seen != want {
			t.Fatal("missing owner notification")
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'post',(SELECT to_jsonb(p) FROM posts p WHERE id=$1),
 'comments',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY id),'[]') FROM comments c WHERE post_id=$1),
 'activity',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM activity_notifications a WHERE post_id=$1),
 'receipts',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY idempotency_key),'[]') FROM feed_create_receipts r WHERE user_id=$2 AND operation=$3))::text`, id, ids[1], fmt.Sprintf("comment:%d", id)).Scan(&state)
		if err != nil {
			t.Fatal(err)
		}
		return state
	}
	exec := func(query string) {
		t.Helper()
		if _, err := db.Exec(ctx, query); err != nil {
			t.Fatal(err)
		}
	}
	withCommitFault := func(table, change, predicate string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("comment_control_fault_%d", id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture comment commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		attempt()
	}
	const off = `{"enabled":false}`
	const on = `{"enabled":true}`
	raw := call(1, "POST", comments, `{"content":"old comment"}`, 201)
	var p post
	if e = json.Unmarshal(raw, &p); e != nil || !p.CommentsEnabled || len(p.Comments) != 1 {
		t.Fatal("initial comment failed", e)
	}
	checkEvents(true)
	call(1, "PUT", setting, off, 404)
	call(0, "PUT", setting, `{}`, 400)
	// Hold the owner row as a concurrent setting change does; the pending
	// comment must observe the new disabled flag when the transaction commits.
	tx, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer tx.Rollback(ctx)
	var holder int
	if e = tx.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); e != nil {
		t.Fatal(e)
	}
	if _, e = tx.Exec(ctx, "UPDATE posts SET comments_enabled=false WHERE id=$1", id); e != nil {
		t.Fatal(e)
	}
	result := make(chan *httptest.ResponseRecorder, 1)
	go func() { result <- req(1, "POST", comments, `{"content":"racing comment"}`) }()
	// Observe the actual blocked SELECT rather than assuming the goroutine
	// reached it after a fixed delay.
	wait, stop := context.WithTimeout(ctx, 5*time.Second)
	defer stop()
	for {
		select {
		case w := <-result:
			t.Fatalf("comment did not wait for setting lock: %d", w.Code)
		default:
		}
		var blocked bool
		if e = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity a WHERE a.application_name=$1 AND $2=ANY(pg_blocking_pids(a.pid)) AND a.query LIKE '%SELECT p.comments_enabled%')`, app, holder).Scan(&blocked); e != nil {
			t.Fatal(e)
		}
		if blocked {
			break
		}
		select {
		case <-wait.Done():
			t.Fatal("comment did not reach actual post row lock")
		case <-time.After(5 * time.Millisecond):
		}
	}
	if e = tx.Commit(ctx); e != nil {
		t.Fatal(e)
	}
	select {
	case w := <-result:
		if w.Code != 403 {
			t.Fatalf("racing comment got %d", w.Code)
		}
	case <-ctx.Done():
		t.Fatal("racing comment timed out")
	}
	checkEvents(false)
	call(0, "PUT", setting, off, 200)
	call(1, "POST", comments, `{"content":"blocked"}`, 403)
	call(0, "POST", comments, `{"content":"owner blocked too"}`, 403)
	raw = call(1, "GET", base, "", 200)
	if e = json.Unmarshal(raw, &p); e != nil || p.CommentsEnabled || len(p.Comments) != 1 || p.Comments[0].Content != "old comment" {
		t.Fatal("old comments not visible", e)
	}
	var list []post
	if e = json.Unmarshal(call(1, "GET", "/api/posts?limit=100", "", 200), &list); e != nil {
		t.Fatal(e)
	}
	found := false
	for _, v := range list {
		if v.ID == id {
			found = true
			if v.CommentsEnabled {
				t.Fatal("feed setting stale")
			}
		}
	}
	if !found {
		t.Fatal("post missing")
	}
	if _, e = db.Exec(ctx, "UPDATE posts SET publish_location=$2::jsonb WHERE id=$1", id, `{"latitude":12.3,"longitude":45.6}`); e != nil {
		t.Fatal(e)
	}
	var nearby struct{ Posts []nearbyPost }
	if e = json.Unmarshal(call(1, "POST", "/api/posts/nearby", `{"latitude":12.3,"longitude":45.6}`, 200), &nearby); e != nil {
		t.Fatal(e)
	}
	found = false
	for _, v := range nearby.Posts {
		if v.ID == id {
			found = true
			if v.CommentsEnabled {
				t.Fatal("nearby setting stale")
			}
		}
	}
	if !found {
		t.Fatal("nearby post missing")
	}
	before := snapshot()
	withCommitFault("posts", "UPDATE", fmt.Sprintf("NEW.id=%d AND NEW.comments_enabled AND NOT OLD.comments_enabled", id), func() {
		call(0, "PUT", setting, on, 503)
		if snapshot() != before {
			t.Fatal("failed setting changed durable data")
		}
		call(1, "POST", comments, `{"content":"still disabled"}`, 403)
		checkEvents(false)
	})
	call(0, "PUT", setting, on, 200)
	if e = json.Unmarshal(call(1, "POST", "/api/posts/nearby", `{"latitude":12.3,"longitude":45.6}`, 200), &nearby); e != nil {
		t.Fatal(e)
	}
	found = false
	for _, v := range nearby.Posts {
		if v.ID == id {
			found = true
			if !v.CommentsEnabled {
				t.Fatal("nearby setting not restored")
			}
		}
	}
	if !found {
		t.Fatal("nearby post missing")
	}
	before = snapshot()
	key := uuid.NewString()
	const body = `{"content":"new comment"}`
	withCommitFault("activity_notifications", "INSERT", fmt.Sprintf("NEW.post_id=%d AND NEW.kind='comment' AND NEW.actor_id=%d", id, ids[1]), func() {
		raw := call(1, "POST", comments, body, 500, key)
		if !strings.Contains(string(raw), "cannot save comment") || snapshot() != before {
			t.Fatal("failed comment commit changed persistent data or wrong failure phase")
		}
		checkEvents(false)
	})
	call(1, "POST", comments, body, 201, key)
	checkEvents(true)
	committed := snapshot()
	var commentID int64
	if err := db.QueryRow(ctx, "SELECT id FROM comments WHERE post_id=$1 AND user_id=$2 AND content='new comment'", id, ids[1]).Scan(&commentID); err != nil {
		t.Fatal(err)
	}
	var receipts, notices int
	if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM feed_create_receipts WHERE user_id=$1 AND operation=$2 AND idempotency_key=$3 AND resource_id=$4),(SELECT count(*) FROM activity_notifications WHERE post_id=$5 AND user_id=$6 AND actor_id=$1 AND kind='comment' AND comment_id=$4 AND event_id=$4)`, ids[1], fmt.Sprintf("comment:%d", id), key, commentID, id, ids[0]).Scan(&receipts, &notices); err != nil || receipts != 1 || notices != 1 {
		t.Fatal("retry receipt or notification incorrect", err)
	}
	call(1, "POST", comments, body, 201, key)
	call(1, "POST", comments, `{"content":"changed comment"}`, 409, key)
	if snapshot() != committed {
		t.Fatal("replay changed durable comment or notification")
	}
	checkEvents(false)
	raw = call(1, "GET", base, "", 200)
	if e = json.Unmarshal(raw, &p); e != nil || !p.CommentsEnabled || len(p.Comments) != 2 {
		t.Fatal("re-enable failed", e)
	}
}
