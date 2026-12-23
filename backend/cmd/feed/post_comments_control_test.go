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
	db, e := pgxpool.New(ctx, dsn)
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
	var tokens [2]string
	for i := range ids {
		name := fmt.Sprintf("cc_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		if _, e = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sid); e != nil {
			t.Fatal(e)
		}
		tokens[i], e = authx.Sign(secret, ids[i], name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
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
	req := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := req(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	const off = `{"enabled":false}`
	const on = `{"enabled":true}`
	raw := call(1, "POST", comments, `{"content":"old comment"}`, 201)
	var p post
	if e = json.Unmarshal(raw, &p); e != nil || !p.CommentsEnabled || len(p.Comments) != 1 {
		t.Fatal("initial comment failed", e)
	}
	call(1, "PUT", setting, off, 404)
	call(0, "PUT", setting, `{}`, 400)
	// Hold the owner row as a concurrent setting change does; the pending
	// comment must observe the new disabled flag when the transaction commits.
	tx, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer tx.Rollback(ctx)
	if _, e = tx.Exec(ctx, "UPDATE posts SET comments_enabled=false WHERE id=$1", id); e != nil {
		t.Fatal(e)
	}
	result := make(chan *httptest.ResponseRecorder, 1)
	go func() { result <- req(1, "POST", comments, `{"content":"racing comment"}`) }()
	time.Sleep(100 * time.Millisecond)
	select {
	case w := <-result:
		t.Fatalf("comment did not wait for setting lock: %d %s", w.Code, w.Body.String())
	default:
	}
	if e = tx.Commit(ctx); e != nil {
		t.Fatal(e)
	}
	if w := <-result; w.Code != 403 {
		t.Fatalf("racing comment got %d %s", w.Code, w.Body.String())
	}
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
	call(1, "POST", comments, `{"content":"new comment"}`, 201)
	raw = call(1, "GET", base, "", 200)
	if e = json.Unmarshal(raw, &p); e != nil || !p.CommentsEnabled || len(p.Comments) != 2 {
		t.Fatal("re-enable failed", e)
	}
}
