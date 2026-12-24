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
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSavedCollectionsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	var tokens [2]string
	for i := range ids {
		name := fmt.Sprintf("sc_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("saved-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	newPost := func(owner int, content string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,'public') RETURNING id", ids[owner], content).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	legacy := newPost(0, "legacy")
	shared := newPost(1, "shared")
	own := newPost(0, "own")
	exec("INSERT INTO saved_posts(user_id,post_id) VALUES($1,$2)", ids[0], legacy)
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	const base = "/api/feed/saved-collections"
	for path, h := range map[string]http.HandlerFunc{"GET " + base: s.listSavedCollections, "POST " + base: s.changeSavedCollection, "PATCH " + base + "/{id}": s.changeSavedCollection, "DELETE " + base + "/{id}": s.changeSavedCollection, "PUT " + base + "/{id}/posts/{postId}": s.changeSavedCollectionPost, "DELETE " + base + "/{id}/posts/{postId}": s.changeSavedCollectionPost, "GET /api/posts": s.list, "POST /api/posts/{id}/save": s.toggleSave} {
		mux.Handle(path, authx.Middleware("saved-test", h))
	}
	request := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := request(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	create := func(name string) int64 {
		t.Helper()
		var c savedCollection
		if err := json.Unmarshal(call(0, "POST", base, fmt.Sprintf(`{"name":%q}`, name), 201), &c); err != nil || c.ID <= 0 || c.PostCount != 0 {
			t.Fatalf("created %+v %v", c, err)
		}
		return c.ID
	}
	collection := func(id int64) string { return fmt.Sprintf("%s/%d", base, id) }
	item := func(id, post int64) string { return fmt.Sprintf("%s/posts/%d", collection(id), post) }
	saved := func(actor int, id int64) map[int64]bool {
		t.Helper()
		path := "/api/posts?scope=saved&limit=100"
		if id != 0 {
			path += fmt.Sprintf("&collection=%d", id)
		}
		var items []post
		if err := json.Unmarshal(call(actor, "GET", path, "", 200), &items); err != nil {
			t.Fatal(err)
		}
		result := map[int64]bool{}
		for _, p := range items {
			result[p.ID] = true
		}
		return result
	}
	counts := func() map[int64]int64 {
		t.Helper()
		var items []savedCollection
		if err := json.Unmarshal(call(0, "GET", base, "", 200), &items); err != nil {
			t.Fatal(err)
		}
		out := map[int64]int64{}
		for _, c := range items {
			out[c.ID] = c.PostCount
		}
		return out
	}
	check := func(got map[int64]bool, want ...int64) {
		t.Helper()
		if len(got) != len(want) {
			t.Fatalf("items %v want %v", got, want)
		}
		for _, id := range want {
			if !got[id] {
				t.Fatalf("missing %d: %v", id, got)
			}
		}
	}
	check(saved(0, 0), legacy)
	a, b := create("  Trips  "), create("Work")
	call(0, "POST", base, `{"name":"trips"}`, 409)
	call(0, "POST", base, `{"name":""}`, 400)
	call(0, "POST", base, fmt.Sprintf(`{"name":%q}`, strings.Repeat("x", 61)), 400)
	call(0, "PATCH", collection(a), `{"name":"WORK"}`, 409)
	call(0, "PATCH", collection(a), `{"name":"Travel"}`, 200)
	call(1, "PATCH", collection(a), `{"name":"stolen"}`, 404)
	call(1, "DELETE", collection(a), "", 404)
	call(1, "PUT", item(a, shared), "", 404)
	call(1, "DELETE", item(a, shared), "", 404)
	call(1, "GET", fmt.Sprintf("/api/posts?scope=saved&collection=%d", a), "", 404)
	call(0, "GET", fmt.Sprintf("/api/posts?scope=public&collection=%d", a), "", 400)
	call(0, "PUT", item(a, shared), "", 204)
	call(0, "PUT", item(a, shared), "", 204)
	call(0, "PUT", item(b, shared), "", 204)
	call(0, "PUT", item(a, own), "", 204)
	check(saved(0, a), shared, own)
	check(saved(0, b), shared)
	check(saved(0, 0), legacy, shared, own)
	if c := counts(); c[a] != 2 || c[b] != 1 {
		t.Fatalf("counts %v", c)
	}
	exec("UPDATE posts SET visibility='private' WHERE id=$1", shared)
	call(0, "PUT", item(a, shared), "", 404)
	check(saved(0, a), own)
	check(saved(0, b))
	if c := counts(); c[a] != 1 || c[b] != 0 {
		t.Fatalf("hidden counts %v", c)
	}
	exec("UPDATE posts SET visibility='public' WHERE id=$1", shared)
	check(saved(0, b), shared)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	check(saved(0, a), own)
	if c := counts(); c[a] != 1 || c[b] != 0 {
		t.Fatalf("blocked counts %v", c)
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	call(0, "DELETE", item(a, shared), "", 204)
	check(saved(0, a), own)
	check(saved(0, b), shared)
	call(0, "PUT", item(a, shared), "", 204)
	call(0, "POST", fmt.Sprintf("/api/posts/%d/save", shared), "", 200)
	check(saved(0, a), own)
	check(saved(0, b))
	check(saved(0, 0), legacy, own)
	call(0, "DELETE", collection(a), "", 204)
	check(saved(0, 0), legacy, own)
	call(0, "GET", fmt.Sprintf("/api/posts?scope=saved&collection=%d", a), "", 404)
	for i := 1; i < 49; i++ {
		create(fmt.Sprintf("Other %d", i))
	}
	start := make(chan struct{})
	results := make(chan int, 2)
	for i := range 2 {
		go func(i int) { <-start; results <- request(0, "POST", base, fmt.Sprintf(`{"name":"Race %d"}`, i)).Code }(i)
	}
	close(start)
	success, conflicts := 0, 0
	for range 2 {
		switch code := <-results; code {
		case 201:
			success++
		case 409:
			conflicts++
		default:
			t.Fatalf("limit race %d", code)
		}
	}
	if success != 1 || conflicts != 1 || len(counts()) != 50 {
		t.Fatalf("limit success=%d conflicts=%d", success, conflicts)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	check(saved(0, 0), legacy, own)
}
