package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestPostInsightsIntegration(t *testing.T) {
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
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "insights-fixture"
	var ids [4]int64
	var tokens, sessions [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("insights_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		sessions[i] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name+"-fixture", ids[i], sid)
		tokens[i], e = authx.Sign(secret, ids[i], name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	start := time.Now().Unix() / 60
	keys := func(end int64) []string {
		var owned []string
		for i, uid := range ids {
			owned = append(owned, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sessions[i]))
			for bucket := start; bucket <= end; bucket++ {
				owned = append(owned, fmt.Sprintf("chatnet:rate:feed:post-view:%d:%d", bucket, uid))
			}
		}
		return owned
	}
	if n, err := rdb.Exists(ctx, keys(start)...).Result(); err != nil || n != 0 {
		t.Fatal("post insights fixture keys occupied", err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(time.Now().Unix() / 60)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error("post insights fixture cleanup", err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("post insights fixture keys remain", err)
		}
	}()
	var id int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'insights fixture','public') RETURNING id", ids[0]).Scan(&id); e != nil {
		t.Fatal(e)
	}
	defer db.Exec(context.Background(), "DELETE FROM posts WHERE id=$1", id)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	mux.Handle("PUT /api/posts/{id}/view", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.recordPostView)))
	mux.Handle("GET /api/posts/{id}/insights", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.postInsights)))
	view := fmt.Sprintf("/api/posts/%d/view", id)
	stats := fmt.Sprintf("/api/posts/%d/insights", id)
	req := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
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
	const friends = `{"source":"friends_following"}`
	const travel = `{"source":"travel_community"}`
	const search = `{"source":"search_share"}`
	call(-1, "PUT", view, friends, 401)
	call(0, "PUT", view, friends, 204)
	call(1, "PUT", view, `{"source":"invalid"}`, 400)
	var wg sync.WaitGroup
	results := make(chan int, 8)
	for i := 0; i < 8; i++ {
		wg.Add(1)
		go func() { defer wg.Done(); results <- req(1, "PUT", view, friends).Code }()
	}
	wg.Wait()
	close(results)
	for status := range results {
		if status != 204 {
			t.Fatal("concurrent view", status)
		}
	}
	call(1, "PUT", view, travel, 204)
	call(2, "PUT", view, travel, 204)
	call(3, "PUT", view, search, 204)
	exec("INSERT INTO post_views(post_id,viewer_id,view_day,source) VALUES($1,$2,(NOW() AT TIME ZONE 'UTC')::date-1,'search_share')", id, ids[1])
	call(1, "GET", stats, "", 404)
	if w := req(0, "GET", stats, ""); w.Code != 200 {
		t.Fatal(w.Body.String())
	} else {
		var v postInsightCounts
		if e = json.Unmarshal(w.Body.Bytes(), &v); e != nil {
			t.Fatal(e)
		}
		if v.Views != 4 || v.ViewsToday != 3 || v.ViewsYesterday != 1 || v.Sources["friends_following"] != 1 || v.Sources["travel_community"] != 1 || v.Sources["search_share"] != 2 {
			t.Fatal(v)
		}
		if strings.Contains(w.Body.String(), "viewerId") {
			t.Fatal("viewer identities leaked")
		}
	}
	exec("UPDATE posts SET visibility='private' WHERE id=$1", id)
	call(1, "PUT", view, friends, 404)
	call(0, "GET", stats, "", 200)
	exec("UPDATE posts SET visibility='public' WHERE id=$1", id)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[2])
	call(2, "PUT", view, travel, 404)
}
