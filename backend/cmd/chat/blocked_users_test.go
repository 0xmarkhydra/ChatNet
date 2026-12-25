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
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestBlockedUsersPagingIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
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
	const secret = "blocked-list-fixture"
	var users [6]int64
	var names, tokens [6]string
	displays := []string{"Fixture viewer", "Nguyễn An", "Nguyễn Ánh", "Nguyễn Bắc", "Nguyễn Riêng", "Fixture other"}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range users {
		names[i] = fmt.Sprintf("block_page_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$3) RETURNING id", names[i]+"@example.invalid", names[i], displays[i]).Scan(&users[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", users[i], sid)
		tokens[i], e = authx.Sign(secret, users[i], names[i], displays[i], sid)
		if e != nil {
			t.Fatal(e)
		}
	}
	stamp := time.Now().UTC().Truncate(time.Microsecond)
	for _, i := range []int{1, 2, 3} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id,created_at) VALUES($1,$2,$3)", users[0], users[i], stamp)
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id,created_at) VALUES($1,$2,$3)", users[5], users[4], stamp)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id,created_at) VALUES($1,$2,$3)", users[4], users[0], stamp)
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	mux.Handle("GET /api/users/blocked", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.listBlockedUsers)))
	mux.Handle("DELETE /api/users/{id}/block", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.unblockUser)))
	call := func(actor int, method, path string, status int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s actor%d got%d want%d: %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w
	}
	type item struct {
		ID                    int64
		Username, DisplayName string
		BlockedAt             time.Time
	}
	decode := func(w *httptest.ResponseRecorder) []item {
		t.Helper()
		var items []item
		if e = json.Unmarshal(w.Body.Bytes(), &items); e != nil {
			t.Fatal(e)
		}
		return items
	}
	check := func(items []item, ids ...int64) {
		t.Helper()
		if len(items) != len(ids) {
			t.Fatal(items, ids)
		}
		for i, id := range ids {
			if items[i].ID != id || !items[i].BlockedAt.Equal(stamp) || items[i].Username == "" || items[i].DisplayName == "" {
				t.Fatal(items, ids)
			}
		}
	}
	const base = "/api/users/blocked"
	legacy := call(0, "GET", base, 200)
	check(decode(legacy), users[3], users[2], users[1])
	if legacy.Header().Get("X-Total-Count") != "3" || legacy.Header().Get("X-Next-Before") != "" || !strings.Contains(strings.Join(legacy.Header().Values("Access-Control-Expose-Headers"), ","), "X-Total-Count") {
		t.Fatal(legacy.Header())
	}
	check(decode(call(5, "GET", base, 200)), users[4])
	check(decode(call(0, "GET", base+"?q="+url.QueryEscape("Nguyễn Bắc"), 200)), users[3])
	check(decode(call(0, "GET", base+"?q=nguyen%20bac", 200)), users[3])
	check(decode(call(0, "GET", base+"?q="+url.QueryEscape(names[1]), 200)), users[1])
	first := call(0, "GET", base+"?q=nguyen&limit=1", 200)
	check(decode(first), users[3])
	before, beforeID := first.Header().Get("X-Next-Before"), first.Header().Get("X-Next-Before-Id")
	if before == "" || beforeID != fmt.Sprint(users[3]) || first.Header().Get("X-Total-Count") != "3" {
		t.Fatal(first.Header())
	}
	// Unblock the cursor row between pages; the cursor does not rely on its continued existence.
	call(0, "DELETE", fmt.Sprintf("/api/users/%d/block", users[3]), 200)
	next := call(0, "GET", base+"?q=nguyen&limit=1&before="+url.QueryEscape(before)+"&beforeId="+beforeID, 200)
	check(decode(next), users[2])
	if next.Header().Get("X-Total-Count") != "2" {
		t.Fatal(next.Header())
	}
	// Unblock a row that would otherwise appear on the next page.
	call(0, "DELETE", fmt.Sprintf("/api/users/%d/block", users[1]), 200)
	last := call(0, "GET", base+"?q=nguyen&limit=1&before="+url.QueryEscape(next.Header().Get("X-Next-Before"))+"&beforeId="+next.Header().Get("X-Next-Before-Id"), 200)
	check(decode(last))
	if last.Header().Get("X-Total-Count") != "1" || last.Header().Get("X-Next-Before") != "" {
		t.Fatal(last.Header())
	}
	for _, bad := range []string{"?limit=0", "?limit=501", "?beforeId=1", "?before=bad&beforeId=1", "?q=" + strings.Repeat("x", 121)} {
		call(0, "GET", base+bad, 400)
	}
}
