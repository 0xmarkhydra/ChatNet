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

func TestUserFollowsIntegration(t *testing.T) {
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
	var ids [3]int64
	var names, tokens [3]string
	for i := range ids {
		names[i] = fmt.Sprintf("uf_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("follow-test", ids[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	defer cleanupFixtureCallRevocations(t, db, ids[:])
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"PUT /api/users/{id}/follow": s.changeUserFollow, "DELETE /api/users/{id}/follow": s.changeUserFollow,
		"GET /api/users/{id}/followers":     func(w http.ResponseWriter, r *http.Request) { s.listUserFollows(w, r, true) },
		"GET /api/users/{id}/following":     func(w http.ResponseWriter, r *http.Request) { s.listUserFollows(w, r, false) },
		"GET /api/users/{username}/profile": s.getUserProfile, "GET /api/profile": s.getProfile,
		"POST /api/users/{id}/block": s.blockUser, "DELETE /api/users/{id}/block": s.unblockUser,
	} {
		mux.Handle(path, authx.Middleware("follow-test", h))
	}
	request := func(actor int, method, path string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader("")).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path string, want int) []byte {
		t.Helper()
		r := request(actor, method, path)
		if r.Code != want {
			t.Fatalf("%s %s: %d want %d: %s", method, path, r.Code, want, r.Body.String())
		}
		return r.Body.Bytes()
	}
	path := func(i int, suffix string) string { return fmt.Sprintf("/api/users/%d/%s", ids[i], suffix) }
	call(0, "PUT", path(0, "follow"), 400)
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	events := func(want bool) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "follow-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("follow marker", n, err)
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
			var event realtimeEvent
			if !want || seen || msg.Channel != channels[1] || json.Unmarshal([]byte(msg.Payload), &event) != nil || event != (realtimeEvent{Type: "feed.notification.updated"}) {
				t.Fatal("unexpected or duplicate follow event")
			}
			seen = true
		}
		if seen != want {
			t.Fatal("missing follow notification update")
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'follows',(SELECT COALESCE(jsonb_agg(to_jsonb(f) ORDER BY follower_id,followed_id),'[]') FROM user_follows f WHERE follower_id=ANY($1::bigint[]) OR followed_id=ANY($1::bigint[])),
 'notices',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]') FROM user_follow_notifications n WHERE actor_id=ANY($1::bigint[]) OR user_id=ANY($1::bigint[])))::text`, ids[:]).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	fault := func(table, change, predicate, method string) {
		t.Helper()
		before := snapshot()
		followers := string(call(1, "GET", path(1, "followers"), 200))
		following := string(call(0, "GET", path(0, "following"), 200))
		exec := func(q string) {
			t.Helper()
			if _, err := db.Exec(ctx, q); err != nil {
				t.Fatal(err)
			}
		}
		name := fmt.Sprintf("fixture_follow_commit_%d", ids[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture follow commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, change, table, predicate, name))
		defer exec("DROP TRIGGER " + name + " ON " + table)
		call(0, method, path(1, "follow"), 503)
		if snapshot() != before || string(call(1, "GET", path(1, "followers"), 200)) != followers || string(call(0, "GET", path(0, "following"), 200)) != following {
			t.Fatal("failed follow changed durable rows or list views")
		}
		events(false)
	}
	fault("user_follow_notifications", "INSERT", fmt.Sprintf("NEW.actor_id=%d AND NEW.user_id=%d", ids[0], ids[1]), "PUT")
	start := make(chan struct{})
	results := make(chan int, 2)
	for range 2 {
		go func() { <-start; results <- request(0, "PUT", path(1, "follow")).Code }()
	}
	close(start)
	for range 2 {
		if code := <-results; code != 200 {
			t.Fatalf("concurrent follow %d", code)
		}
	}
	check := func(q string, want int) {
		t.Helper()
		var n int
		if err := db.QueryRow(ctx, q, ids[0], ids[1]).Scan(&n); err != nil || n != want {
			t.Fatalf("count %d want %d: %v", n, want, err)
		}
	}
	check("SELECT count(*) FROM user_follows WHERE follower_id=$1 AND followed_id=$2", 1)
	check("SELECT count(*) FROM user_follow_notifications WHERE actor_id=$1 AND user_id=$2", 1)
	events(true)
	fault("user_follows", "DELETE", fmt.Sprintf("OLD.follower_id=%d AND OLD.followed_id=%d", ids[0], ids[1]), "DELETE")
	call(0, "DELETE", path(1, "follow"), 200)
	call(0, "DELETE", path(1, "follow"), 200)
	check("SELECT count(*) FROM user_follows WHERE follower_id=$1 AND followed_id=$2", 0)
	events(false)
	call(0, "PUT", path(1, "follow"), 200)
	check("SELECT count(*) FROM user_follow_notifications WHERE actor_id=$1 AND user_id=$2", 1)
	events(false)
	if err := sub.Close(); err != nil {
		t.Fatal(err)
	}
	call(2, "PUT", path(1, "follow"), 200)
	call(1, "PUT", path(0, "follow"), 200)
	var stats followProfileStats
	if err = json.Unmarshal(call(0, "GET", "/api/users/"+names[1]+"/profile", 200), &stats); err != nil || stats.FollowersCount != 2 || stats.FollowingCount != 1 || !stats.IsFollowing {
		t.Fatalf("visitor %+v %v", stats, err)
	}
	if err = json.Unmarshal(call(1, "GET", "/api/profile", 200), &stats); err != nil || stats.FollowersCount != 2 || stats.FollowingCount != 1 || stats.IsFollowing {
		t.Fatalf("self %+v %v", stats, err)
	}
	var page struct {
		Items      []followUser
		NextCursor int64
	}
	if err = json.Unmarshal(call(1, "GET", path(1, "followers")+"?limit=1", 200), &page); err != nil || len(page.Items) != 1 || page.Items[0].ID != ids[2] || page.NextCursor != ids[2] {
		t.Fatalf("page %+v %v", page, err)
	}
	if err = json.Unmarshal(call(1, "GET", path(1, "followers")+fmt.Sprintf("?limit=1&before=%d", page.NextCursor), 200), &page); err != nil || len(page.Items) != 1 || page.Items[0].ID != ids[0] || page.NextCursor != 0 {
		t.Fatalf("second page %+v %v", page, err)
	}
	call(1, "GET", path(1, "followers")+"?limit=0", 400)
	// Race block against follow, then require neither direction survives.
	start = make(chan struct{})
	results = make(chan int, 2)
	go func() { <-start; results <- request(1, "POST", path(0, "block")).Code }()
	go func() { <-start; results <- request(0, "PUT", path(1, "follow")).Code }()
	close(start)
	for range 2 {
		if code := <-results; code != 200 && code != 403 {
			t.Fatalf("race status %d", code)
		}
	}
	check("SELECT count(*) FROM user_follows WHERE (follower_id=$1 AND followed_id=$2) OR (follower_id=$2 AND followed_id=$1)", 0)
	call(0, "PUT", path(1, "follow"), 403)
	call(1, "PUT", path(0, "follow"), 403)
	call(0, "GET", path(1, "followers"), 404)
	if err = json.Unmarshal(call(1, "GET", path(1, "followers"), 200), &page); err != nil || len(page.Items) != 1 || page.Items[0].ID != ids[2] {
		t.Fatalf("blocked page %+v %v", page, err)
	}
	check("SELECT count(*) FROM user_follow_notifications WHERE actor_id=$1 AND user_id=$2 AND dismissed_at IS NOT NULL", 1)
	call(1, "DELETE", path(0, "block"), 200)
	call(0, "PUT", path(1, "follow"), 200)
	check("SELECT count(*) FROM user_follow_notifications WHERE actor_id=$1 AND user_id=$2", 1)
	call(0, "POST", path(1, "block"), 200)
	check("SELECT count(*) FROM user_follows WHERE (follower_id=$1 AND followed_id=$2) OR (follower_id=$2 AND followed_id=$1)", 0)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
}
