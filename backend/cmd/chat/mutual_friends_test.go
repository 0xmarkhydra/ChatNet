package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMutualFriendsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
	defer cancel()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal("invalid disposable database configuration")
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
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
	const secret = "mutual-friends-fixture"
	prefix := fmt.Sprintf("mf%d", time.Now().UnixNano())
	var ids [5]int64
	var names [5]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("%s_%d", prefix, i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
	}
	friend := func(a, b int) {
		exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", ids[a], ids[b])
	}
	friend(0, 1)
	friend(0, 2)
	friend(1, 2)
	friend(0, 3)
	friend(1, 3)
	// Candidate 4 has no accepted edge; pending relations don't count.
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'pending')", ids[2], ids[4])
	token, e := authx.Sign(secret, ids[0], names[0], names[0])
	if e != nil {
		t.Fatal(e)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/users/{username}/profile": s.getUserProfile, "GET /api/friends": s.listFriends,
		"GET /api/users/search": s.searchUsers, "GET /api/users/suggestions": s.suggestUsers,
		"GET /api/users/{id}/followers": func(w http.ResponseWriter, r *http.Request) { s.listUserFollows(w, r, true) },
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	req := func(path string, status int) string {
		t.Helper()
		r := httptest.NewRequest("GET", path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s got%d want%d: %s", path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	type person struct {
		ID                 int64
		MutualFriendsCount *int64
	}
	expect := func(body string, id, count int64) {
		t.Helper()
		var v person
		if json.Unmarshal([]byte(body), &v) != nil || v.ID != id || v.MutualFriendsCount == nil || *v.MutualFriendsCount != count {
			t.Fatal(body, id, count)
		}
	}
	find := func(body string, id, count int64) {
		t.Helper()
		var list []person
		if json.Unmarshal([]byte(body), &list) != nil {
			t.Fatal(body)
		}
		for _, v := range list {
			if v.ID == id {
				if v.MutualFriendsCount == nil || *v.MutualFriendsCount != count {
					t.Fatal("wrong count", v, count)
				}
				return
			}
		}
		t.Fatal("missing", id, body)
	}
	profile := func(i int) string { return "/api/users/" + names[i] + "/profile" }
	expect(req(profile(1), 200), ids[1], 2)
	expect(req(profile(4), 200), ids[4], 0)
	if body := req(profile(0), 200); strings.Contains(body, "mutualFriendsCount") {
		t.Fatal("self count leaked", body)
	}
	find(req("/api/friends", 200), ids[1], 2)
	find(req("/api/users/search?q="+url.QueryEscape(names[1]), 200), ids[1], 2)
	find(req("/api/users/suggestions", 200), ids[4], 0)
	exec("INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2)", ids[1], ids[0])
	raw := req(fmt.Sprintf("/api/users/%d/followers", ids[0]), 200)
	var page struct{ Items []person }
	if json.Unmarshal([]byte(raw), &page) != nil || len(page.Items) != 1 || page.Items[0].MutualFriendsCount == nil || *page.Items[0].MutualFriendsCount != 2 {
		t.Fatal(raw)
	}
	for _, pair := range [][2]int64{{ids[0], ids[2]}, {ids[2], ids[0]}, {ids[1], ids[2]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		expect(req(profile(1), 200), ids[1], 1)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	req(profile(1), 404)
	var blockedFriends []person
	if json.Unmarshal([]byte(req("/api/friends", 200)), &blockedFriends) != nil {
		t.Fatal("friends")
	}
	for _, p := range blockedFriends {
		if p.ID == ids[1] && p.MutualFriendsCount != nil {
			t.Fatal("count leaked for blocked target")
		}
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	// 5,000 accepted friends in a disposable database; 50 are mutual with candidate 1.
	bulk := prefix + "bulk"
	// The scale-only checks use one transaction, so fixture cleanup needs no
	// foreign-key cascades. The real HTTP scenarios above stay committed.
	tx, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer tx.Rollback(context.Background())
	exec = func(q string, args ...any) {
		t.Helper()
		if _, e := tx.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO users(email,username,password_hash,display_name) SELECT $1||n||'@example.invalid',$1||n,'!', $1||n FROM generate_series(1,4997) n", bulk)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM users WHERE username LIKE $2", ids[0], bulk+"%")
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM (SELECT id FROM users WHERE username LIKE $2 ORDER BY id LIMIT 50) candidates", ids[1], bulk+"%")
	exec("ANALYZE friend_connections")
	exec("ANALYZE user_blocks")
	var n int64
	if e = tx.QueryRow(ctx, "SELECT count(*) FROM friend_connections WHERE status='accepted' AND (user_low=$1 OR user_high=$1)", ids[0]).Scan(&n); e != nil || n != 5000 {
		t.Fatal(n, e)
	}
	candidates := []int64{ids[1], ids[4]}
	rows, e := tx.Query(ctx, "SELECT id FROM users WHERE username LIKE $1 ORDER BY id LIMIT 48", bulk+"%")
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			t.Fatal(e)
		}
		candidates = append(candidates, id)
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		t.Fatal(e)
	}
	counts, e := database.MutualFriendsCounts(ctx, tx, ids[0], candidates)
	if e != nil || counts[ids[1]] == nil || *counts[ids[1]] != 52 || len(counts) != 50 {
		t.Fatal("batch count", counts, e)
	}
	plan, e := tx.Query(ctx, "EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT) "+database.MutualFriendsSQL, candidates, ids[0])
	if e != nil {
		t.Fatal(e)
	}
	defer plan.Close()
	for plan.Next() {
		var line string
		if e = plan.Scan(&line); e != nil {
			t.Fatal(e)
		}
		t.Log("MUTUAL_PLAN " + line)
	}
	if e = plan.Err(); e != nil {
		t.Fatal(e)
	}
	plan.Close()
	if e = tx.Rollback(ctx); e != nil {
		t.Fatal(e)
	}
	if e = db.QueryRow(ctx, "SELECT count(*) FROM users WHERE username LIKE $1", bulk+"%").Scan(&n); e != nil || n != 0 {
		t.Fatal("bulk fixture survived rollback", n, e)
	}
	// The five committed HTTP actors and their existing relationships survive.
	if e = db.QueryRow(ctx, "SELECT count(*) FROM users WHERE id=ANY($1::bigint[])", ids[:]).Scan(&n); e != nil || n != 5 {
		t.Fatal("committed fixture users changed", n, e)
	}
	expect(req(profile(1), 200), ids[1], 2)
}
