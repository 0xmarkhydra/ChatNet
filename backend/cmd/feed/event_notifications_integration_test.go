package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"os"
	osexec "os/exec"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSocialEventNotificationsIntegration(t *testing.T) {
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
	if os.Getenv("CHATNET_EVENT_WORKER_FIXTURE") == "1" {
		worker := &server{db: db}
		if _, _, _, err = worker.dispatchSocialEventReminder(ctx); err != nil {
			t.Fatal(err)
		}
		return
	}
	db2, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db2.Close()
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const secret = "event-notification-fixture"
	var ids [4]int64
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("en_%s_%d", uuid.NewString(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", name, ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	other := &server{db: db2, redis: rdb, jwtSecret: secret}
	mux := s.routes()
	req := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	const base = "/api/feed/events"
	now := time.Now().UTC().Truncate(time.Second)
	create := func(start time.Time) socialEvent {
		t.Helper()
		var ev socialEvent
		body := req(0, "POST", base, fmt.Sprintf(`{"title":"Fixture","startsAt":%q,"location":"Old"}`, start.Format(time.RFC3339)), 201)
		if err := json.Unmarshal(body, &ev); err != nil {
			t.Fatal(err)
		}
		return ev
	}
	ev := create(now.Add(2 * time.Hour))
	path := fmt.Sprintf("%s/%d", base, ev.ID)
	rsvp := func(actor int, path, status string) {
		t.Helper()
		req(actor, "POST", path+"/rsvp", fmt.Sprintf(`{"status":%q}`, status), 200)
	}
	rsvp(1, path, "going")
	rsvp(2, path, "interested")
	rsvp(3, path, "going")
	count := func(eventID int64, actor int, kind string) int {
		t.Helper()
		var n int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM social_event_notifications WHERE event_id=$1 AND user_id=$2 AND kind=$3", eventID, ids[actor], kind).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	check := func(eventID int64, kind string, want [4]int) {
		t.Helper()
		for i, v := range want {
			if n := count(eventID, i, kind); n != v {
				t.Fatalf("%s actor %d count %d want %d", kind, i, n, v)
			}
		}
	}
	dispatch := func() {
		t.Helper()
		type result struct {
			processed bool
			err       error
		}
		ch := make(chan result, 2)
		for _, worker := range []*server{s, other} {
			go func(worker *server) { _, _, ok, err := worker.dispatchSocialEventReminder(ctx); ch <- result{ok, err} }(worker)
		}
		for range 2 {
			if r := <-ch; r.err != nil {
				t.Fatal(r.err)
			}
		}
	}
	dispatch()
	check(ev.ID, "event_reminder", [4]int{})
	// Service was unavailable at the nominal reminder time. Recover thirty minutes before start.
	req(0, "PATCH", path, fmt.Sprintf(`{"startsAt":%q,"location":"New"}`, now.Add(30*time.Minute).Format(time.RFC3339)), 200)
	check(ev.ID, "event_changed", [4]int{0, 1, 1, 1})
	// Launch two separate test processes against the same database, as two service instances.
	executable, err := os.Executable()
	if err != nil {
		t.Fatal(err)
	}
	cmds := make([]*osexec.Cmd, 2)
	for i := range cmds {
		cmds[i] = osexec.CommandContext(ctx, executable, "-test.run=^TestSocialEventNotificationsIntegration$", "-test.timeout=15s")
		cmds[i].Env = append(os.Environ(), "CHATNET_EVENT_WORKER_FIXTURE=1")
	}
	results := make(chan error, 2)
	for _, cmd := range cmds {
		go func(cmd *osexec.Cmd) {
			out, e := cmd.CombinedOutput()
			if e != nil {
				e = fmt.Errorf("%w: %s", e, out)
			}
			results <- e
		}(cmd)
	}
	for range 2 {
		if err = <-results; err != nil {
			t.Fatal(err)
		}
	}
	dispatch()
	check(ev.ID, "event_reminder", [4]int{1, 1, 0, 1})
	// No-op edit must not repeat notification; reschedule invalidates the previous reminder.
	req(0, "PATCH", path, `{"location":"New"}`, 200)
	check(ev.ID, "event_changed", [4]int{0, 1, 1, 1})
	req(0, "PATCH", path, fmt.Sprintf(`{"startsAt":%q}`, now.Add(3*time.Hour).Format(time.RFC3339)), 200)
	dispatch()
	check(ev.ID, "event_reminder", [4]int{1, 1, 0, 1})
	rsvp(3, path, "declined")
	req(0, "PATCH", path, fmt.Sprintf(`{"startsAt":%q}`, now.Add(45*time.Minute).Format(time.RFC3339)), 200)
	dispatch()
	dispatch()
	check(ev.ID, "event_reminder", [4]int{2, 2, 0, 1})
	check(ev.ID, "event_changed", [4]int{0, 3, 3, 2})
	var inbox []postMention
	if err = json.Unmarshal(req(1, "GET", "/api/feed/mentions", "", 200), &inbox); err != nil {
		t.Fatal(err)
	}
	var reminderID int64
	num := 0
	for _, n := range inbox {
		if n.EventID == ev.ID && n.Kind == "event_reminder" {
			num++
			reminderID = n.ID
		}
	}
	if num != 1 {
		t.Fatalf("visible current reminder count %d", num)
	}
	req(2, "POST", fmt.Sprintf("/api/feed/mentions/%d/read", reminderID), "", 404)
	req(1, "POST", fmt.Sprintf("/api/feed/mentions/%d/read", reminderID), "", 204)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	if err = json.Unmarshal(req(1, "GET", "/api/feed/mentions", "", 200), &inbox); err != nil {
		t.Fatal(err)
	}
	for _, n := range inbox {
		if n.EventID == ev.ID {
			t.Fatal("blocked event notice visible")
		}
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	cancelled := create(now.Add(4 * time.Hour))
	cp := fmt.Sprintf("%s/%d", base, cancelled.ID)
	rsvp(1, cp, "going")
	rsvp(2, cp, "interested")
	rsvp(3, cp, "declined")
	req(0, "DELETE", cp, "", 200)
	req(0, "DELETE", cp, "", 200)
	check(cancelled.ID, "event_cancelled", [4]int{0, 1, 1, 0})
	exec("UPDATE social_events SET starts_at=$2 WHERE id=$1", cancelled.ID, now.Add(20*time.Minute))
	dispatch()
	check(cancelled.ID, "event_reminder", [4]int{})
}
