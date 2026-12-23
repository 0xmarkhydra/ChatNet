package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestGroupReminderOffsets(t *testing.T) {
	future := time.Now().Add(48 * time.Hour)
	for _, offset := range []int{-1, 0, 10, 30, 60, 1440, 1439} {
		a := newGroupActivity{Kind: "reminder", ScheduledAt: &future, RemindBeforeMinutes: offset}
		if validGroupActivity(&a, time.Now) != slices.Contains([]int{0, 10, 30, 60, 1440}, offset) {
			t.Fatalf("offset %d", offset)
		}
	}
	a := newGroupActivity{Kind: "note", Body: "note", RemindBeforeMinutes: 10}
	if validGroupActivity(&a, time.Now) {
		t.Fatal("offset allowed on note")
	}
}

func TestGroupRemindersIntegration(t *testing.T) {
	dsn, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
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
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	const secret = "group-reminder-synthetic"
	ids := make([]int64, 6)
	tokens := make([]string, 6)
	for i := range ids {
		name := fmt.Sprintf("reminder_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','reminder test',$1) RETURNING id`, ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	for i, role := range []string{"owner", "admin", "member", "member", "member", "member"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, ids[i], role)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	mux.Handle("POST /api/conversations/{id}/activities", authx.Middleware(secret, http.HandlerFunc(s.createGroupActivity)))
	mux.Handle("GET /api/conversations/{id}/activities", authx.Middleware(secret, http.HandlerFunc(s.listGroupActivities)))
	mux.Handle("DELETE /api/conversations/{id}/activities/{activityId}", authx.Middleware(secret, http.HandlerFunc(s.cancelGroupReminder)))
	base := fmt.Sprintf("/api/conversations/%d/activities", room)
	call := func(user int, method, path, body string, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	create := func(user, offset int, at time.Time) int64 {
		t.Helper()
		var reply struct {
			ActivityID int64 `json:"activityId"`
		}
		body := fmt.Sprintf(`{"kind":"reminder","title":"Schedule","scheduledAt":%q,"remindBeforeMinutes":%d}`, at.Format(time.RFC3339Nano), offset)
		if err := json.Unmarshal(call(user, "POST", base, body, 201), &reply); err != nil {
			t.Fatal(err)
		}
		return reply.ActivityID
	}
	at := time.Now().Add(time.Hour)
	pending := create(0, 0, at)
	due := create(0, 30, time.Now().Add(20*time.Minute))
	cancelled := create(2, 10, at)
	cancelledByCreator := create(2, 0, at)
	cancelPath := fmt.Sprintf("%s/%d", base, cancelled)
	call(3, "DELETE", cancelPath, "", 403)
	call(1, "DELETE", cancelPath, "", 200)
	call(2, "DELETE", fmt.Sprintf("%s/%d", base, cancelledByCreator), "", 200)
	call(1, "DELETE", cancelPath, "", 200)
	var list struct {
		Activities []groupActivity `json:"activities"`
	}
	if err = json.Unmarshal(call(0, "GET", base, "", 200), &list); err != nil {
		t.Fatal(err)
	}
	for _, a := range list.Activities {
		if a.ID == cancelled || a.ID == cancelledByCreator {
			t.Fatal("cancelled reminder visible")
		}
		if a.ID == due && a.RemindBeforeMinutes != 30 {
			t.Fatalf("offset %d", a.RemindBeforeMinutes)
		}
	}
	// Leave and block after creation, before the reminder is due.
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[4])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[5], ids[0])
	exec("INSERT INTO group_notification_preferences(conversation_id,user_id,message_notifications) VALUES($1,$2,FALSE)", room, ids[3])
	// Reapplying migrations must not mark a newly due reminder as historical.
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	// A process holding the group lock disappears before committing; a second
	// worker must skip it and a restarted worker must then be able to dispatch.
	owner, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer owner.Rollback(ctx)
	if _, err = owner.Exec(ctx, "SELECT id FROM conversations WHERE id=$1 FOR UPDATE", room); err != nil {
		t.Fatal(err)
	}
	if _, _, _, _, processed, err := s.dispatchGroupReminder(ctx); err != nil || processed {
		t.Fatalf("locked reminder processed: %v %v", processed, err)
	}
	if err = owner.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	type result struct {
		activity   int64
		recipients []int64
		processed  bool
		err        error
	}
	results := make(chan result, 2)
	for range 2 {
		go func() {
			_, a, _, recipients, processed, err := s.dispatchGroupReminder(ctx)
			results <- result{a, recipients, processed, err}
		}()
	}
	processed := 0
	for range 2 {
		r := <-results
		if r.err != nil {
			t.Fatal(r.err)
		}
		if r.processed {
			processed++
			if r.activity != due || !slices.Contains(r.recipients, ids[0]) || !slices.Contains(r.recipients, ids[1]) || slices.Contains(r.recipients, ids[4]) || slices.Contains(r.recipients, ids[5]) {
				t.Fatalf("wrong recipients: %v", r.recipients)
			}
			candidates := s.groupPushRecipients(ctx, room, 0, ids[0], r.recipients, "")
			if slices.Contains(candidates, ids[3]) {
				t.Fatal("muted recipient eligible for push")
			}
		}
	}
	if processed != 1 {
		t.Fatalf("dispatches %d", processed)
	}
	if _, _, _, _, again, err := s.dispatchGroupReminder(ctx); err != nil || again {
		t.Fatalf("duplicate or premature processing: %v %v", again, err)
	}
	var n int
	if err = db.QueryRow(ctx, `SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1`, due).Scan(&n); err != nil || n != 3 {
		t.Fatalf("durable notifications %d, %v", n, err)
	}
	for _, id := range []int64{pending, cancelled, cancelledByCreator} {
		if err = db.QueryRow(ctx, `SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1`, id).Scan(&n); err != nil || n != 0 {
			t.Fatalf("unexpected notification %d: %d %v", id, n, err)
		}
	}
}
