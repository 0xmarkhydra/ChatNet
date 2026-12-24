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

func TestPostArchiveIntegration(t *testing.T) {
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
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "archive-fixture"
	var ids [3]int64
	var names, tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("pa_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	var id int64
	const text = "unique archive fixture"
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility,place_id,publish_location) VALUES($1,$2,'public','vn-01',$3::jsonb) RETURNING id", ids[0], text, `{"latitude":12.3,"longitude":45.6}`).Scan(&id); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM posts WHERE id=$1", id)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/posts": s.list, "GET /api/posts/{id}": s.detailPost, "PUT /api/posts/{id}/archive": s.setPostArchive,
		"PUT /api/posts/{id}/view": s.recordPostView, "GET /api/posts/{id}/insights": s.postInsights,
		"POST /api/posts/{id}/comments": s.addComment, "GET /api/posts/{id}/comments": s.listCommentPage,
		"POST /api/posts/{id}/repost": s.createRepost, "POST /api/posts/{id}/save": s.toggleSave,
		"POST /api/posts/{id}/reactions": s.react, "GET /api/feed/discover/posts": s.discoverPosts, "POST /api/posts/nearby": s.nearbyPosts,
		"GET /api/feed/places/{place}/posts": s.placePosts,
	} {
		mux.Handle(path, authx.CachedSessionMiddleware(secret, db, rdb, h))
	}
	s.registerSavedCollections(mux)
	base := fmt.Sprintf("/api/posts/%d", id)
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
	call(1, "PUT", base+"/view", `{"source":"search_share"}`, 204)
	call(1, "POST", base+"/comments", `{"content":"keep comment"}`, 201)
	call(1, "POST", base+"/reactions", `{"emoji":"👍"}`, 200)
	call(1, "POST", base+"/save", "", 200)
	var collection savedCollection
	if e = json.Unmarshal(call(1, "POST", "/api/feed/saved-collections", `{"name":"Saved fixture"}`, 201), &collection); e != nil {
		t.Fatal(e)
	}
	collPath := fmt.Sprintf("/api/feed/saved-collections/%d/posts/%d", collection.ID, id)
	call(1, "PUT", collPath, "", 204)
	var repost post
	if e = json.Unmarshal(call(1, "POST", base+"/repost", `{"kind":"quick","content":""}`, 201), &repost); e != nil {
		t.Fatal(e)
	}
	repostPath := fmt.Sprintf("/api/posts/%d", repost.ID)
	savedPath := fmt.Sprintf("/api/posts?scope=saved&collection=%d", collection.ID)
	has := func(raw []byte, ids ...int64) bool {
		t.Helper()
		var list []post
		if e := json.Unmarshal(raw, &list); e != nil {
			t.Fatal(e)
		}
		for _, p := range list {
			for _, id := range ids {
				if p.ID == id {
					return true
				}
			}
		}
		return false
	}
	checkCount := func(want int64) {
		t.Helper()
		var list []savedCollection
		if e := json.Unmarshal(call(1, "GET", "/api/feed/saved-collections", "", 200), &list); e != nil {
			t.Fatal(e)
		}
		for _, c := range list {
			if c.ID == collection.ID {
				if c.PostCount != want {
					t.Fatal("collection count", c.PostCount, want)
				}
				return
			}
		}
		t.Fatal("collection missing")
	}
	checkDiscovery := func(actor int, want bool) {
		t.Helper()
		for _, tc := range []struct{ m, p, b string }{{"GET", "/api/feed/discover/posts?q=unique%20archive%20fixture", ""}, {"GET", "/api/feed/places/vn-01/posts", ""}, {"POST", "/api/posts/nearby", `{"latitude":12.3,"longitude":45.6}`}} {
			var page struct {
				Items []struct{ ID int64 }
				Posts []struct{ ID int64 }
			}
			if e := json.Unmarshal(call(actor, tc.m, tc.p, tc.b, 200), &page); e != nil {
				t.Fatal(e)
			}
			found := false
			for _, p := range append(page.Items, page.Posts...) {
				if p.ID == id {
					found = true
				}
			}
			if found != want {
				t.Fatalf("%s actor%d found=%v want=%v", tc.p, actor, found, want)
			}
		}
	}
	if !has(call(1, "GET", savedPath, "", 200), id) {
		t.Fatal("saved before archive")
	}
	checkCount(1)
	checkDiscovery(0, true)
	checkDiscovery(2, true)
	before := call(0, "GET", base+"/insights", "", 200)
	call(1, "PUT", base+"/archive", `{"archived":true}`, 404)
	call(0, "PUT", base+"/archive", `{"archived":true}`, 200)
	call(0, "PUT", base+"/archive", `{"archived":true}`, 200)
	call(1, "GET", base, "", 404)
	call(1, "GET", base+"/comments", "", 404)
	call(1, "GET", repostPath, "", 404)
	call(2, "GET", repostPath, "", 404)
	call(1, "PUT", base+"/view", `{"source":"search_share"}`, 404)
	call(1, "POST", base+"/comments", `{"content":"must not be created"}`, 404)
	call(0, "POST", base+"/repost", `{"kind":"quick","content":""}`, 404)
	for actor := range ids {
		for _, path := range []string{"/api/posts", "/api/posts?q=unique%20archive%20fixture", "/api/posts?author=" + names[0], "/api/posts?scope=mine", "/api/posts?scope=following"} {
			if has(call(actor, "GET", path, "", 200), id, repost.ID) {
				t.Fatalf("archive leaked into %s actor%d", path, actor)
			}
		}
	}
	if has(call(1, "GET", savedPath, "", 200), id) {
		t.Fatal("saved archive leaked")
	}
	checkCount(0)
	checkDiscovery(0, false)
	checkDiscovery(2, false)
	if !has(call(0, "GET", "/api/posts?scope=archived", "", 200), id) || has(call(1, "GET", "/api/posts?scope=archived", "", 200), id) {
		t.Fatal("archive list scope")
	}
	var item post
	if e = json.Unmarshal(call(0, "GET", base, "", 200), &item); e != nil || !item.Archived || len(item.Comments) != 1 {
		t.Fatal("archived owner's post", e)
	}
	if after := call(0, "GET", base+"/insights", "", 200); string(after) != string(before) {
		t.Fatal("stats changed during archive", string(before), string(after))
	}
	call(0, "PUT", base+"/archive", `{"archived":false}`, 200)
	if !has(call(1, "GET", savedPath, "", 200), id) {
		t.Fatal("saved membership lost")
	}
	checkCount(1)
	checkDiscovery(2, true)
	call(2, "GET", repostPath, "", 200)
	if has(call(0, "GET", "/api/posts?scope=archived", "", 200), id) {
		t.Fatal("restored still archived")
	}
	if after := call(0, "GET", base+"/insights", "", 200); string(after) != string(before) {
		t.Fatal("stats changed on restore")
	}
}
