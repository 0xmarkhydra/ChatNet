package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"os"
	osexec "os/exec"
	"slices"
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
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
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
	db2, err := pgxpool.NewWithConfig(ctx, cfg.Copy())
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
	var tokens [5]string
	var sessionKeys []string
	defer func() {
		if len(sessionKeys) > 0 {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if e := rdb.Del(cleanup, sessionKeys...).Err(); e != nil {
				t.Error(e)
			}
		}
	}()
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
		device := func(index int, hash string) {
			t.Helper()
			sid := uuid.NewString()
			keys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)}
			if n, e := rdb.Exists(ctx, keys...).Result(); e != nil || n != 0 {
				t.Fatalf("session fixture key collision: %d %v", n, e)
			}
			sessionKeys = append(sessionKeys, keys...)
			exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", hash, ids[i], sid)
			tokens[index], err = authx.Sign(secret, ids[i], name, name, sid)
			if err != nil {
				t.Fatal(err)
			}
		}
		device(i, name)
		if i == 0 {
			device(4, name+"_second")
		}
	}
	defer beginEventCreateRateFixture(t, ctx, rdb, ids[:])()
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
	subs := make([]*redis.PubSub, len(ids))
	for i, id := range ids {
		subs[i] = rdb.Subscribe(ctx, authx.UserChannel(id))
		defer subs[i].Close()
		if _, e := subs[i].Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	checkEvents := func(recipients ...int) {
		t.Helper()
		for i, sub := range subs {
			marker := "event-fixture-" + uuid.NewString()
			deadline, done := context.WithTimeout(ctx, 3*time.Second)
			if n, e := rdb.Publish(deadline, authx.UserChannel(ids[i]), marker).Result(); e != nil || n != 1 {
				done()
				t.Fatalf("event marker subscribers=%d: %v", n, e)
			}
			seen := 0
			for {
				msg, e := sub.ReceiveMessage(deadline)
				if e != nil {
					done()
					t.Fatal(e)
				}
				if msg.Payload == marker {
					break
				}
				var evt struct {
					Type           string
					ConversationID int64
				}
				if json.Unmarshal([]byte(msg.Payload), &evt) != nil || evt.Type != "feed.notification.updated" || evt.ConversationID != 0 {
					done()
					t.Fatal("unexpected event invalidation")
				}
				seen++
			}
			done()
			n := 0
			if slices.Contains(recipients, i) {
				n = 1
			}
			if seen != n {
				t.Fatalf("event recipient %d got %d want %d", i, seen, n)
			}
		}
	}
	snapshot := func(id int64) string {
		t.Helper()
		var value string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'event',(SELECT to_jsonb(e) FROM social_events e WHERE e.id=$1),
 'rsvps',(SELECT jsonb_agg(to_jsonb(r) ORDER BY r.user_id) FROM social_event_rsvps r WHERE r.event_id=$1),
 'notices',(SELECT jsonb_agg(to_jsonb(n) ORDER BY n.id) FROM social_event_notifications n WHERE n.event_id=$1))::text`, id).Scan(&value); e != nil {
			t.Fatal(e)
		}
		return value
	}
	views := func(id int64) []string {
		t.Helper()
		var result []string
		for i := range tokens {
			result = append(result, string(req(i, "GET", fmt.Sprintf("%s/%d", base, id), "", 200)), string(req(i, "GET", "/api/feed/mentions", "", 200)))
		}
		return result
	}
	fault := func(id int64, table, event, predicate string, attempt func()) {
		t.Helper()
		before, beforeViews := snapshot(id), views(id)
		ident := fmt.Sprintf("event_fixture_commit_%d", id)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture event commit fault'; END $$")
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
				t.Error(e)
			}
		}()
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
		defer func() {
			if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON "+table); e != nil {
				t.Error(e)
			}
		}()
		attempt()
		if snapshot(id) != before || !slices.Equal(views(id), beforeViews) {
			t.Fatal("event commit failure changed state or inbox")
		}
		checkEvents()
	}
	noticePredicate := func(id int64, kind string, actor int) string {
		return fmt.Sprintf("NEW.event_id=%d AND NEW.kind='%s' AND NEW.user_id=%d", id, kind, ids[actor])
	}
	// A failed RSVP switch must preserve counts and the original going flag.
	fault(ev.ID, "social_event_rsvps", "UPDATE", fmt.Sprintf("NEW.event_id=%d AND NEW.user_id=%d", ev.ID, ids[1]), func() {
		req(1, "POST", path+"/rsvp", `{"status":"interested"}`, 503)
	})
	rsvp(1, path, "interested")
	var switched socialEvent
	if e := json.Unmarshal(req(1, "GET", path, "", 200), &switched); e != nil || switched.MyRSVP != "interested" || switched.GoingCount != 2 || switched.InterestedCount != 2 {
		t.Fatal("RSVP switch retry incorrect", e)
	}
	rsvp(1, path, "going")
	checkEvents()
	dispatch()
	check(ev.ID, "event_reminder", [4]int{})
	// Service was unavailable at the nominal reminder time. Recover thirty minutes before start.
	reschedule := fmt.Sprintf(`{"startsAt":%q,"location":"New"}`, now.Add(30*time.Minute).Format(time.RFC3339))
	var version int64
	if e := db.QueryRow(ctx, "SELECT reminder_version FROM social_events WHERE id=$1", ev.ID).Scan(&version); e != nil {
		t.Fatal(e)
	}
	fault(ev.ID, "social_event_notifications", "INSERT", noticePredicate(ev.ID, "event_changed", 1), func() {
		req(0, "PATCH", path, reschedule, 503)
	})
	req(4, "PATCH", path, reschedule, 200)
	checkEvents(1, 2, 3)
	var revised int64
	if e := db.QueryRow(ctx, "SELECT reminder_version FROM social_events WHERE id=$1", ev.ID).Scan(&revised); e != nil || revised != version+1 {
		t.Fatalf("reschedule revision %d want %d: %v", revised, version+1, e)
	}
	check(ev.ID, "event_changed", [4]int{0, 1, 1, 1})
	fault(ev.ID, "social_event_notifications", "INSERT", noticePredicate(ev.ID, "event_reminder", 1), func() {
		id, notices, processed, e := s.dispatchSocialEventReminder(ctx)
		if id != ev.ID || len(notices) != 3 || processed || e == nil || !strings.Contains(e.Error(), "fixture event commit fault") {
			t.Fatalf("reminder commit outcome event=%d notices=%d processed=%v err=%v", id, len(notices), processed, e)
		}
	})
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
	// Fixture child processes commit only. Publish their actual durable IDs
	// through the real current-audience recheck, without a live push provider.
	rows, e := db.Query(ctx, "SELECT id FROM social_event_notifications WHERE event_id=$1 AND kind='event_reminder' AND reminder_version=$2 ORDER BY id", ev.ID, revised)
	if e != nil {
		t.Fatal(e)
	}
	var reminderRows []int64
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		reminderRows = append(reminderRows, id)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(reminderRows) != 3 {
		t.Fatalf("reminder retry rows %d: %v", len(reminderRows), e)
	}
	s.publishEventNotifications(ctx, ev.ID, "event_reminder", reminderRows)
	checkEvents(0, 1, 3)
	// No-op edit must not repeat notification; reschedule invalidates the previous reminder.
	req(0, "PATCH", path, `{"location":"New"}`, 200)
	checkEvents()
	check(ev.ID, "event_changed", [4]int{0, 1, 1, 1})
	req(0, "PATCH", path, fmt.Sprintf(`{"startsAt":%q}`, now.Add(3*time.Hour).Format(time.RFC3339)), 200)
	checkEvents(1, 2, 3)
	dispatch()
	check(ev.ID, "event_reminder", [4]int{1, 1, 0, 1})
	rsvp(3, path, "declined")
	req(0, "PATCH", path, fmt.Sprintf(`{"startsAt":%q}`, now.Add(45*time.Minute).Format(time.RFC3339)), 200)
	checkEvents(1, 2)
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
	checkEvents(1)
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
	fault(cancelled.ID, "social_event_notifications", "INSERT", noticePredicate(cancelled.ID, "event_cancelled", 1), func() {
		req(0, "DELETE", cp, "", 503)
	})
	req(4, "DELETE", cp, "", 200)
	checkEvents(1, 2)
	cancelledState := snapshot(cancelled.ID)
	req(0, "DELETE", cp, "", 200)
	checkEvents()
	if snapshot(cancelled.ID) != cancelledState {
		t.Fatal("cancel replay changed timestamp or notices")
	}
	check(cancelled.ID, "event_cancelled", [4]int{0, 1, 1, 0})
	exec("UPDATE social_events SET starts_at=$2 WHERE id=$1", cancelled.ID, now.Add(20*time.Minute))
	dispatch()
	check(cancelled.ID, "event_reminder", [4]int{})
	t.Run("worker_stop_and_restart", func(t *testing.T) {
		first, future := create(now.Add(2*time.Hour)), create(now.Add(3*time.Hour))
		for _, id := range []int64{first.ID, future.ID} {
			path := fmt.Sprintf("%s/%d", base, id)
			rsvp(1, path, "going")
			rsvp(2, path, "interested")
		}
		checkEvents()
		futureBefore := snapshot(future.ID)
		cancelledBefore := snapshot(cancelled.ID)
		run := func(id int64) {
			t.Helper()
			// A fixture-only calendar transition makes one event eligible.
			exec("UPDATE social_events SET starts_at=NOW()+interval '30 minutes' WHERE id=$1", id)
			channels := []string{authx.UserChannel(ids[0]), authx.UserChannel(ids[1])}
			observer := rdb.Subscribe(ctx, channels...)
			defer observer.Close()
			for range channels {
				if _, err := observer.Receive(ctx); err != nil {
					t.Fatal(err)
				}
			}
			worker, stop := context.WithCancel(ctx)
			done := make(chan struct{})
			go func() {
				defer close(done)
				s.runSocialEventReminders(worker)
			}()
			defer func() {
				stop()
				select {
				case <-done:
				case <-time.After(3 * time.Second):
					t.Error("event reminder worker did not stop")
				}
			}()
			deadline, cancel := context.WithTimeout(ctx, 8*time.Second)
			defer cancel()
			want := map[string]bool{channels[0]: true, channels[1]: true}
			for len(want) > 0 {
				msg, err := observer.ReceiveMessage(deadline)
				if err != nil {
					t.Fatal("wait for event reminder", err)
				}
				if !want[msg.Channel] {
					t.Fatal("duplicate reminder delivery")
				}
				delete(want, msg.Channel)
			}
			stop()
			select {
			case <-done:
			case <-deadline.Done():
				t.Fatal("event reminder worker shutdown timed out")
			}
			// Wait for Redis to acknowledge both unsubscriptions before the
			// existing single-subscriber marker checks.
			if err := observer.Unsubscribe(deadline, channels...); err != nil {
				t.Fatal(err)
			}
			for range channels {
				reply, err := observer.Receive(deadline)
				ack, ok := reply.(*redis.Subscription)
				if err != nil || !ok || ack.Kind != "unsubscribe" {
					t.Fatal("event observer unsubscribe not acknowledged", err)
				}
			}
			if err := observer.Close(); err != nil {
				t.Fatal(err)
			}
			checkEvents(0, 1)
			check(id, "event_reminder", [4]int{1, 1, 0, 0})
		}
		run(first.ID)
		firstBefore := snapshot(first.ID)
		if snapshot(future.ID) != futureBefore || snapshot(cancelled.ID) != cancelledBefore {
			t.Fatal("event worker changed future or cancelled event")
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if snapshot(first.ID) != firstBefore || snapshot(future.ID) != futureBefore {
			t.Fatal("migration changed processed or future event")
		}
		run(future.ID)
		if snapshot(first.ID) != firstBefore || snapshot(cancelled.ID) != cancelledBefore {
			t.Fatal("restarted worker changed an earlier event")
		}
	})
}
