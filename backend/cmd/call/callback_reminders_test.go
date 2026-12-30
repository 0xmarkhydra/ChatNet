package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestCallbackReminderIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if name := cfg.ConnConfig.Database; name != "chatnet_it" && !strings.HasPrefix(name, "test_") {
		t.Fatal("requires disposable test database")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal("repeat migration", err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	var ids [3]int64
	var tokens [3]string
	for i := range ids {
		name := fmt.Sprintf("callback_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("callback-fixture", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','callback fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member'),($1,$4,'member')", room, ids[0], ids[1], ids[2])
	makeCall := func(creator int, declined bool) string {
		t.Helper()
		id, e := secureID("call_", 16)
		if e != nil {
			t.Fatal(e)
		}
		rn, e := secureID("cn_", 16)
		if e != nil {
			t.Fatal(e)
		}
		exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,ended_at) VALUES($1,$2,$3,'audio','cancelled',$4,NOW())", id, room, ids[creator], rn)
		if creator == 0 {
			exec("INSERT INTO call_participants(call_id,user_id,role,joined_at,left_at,declined_at) VALUES($1,$2,'host',NOW(),NOW(),NULL),($1,$3,'participant',NULL,NOW(),CASE WHEN $4 THEN NOW() ELSE NULL END)", id, ids[0], ids[1], declined)
		}
		return id
	}
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.Handle("PUT /api/calls/{id}/reminder", authx.Middleware("callback-fixture", http.HandlerFunc(s.putCallbackReminder)))
	mux.Handle("DELETE /api/calls/{id}/reminder", authx.Middleware("callback-fixture", http.HandlerFunc(s.deleteCallbackReminder)))
	call := func(actor int, method, id, body string, status int) time.Time {
		t.Helper()
		r := httptest.NewRequest(method, "/api/calls/"+id+"/reminder", strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("callback %s %d want %d: %s", method, w.Code, status, w.Body.String())
		}
		var v struct {
			DueAt time.Time `json:"dueAt"`
		}
		if status == 200 {
			if err = json.Unmarshal(w.Body.Bytes(), &v); err != nil {
				t.Fatal(err)
			}
		}
		return v.DueAt
	}
	subs := make([]*redis.PubSub, 3)
	channels := make([]<-chan *redis.Message, 3)
	for i := range subs {
		subs[i] = rdb.Subscribe(ctx, fmt.Sprintf("chatnet:user:%d", ids[i]))
		defer subs[i].Close()
		if _, err = subs[i].Receive(ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = subs[i].Channel()
	}
	var markerSeq int
	none := func(i int) {
		t.Helper()
		// Workers publish synchronously; a marker on the same channel proves
		// that earlier publications have already reached the subscriber.
		markerSeq++
		marker := fmt.Sprintf("callback-fixture-marker-%d-%d", ids[i], markerSeq)
		if n, e := rdb.Publish(ctx, authx.UserChannel(ids[i]), marker).Result(); e != nil || n != 1 {
			t.Fatalf("marker subscriber count %d: %v", n, e)
		}
		select {
		case m := <-channels[i]:
			if m == nil || m.Payload != marker {
				t.Fatalf("unexpected event before marker: %v", m)
			}
		case <-ctx.Done():
			t.Fatal(ctx.Err())
		case <-time.After(2 * time.Second):
			t.Fatal("missing marker")
		}
	}
	due := func(id string) {
		exec("UPDATE call_callback_reminders SET due_at=NOW()-INTERVAL '1 minute' WHERE call_id=$1 AND user_id=$2", id, ids[1])
	}
	run := func() {
		t.Helper()
		processed, e := s.processCallbackReminder(ctx)
		if e != nil || !processed {
			t.Fatalf("worker %v %v", processed, e)
		}
	}
	state := func(id string, notified, cancelled bool) {
		t.Helper()
		var n, c bool
		if e := db.QueryRow(ctx, "SELECT notified_at IS NOT NULL,cancelled_at IS NOT NULL FROM call_callback_reminders WHERE call_id=$1 AND user_id=$2", id, ids[1]).Scan(&n, &c); e != nil || n != notified || c != cancelled {
			t.Fatalf("state %v/%v want %v/%v: %v", n, c, notified, cancelled, e)
		}
	}
	id := makeCall(0, false)
	call(2, "PUT", id, "", 409)
	call(0, "PUT", id, "", 409)
	for _, invalid := range []string{
		`{"minutes":0}`, `{"minutes":1441}`, `{"minutes":-1}`,
		`{"minutes":1.5}`, `{"minutes":"5"}`, `{"extra":5}`,
		`{"minutes":5} {}`, `{"minutes":`, strings.Repeat(" ", 4097) + "{}",
	} {
		call(1, "PUT", id, invalid, 400)
	}
	maximum := call(1, "PUT", id, `{"minutes":1440}`, 200)
	if d := time.Until(maximum); d < 1439*time.Minute || d > 1441*time.Minute {
		t.Fatal("maximum reminder duration not preserved")
	}
	first := call(1, "PUT", id, "", 200)
	if d := time.Until(first); d < 14*time.Minute || d > 16*time.Minute {
		t.Fatal("default not 15 minutes")
	}
	second := call(1, "PUT", id, `{"minutes":5}`, 200)
	if !second.Before(first) {
		t.Fatal("reminder not rescheduled")
	}
	call(2, "DELETE", id, "", 200)
	state(id, false, false)
	due(id)
	type result struct {
		processed bool
		err       error
	}
	done := make(chan result, 2)
	start := make(chan struct{})
	for range 2 {
		go func() { <-start; p, e := s.processCallbackReminder(ctx); done <- result{p, e} }()
	}
	close(start)
	a, b := <-done, <-done
	if a.err != nil || b.err != nil || a.processed == b.processed {
		t.Fatalf("two workers %+v %+v", a, b)
	}
	state(id, true, false)
	call(1, "DELETE", id, "", 409)
	select {
	case m := <-channels[1]:
		var event callEvent
		if e := json.Unmarshal([]byte(m.Payload), &event); e != nil || event.Type != "call.reminder" || event.CallID != id || event.ConversationID != room {
			t.Fatal("bad event")
		}
	case <-time.After(2 * time.Second):
		t.Fatal("missing event")
	}
	none(0)
	none(1)
	none(2)
	cancelID := makeCall(0, true)
	call(1, "PUT", cancelID, "", 200)
	call(1, "DELETE", cancelID, "", 200)
	call(1, "DELETE", cancelID, "", 200)
	due(cancelID)
	state(cancelID, false, true)
	blocked := makeCall(0, true)
	call(1, "PUT", blocked, "", 200)
	due(blocked)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1])
	run()
	state(blocked, false, true)
	none(1)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[1])
	returned := makeCall(0, false)
	call(1, "PUT", returned, "", 200)
	due(returned)
	makeCall(1, false)
	run()
	state(returned, false, true)
	none(1)
	left := makeCall(0, false)
	call(1, "PUT", left, "", 200)
	due(left)
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[1])
	run()
	state(left, false, true)
	none(1)
	// Rejoin and exercise mixed terminal, future and due rows in a crowded queue.
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, ids[1])
	future := makeCall(0, false)
	call(1, "PUT", future, "", 200)
	var pending []string
	for i := range 32 {
		cid := makeCall(0, i%2 == 0)
		call(1, "PUT", cid, "", 200)
		due(cid)
		pending = append(pending, cid)
	}
	// A transaction rejected by the database must leave the oldest job pending.
	exec(`CREATE FUNCTION callback_fixture_reject() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture rejection'; END; $$`)
	defer exec("DROP FUNCTION callback_fixture_reject() CASCADE")
	exec(fmt.Sprintf(`CREATE TRIGGER callback_fixture_reject BEFORE UPDATE ON call_callback_reminders FOR EACH ROW WHEN (OLD.call_id='%s' AND NEW.notified_at IS NOT NULL) EXECUTE FUNCTION callback_fixture_reject()`, pending[0]))
	// Ensure deterministic oldest due_at regardless of clock granularity.
	exec("UPDATE call_callback_reminders SET due_at=NOW()-INTERVAL '2 minutes' WHERE call_id=$1", pending[0])
	snapshot := func() string {
		t.Helper()
		var row string
		if e := db.QueryRow(ctx, "SELECT to_jsonb(r)::text FROM call_callback_reminders r WHERE call_id=$1 AND user_id=$2", pending[0], ids[1]).Scan(&row); e != nil {
			t.Fatal(e)
		}
		return row
	}
	before := snapshot()
	if processed, e := s.processCallbackReminder(ctx); e == nil || processed {
		t.Fatalf("failed marker committed: %v %v", processed, e)
	}
	state(pending[0], false, false)
	if got := snapshot(); got != before {
		t.Fatal("statement failure changed reminder")
	}
	none(1)
	exec("DROP TRIGGER callback_fixture_reject ON call_callback_reminders")
	// Exercise a real commit failure separately from the statement error.
	exec(fmt.Sprintf(`CREATE CONSTRAINT TRIGGER callback_fixture_reject AFTER UPDATE ON call_callback_reminders DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (OLD.call_id='%s' AND NEW.notified_at IS NOT NULL) EXECUTE FUNCTION callback_fixture_reject()`, pending[0]))
	if processed, e := s.processCallbackReminder(ctx); e == nil || processed || !strings.Contains(e.Error(), "fixture rejection") {
		t.Fatalf("deferred marker failure: %v %v", processed, e)
	}
	state(pending[0], false, false)
	if got := snapshot(); got != before {
		t.Fatal("commit failure changed reminder")
	}
	none(0)
	none(1)
	none(2)
	cancelledCtx, cancelJob := context.WithCancel(ctx)
	cancelJob()
	if processed, e := s.processCallbackReminder(cancelledCtx); e == nil || processed {
		t.Fatalf("cancelled context changed marker: %v %v", processed, e)
	}
	state(pending[0], false, false)
	none(1)
	exec("DROP TRIGGER callback_fixture_reject ON call_callback_reminders")

	// Change authorization inside the marker transaction, before publication.
	// The initial eligibility check succeeds, the committed block must suppress the event.
	exec(fmt.Sprintf(`CREATE FUNCTION callback_fixture_block() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(%d,%d); RETURN NEW; END; $$`, ids[1], ids[0]))
	defer exec("DROP FUNCTION callback_fixture_block() CASCADE")
	exec(fmt.Sprintf(`CREATE TRIGGER callback_fixture_block AFTER UPDATE ON call_callback_reminders FOR EACH ROW WHEN (OLD.call_id='%s' AND NEW.notified_at IS NOT NULL) EXECUTE FUNCTION callback_fixture_block()`, pending[0]))
	run()
	state(pending[0], true, false)
	none(1)
	exec("DROP TRIGGER callback_fixture_block ON call_callback_reminders")
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])

	// Four workers drain the remainder without duplicating a scheduled instance.
	type drainResult struct {
		count int
		err   error
	}
	drained := make(chan drainResult, 4)
	start = make(chan struct{})
	for range 4 {
		go func() {
			<-start
			count := 0
			for {
				p, e := s.processCallbackReminder(ctx)
				if e != nil || !p {
					drained <- drainResult{count, e}
					return
				}
				count++
			}
		}()
	}
	close(start)
	total := 0
	for range 4 {
		r := <-drained
		if r.err != nil {
			t.Fatal(r.err)
		}
		total += r.count
	}
	if total != 31 {
		t.Fatalf("processed %d want 31", total)
	}
	want := make(map[string]bool, 31)
	for _, cid := range pending[1:] {
		state(cid, true, false)
		want[cid] = true
	}
	for range 31 {
		select {
		case m := <-channels[1]:
			var event callEvent
			if e := json.Unmarshal([]byte(m.Payload), &event); e != nil || event.Type != "call.reminder" || event.ConversationID != room || event.Call != nil || !want[event.CallID] {
				t.Fatalf("unexpected or duplicate reminder: %s", m.Payload)
			}
			delete(want, event.CallID)
		case <-time.After(2 * time.Second):
			t.Fatal("missing reminder")
		}
	}
	state(future, false, false)
	state(cancelID, false, true)
	none(0)
	none(1)
	none(2)

	t.Run("worker_stop_and_restart", func(t *testing.T) {
		// Reuse the future job and create one more scheduled callback.
		// Observe actual ticker delivery before stopping the worker.
		next := makeCall(0, false)
		call(1, "PUT", next, "", 200)
		row := func(id string) string {
			t.Helper()
			var raw string
			if err := db.QueryRow(ctx, "SELECT to_jsonb(r)::text FROM call_callback_reminders r WHERE call_id=$1 AND user_id=$2", id, ids[1]).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			return raw
		}
		nextBefore, cancelledBefore := row(next), row(cancelID)
		cycle := func(id string) {
			t.Helper()
			var count int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM call_callback_reminders WHERE notified_at IS NULL AND cancelled_at IS NULL AND due_at<=NOW()").Scan(&count); err != nil || count != 0 {
				t.Fatal("isolated callback queue not empty", count, err)
			}
			due(id)
			worker, stop := context.WithCancel(ctx)
			done := make(chan struct{})
			go func() {
				defer close(done)
				s.runCallbackReminders(worker)
			}()
			defer func() {
				stop()
				select {
				case <-done:
				case <-time.After(3 * time.Second):
					t.Error("callback worker did not stop")
				}
			}()
			deadline, cancel := context.WithTimeout(ctx, 8*time.Second)
			defer cancel()
			select {
			case msg := <-channels[1]:
				var ev callEvent
				if msg == nil || json.Unmarshal([]byte(msg.Payload), &ev) != nil || ev.Type != "call.reminder" || ev.CallID != id || ev.ConversationID != room {
					t.Fatal("incorrect callback worker delivery")
				}
			case <-deadline.Done():
				t.Fatal("callback worker delivery timed out")
			}
			stop()
			select {
			case <-done:
			case <-deadline.Done():
				t.Fatal("callback worker shutdown timed out")
			}
			state(id, true, false)
			none(0)
			none(1)
			none(2)
		}
		cycle(future)
		futureAfter := row(future)
		if row(next) != nextBefore || row(cancelID) != cancelledBefore {
			t.Fatal("worker changed future or cancelled reminder")
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if row(future) != futureAfter || row(next) != nextBefore {
			t.Fatal("migration changed completed or scheduled reminder")
		}
		cycle(next)
		if row(future) != futureAfter || row(cancelID) != cancelledBefore {
			t.Fatal("restarted worker changed previous reminders")
		}
	})
}
