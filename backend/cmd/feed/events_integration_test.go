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

func TestSocialEventManagementIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for i := 0; i < 2; i++ {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const secret = "event-management-fixture"
	var ids [3]int64
	var tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("ev_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		defer beginEventSessionFixture(t, ctx, rdb, ids[i], sid)()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name, ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	defer beginEventCreateRateFixture(t, ctx, rdb, ids[:])()
	var group int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','Fixture',$1) RETURNING id", ids[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", group, ids[0])
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	s.registerSocialEvents(mux)
	req := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	const base = "/api/feed/events"
	start := time.Now().UTC().Add(48 * time.Hour).Truncate(time.Second)
	end := start.Add(time.Hour)
	city := "ev-" + uuid.NewString()
	body := fmt.Sprintf(`{"title":"Fixture","startsAt":%q,"endsAt":%q,"city":%q,"coverUrl":"https://example.invalid/cover.png","conversationId":%d}`, start.Format(time.RFC3339), end.Format(time.RFC3339), city, group)
	req(1, "POST", base, body, 403)
	req(0, "POST", base, fmt.Sprintf(`{"title":"Invalid","startsAt":%q,"endsAt":%q}`, end.Format(time.RFC3339), start.Format(time.RFC3339)), 400)
	parse := func(b []byte) socialEvent {
		t.Helper()
		var v socialEvent
		if err := json.Unmarshal(b, &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	ev := parse(req(0, "POST", base, body, 201))
	if ev.ID <= 0 || ev.Status != "scheduled" || ev.EndsAt == nil || !ev.EndsAt.Equal(end) || ev.City != city || ev.GoingCount != 1 || ev.MyRSVP != "going" {
		t.Fatal(ev)
	}
	path := fmt.Sprintf("%s/%d", base, ev.ID)
	req(1, "GET", path, "", 200)
	req(1, "PATCH", path, `{"title":"Not owner"}`, 404)
	req(1, "DELETE", path, "", 404)
	req(0, "PATCH", path, fmt.Sprintf(`{"endsAt":%q}`, start.Add(-time.Hour).Format(time.RFC3339)), 400)
	edited := parse(req(0, "PATCH", path, `{"title":"Updated","endsAt":null,"conversationId":null}`, 200))
	if edited.Title != "Updated" || edited.EndsAt != nil || edited.ConversationID != nil || edited.City != city {
		t.Fatal(edited)
	}
	second := parse(req(0, "POST", base, fmt.Sprintf(`{"title":"Second","startsAt":%q,"city":%q}`, start.Format(time.RFC3339), city), 201))
	past := start.Add(-96 * time.Hour)
	// New events require a future start; seed a historical row to test listing.
	req(2, "POST", base, fmt.Sprintf(`{"title":"Past","startsAt":%q,"city":%q}`, past.Format(time.RFC3339), city), 400)
	exec("INSERT INTO social_events(creator_id,title,starts_at,city) VALUES($1,'Past',$2,$3)", ids[2], past, city)
	type page struct {
		Items      []socialEvent
		NextCursor *string
	}
	getPage := func(path string) page {
		t.Helper()
		var p page
		if err := json.Unmarshal(req(1, "GET", path, "", 200), &p); err != nil {
			t.Fatal(err)
		}
		return p
	}
	first := getPage(base + "?city=" + city + "&limit=1")
	if len(first.Items) != 1 || first.Items[0].ID != ev.ID || first.NextCursor == nil {
		t.Fatal(first)
	}
	last := getPage(base + "?city=" + city + "&limit=1&cursor=" + *first.NextCursor)
	if len(last.Items) != 1 || last.Items[0].ID != second.ID || last.NextCursor != nil {
		t.Fatal(last)
	}
	var legacy []socialEvent
	if err = json.Unmarshal(req(1, "GET", base, "", 200), &legacy); err != nil {
		t.Fatal(err)
	}
	req(1, "POST", path+"/rsvp", `{"status":"interested"}`, 200)
	for _, pair := range [][2]int64{{ids[0], ids[1]}, {ids[1], ids[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		if len(getPage(base+"?city="+city).Items) != 0 {
			t.Fatal("blocked events visible")
		}
		req(1, "GET", path, "", 404)
		req(1, "POST", path+"/rsvp", `{"status":"going"}`, 404)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	cancelled := parse(req(0, "DELETE", path, "", 200))
	if cancelled.Status != "cancelled" || cancelled.CancelledAt == nil {
		t.Fatal(cancelled)
	}
	again := parse(req(0, "DELETE", path, "", 200))
	if !again.CancelledAt.Equal(*cancelled.CancelledAt) {
		t.Fatal("cancel not idempotent")
	}
	req(1, "GET", path, "", 200)
	req(1, "POST", path+"/rsvp", `{"status":"going"}`, 409)
	req(0, "PATCH", path, `{"title":"Late"}`, 409)
	if len(getPage(base+"?city="+city).Items) != 1 {
		t.Fatal("cancelled event visible in upcoming list")
	}
	// The rejected past event did not consume an accepted creation slot.
	for i := 0; i < 10; i++ {
		req(2, "POST", base, fmt.Sprintf(`{"title":"Rate fixture","startsAt":%q}`, start.Format(time.RFC3339)), 201)
	}
	req(2, "POST", base, fmt.Sprintf(`{"title":"Rate fixture","startsAt":%q}`, start.Format(time.RFC3339)), 429)
}

// Keep event rate limits active until every actor has completed the scenario.
func beginEventCreateRateFixture(t *testing.T, ctx context.Context, rdb *redis.Client, ids []int64) func() {
	t.Helper()
	keys := func(start, end int64) []string {
		var result []string
		for bucket := start; bucket <= end; bucket++ {
			for _, uid := range ids {
				result = append(result, fmt.Sprintf("chatnet:rate:feed:event-create:%d:%d", bucket, uid))
			}
		}
		return result
	}
	start := time.Now().Unix() / 3600
	if n, err := rdb.Exists(ctx, keys(start, start)...).Result(); err != nil || n != 0 {
		t.Fatal("event fixture rate keys occupied", err)
	}
	return func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		owned := keys(start, time.Now().Unix()/3600)
		if err := rdb.Del(cleanup, owned...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, owned...).Result(); err != nil || n != 0 {
			t.Error("event fixture rate keys remain", err)
		}
	}
}

func beginEventSessionFixture(t *testing.T, ctx context.Context, rdb *redis.Client, uid int64, sid string) func() {
	t.Helper()
	keys := []string{
		fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sid),
		fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, sid),
	}
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("event fixture session keys occupied", err)
	}
	return func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("event fixture session keys remain", err)
		}
	}
}
