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
	"github.com/google/uuid"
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
	t.Run("all_offsets_due_order_and_timezone", func(t *testing.T) {
		clock := time.Now().UTC().Truncate(time.Microsecond)
		zone := time.FixedZone("ICT", 7*60*60)
		type reminder struct {
			id     int64
			offset int
			at     time.Time
		}
		jobs := make([]reminder, 0, 6)
		add := func(offset int, at time.Time) {
			t.Helper()
			jobs = append(jobs, reminder{create(0, offset, at.In(zone)), offset, at})
		}
		// Same due instant with different lead times; insert in non-due order.
		add(1440, clock.Add(1437*time.Minute))
		add(10, clock.Add(8*time.Minute))
		add(60, clock.Add(57*time.Minute))
		add(30, clock.Add(29*time.Minute))
		add(0, clock.Add(20*time.Minute))
		add(10, clock.Add(30*time.Minute))
		// Model time passing for the zero-lead reminder without sleeping.
		jobs[4].at = clock.Add(-4 * time.Minute)
		exec("UPDATE group_activities SET scheduled_at=$2 WHERE id=$1", jobs[4].id, jobs[4].at)
		checkList := func(actor int) {
			t.Helper()
			var got struct{ Activities []groupActivity }
			if err := json.Unmarshal(call(actor, "GET", base, "", 200), &got); err != nil {
				t.Fatal(err)
			}
			for _, job := range jobs {
				i := slices.IndexFunc(got.Activities, func(a groupActivity) bool { return a.ID == job.id })
				if i < 0 {
					t.Fatalf("actor %d missed reminder %d", actor, job.id)
				}
				a := got.Activities[i]
				if a.Kind != "reminder" || a.Title != "Schedule" || a.ScheduledAt == nil || !a.ScheduledAt.Equal(job.at) || a.RemindBeforeMinutes != job.offset {
					t.Fatalf("actor %d reminder metadata changed: %+v", actor, a)
				}
			}
		}
		checkList(0)
		checkList(1)
		order := []int{4, 0, 2, 1, 3}
		for _, i := range order {
			job := jobs[i]
			gotRoom, gotID, creator, _, processed, err := s.dispatchGroupReminder(ctx)
			if err != nil || !processed || gotRoom != room || gotID != job.id || creator != ids[0] {
				t.Fatalf("dispatch order: got %d want %d, processed=%t err=%v", gotID, job.id, processed, err)
			}
			var count int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1", job.id).Scan(&count); err != nil || count != 3 {
				t.Fatalf("reminder %d: %d due notifications, err=%v", job.id, count, err)
			}
		}
		for range 2 {
			if _, _, _, _, processed, err := s.dispatchGroupReminder(ctx); err != nil || processed {
				t.Fatalf("repeat dispatch or future job processed: %t %v", processed, err)
			}
		}
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1", jobs[5].id).Scan(&count); err != nil || count != 0 {
			t.Fatalf("future reminder notification count %d: %v", count, err)
		}
		for _, i := range order {
			var notified bool
			if err := db.QueryRow(ctx, "SELECT reminder_notified_at IS NOT NULL FROM group_activities WHERE id=$1", jobs[i].id).Scan(&notified); err != nil || !notified {
				t.Fatalf("missing dispatch marker for %d: %v", jobs[i].id, err)
			}
		}
		checkList(0)
		checkList(1)
	})
	if t.Failed() {
		return
	}
	t.Run("worker_stop_and_restart", func(t *testing.T) {
		// Use the existing pending reminder and one future reminder. The
		// real ticker signals delivery through Redis before shutdown.
		future := create(0, 0, time.Now().Add(time.Hour))
		snapshot := func(id int64) string {
			t.Helper()
			var raw string
			if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
			 'activity',(SELECT to_jsonb(a) FROM group_activities a WHERE id=$1),
			 'notifications',(SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY id),'[]') FROM activity_notifications n WHERE activity_id=$1))::text`, id).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			return raw
		}
		futureBefore := snapshot(future)
		cancelledBefore := snapshot(cancelled)
		channels := make([]string, len(ids))
		for i, id := range ids {
			channels[i] = userChannel(id)
		}
		observer := rdb.Subscribe(ctx, channels...)
		defer observer.Close()
		for range channels {
			if _, err := observer.Receive(ctx); err != nil {
				t.Fatal(err)
			}
		}
		run := func(id int64) {
			t.Helper()
			var count int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM group_activities WHERE kind='reminder' AND reminder_notified_at IS NULL AND reminder_cancelled_at IS NULL AND scheduled_at-make_interval(mins=>remind_before_minutes)<=NOW()").Scan(&count); err != nil || count != 0 {
				t.Fatal("isolated due reminder queue not empty", count, err)
			}
			exec("UPDATE group_activities SET scheduled_at=NOW()-interval '1 second' WHERE id=$1", id)
			worker, stop := context.WithCancel(ctx)
			done := make(chan struct{})
			go func() {
				defer close(done)
				s.runGroupReminders(worker)
			}()
			defer func() {
				stop()
				select {
				case <-done:
				case <-time.After(3 * time.Second):
					t.Error("group reminder worker did not stop")
				}
			}()
			deadline, cancel := context.WithTimeout(ctx, 8*time.Second)
			defer cancel()
			want := map[string]bool{channels[0]: true, channels[1]: true, channels[2]: true}
			for len(want) > 0 {
				msg, err := observer.ReceiveMessage(deadline)
				if err != nil {
					t.Fatal("wait for reminder delivery", err)
				}
				var ev realtimeEvent
				if err := json.Unmarshal([]byte(msg.Payload), &ev); err != nil || ev.Type != "feed.notification.updated" || !want[msg.Channel] {
					t.Fatal("unexpected or duplicate reminder delivery", err)
				}
				delete(want, msg.Channel)
			}
			stop()
			select {
			case <-done:
			case <-deadline.Done():
				t.Fatal("worker shutdown timed out")
			}
			marker := "reminder-worker-" + uuid.NewString()
			if err := rdb.Publish(deadline, channels[0], marker).Err(); err != nil {
				t.Fatal(err)
			}
			msg, err := observer.ReceiveMessage(deadline)
			if err != nil || msg.Channel != channels[0] || msg.Payload != marker {
				t.Fatal("extra reminder event after shutdown", err)
			}
			if err := db.QueryRow(ctx, "SELECT count(*) FROM activity_notifications WHERE activity_id=$1 AND event_id=-$1", id).Scan(&count); err != nil || count != 3 {
				t.Fatal("worker lost or duplicated durable reminders", count, err)
			}
		}
		run(pending)
		firstBefore := snapshot(pending)
		if snapshot(future) != futureBefore || snapshot(cancelled) != cancelledBefore {
			t.Fatal("worker changed future or cancelled reminder")
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if snapshot(pending) != firstBefore || snapshot(future) != futureBefore {
			t.Fatal("migration changed dispatched or future reminder")
		}
		run(future)
		if snapshot(pending) != firstBefore || snapshot(cancelled) != cancelledBefore {
			t.Fatal("worker restart changed earlier reminder")
		}
	})
}
