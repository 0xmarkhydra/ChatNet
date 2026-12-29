package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestStructuredLocationsIntegration(t *testing.T) {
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
	var ids [4]int64
	var names, tokens, sessions [4]string
	for i := range ids {
		names[i] = fmt.Sprintf("loc_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sessions[i] = testMLSUUID(t)
		if _, err = db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", "fixture-"+sessions[i], ids[i], sessions[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("location-test", ids[i], names[i], names[i], sessions[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','location fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member'),($1,$4,'member')", room, ids[0], ids[1], ids[2])
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"POST /api/conversations/{id}/locations": s.createLocation, "GET /api/messages/{id}/location": s.getLocation, "PUT /api/messages/{id}/location": s.updateLocation, "DELETE /api/messages/{id}/location": s.stopLocation, "GET /api/conversations/{id}/messages": s.listMessages,
	} {
		mux.Handle(path, authx.Middleware("location-test", h))
	}
	call := func(actor int, method, path, body string, status int) []byte {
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
	createPath := fmt.Sprintf("/api/conversations/%d/locations", room)
	path := func(id int64) string { return fmt.Sprintf("/api/messages/%d/location", id) }
	body := func(client, kind string, minutes int) string {
		return fmt.Sprintf(`{"clientId":%q,"kind":%q,"latitude":12.345678,"longitude":34.567891,"durationMinutes":%d}`, client, kind, minutes)
	}
	create := func(client, kind string, minutes int) message {
		t.Helper()
		var m message
		if err := json.Unmarshal(call(0, "POST", createPath, body(client, kind, minutes), 201), &m); err != nil || m.ID == 0 || m.Kind != kind || strings.Contains(m.Text, "12.345678") {
			t.Fatalf("message %+v %v", m, err)
		}
		return m
	}
	read := func(actor int, id int64) locationState {
		t.Helper()
		var l locationState
		if err := json.Unmarshal(call(actor, "GET", path(id), "", 200), &l); err != nil {
			t.Fatal(err)
		}
		return l
	}
	// atAge sends a request whose previous location is exactly age old, however
	// slow the machine is: the request waits on a lock while the test dates that
	// location against the request's own transaction time.
	atAge := func(age, lockSQL, dateSQL string, id int64, method, path, body string, status int) {
		t.Helper()
		hold, err := db.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer hold.Rollback(context.Background())
		var pid int
		if err = hold.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&pid); err != nil {
			t.Fatal(err)
		}
		if _, err = hold.Exec(ctx, lockSQL); err != nil {
			t.Fatal(err)
		}
		done := make(chan *httptest.ResponseRecorder, 1)
		go func() {
			r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
			r.Header.Set("Authorization", "Bearer "+tokens[0])
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, r)
			done <- w
		}()
		var started time.Time
		for started.IsZero() {
			err = db.QueryRow(ctx, "SELECT xact_start FROM pg_stat_activity WHERE $1=ANY(pg_blocking_pids(pid))", pid).Scan(&started)
			if err != nil && !errors.Is(err, pgx.ErrNoRows) {
				t.Fatal(err)
			}
			select {
			case w := <-done:
				t.Fatalf("request did not wait for the lock: %d %s", w.Code, w.Body.String())
			case <-time.After(5 * time.Millisecond):
			}
		}
		if _, err = hold.Exec(ctx, dateSQL, id, started, age); err != nil {
			t.Fatal(err)
		}
		if err = hold.Commit(ctx); err != nil {
			t.Fatal(err)
		}
		if w := <-done; w.Code != status {
			t.Fatalf("%s after %s got %d want %d: %s", method, age, w.Code, status, w.Body.String())
		}
	}
	clearRate := func() {
		exec("UPDATE messages SET created_at=NOW()-interval '2 seconds' WHERE conversation_id=$1 AND user_id=$2 AND kind IN ('location','live_location')", room, ids[0])
	}
	checkInactive := func(actor int, id int64) {
		t.Helper()
		l := read(actor, id)
		if l.Active || l.Coordinates != nil {
			t.Fatalf("inactive coordinates leak %+v", l)
		}
	}
	checkWiped := func(id int64) {
		t.Helper()
		var wiped bool
		if err := db.QueryRow(ctx, "SELECT payload IS NULL AND stopped_at IS NOT NULL FROM message_structured_data WHERE message_id=$1", id).Scan(&wiped); err != nil || !wiped {
			t.Fatalf("not wiped %v %v", wiped, err)
		}
	}
	call(0, "POST", createPath, `{"clientId":"invalid","kind":"location","latitude":91,"longitude":0}`, 400)
	call(0, "POST", createPath, `{"clientId":"missing","kind":"location","latitude":0}`, 400)
	call(0, "POST", createPath, body("bad-duration", "live_location", 5), 400)
	call(3, "POST", createPath, body("outsider", "location", 0), 403)
	static := create("static", "location", 0)
	call(0, "POST", createPath, body("static", "location", 0), 200)
	sendLock := fmt.Sprintf("SELECT pg_advisory_xact_lock(hashtextextended('chatnet:location:%d:%d',0))", room, ids[0])
	const dateSend = "UPDATE messages SET created_at=$2::timestamptz-$3::text::interval WHERE id=$1"
	atAge("999 milliseconds", sendLock, dateSend, static.ID, "POST", createPath, body("rapid", "location", 0), 429)
	atAge("1 second", sendLock, dateSend, static.ID, "POST", createPath, body("spaced", "location", 0), 201)
	call(3, "GET", path(static.ID), "", 404)
	if l := read(1, static.ID); !l.Active || l.Coordinates == nil || *l.Coordinates.Latitude != 12.345678 || l.ExpiresAt != nil {
		t.Fatalf("static %+v", l)
	}
	search := call(1, "GET", fmt.Sprintf("/api/conversations/%d/messages?search=Location", room), "", 200)
	if strings.Contains(string(search), "12.345678") || strings.Contains(string(search), "34.567891") {
		t.Fatal("coordinates leaked in search")
	}
	clearRate()
	live := create("live", "live_location", 15)
	if l := read(1, live.ID); !l.Active || l.ExpiresAt == nil || time.Until(*l.ExpiresAt) < 14*time.Minute {
		t.Fatalf("live %+v", l)
	}
	call(1, "PUT", path(live.ID), `{"latitude":1,"longitude":2}`, 404)
	call(0, "PUT", path(live.ID), `{"latitude":0,"longitude":-181}`, 400)
	updateLock := fmt.Sprintf("SELECT 1 FROM message_structured_data WHERE message_id=%d FOR UPDATE", live.ID)
	const dateUpdate = "UPDATE message_structured_data SET updated_at=$2::timestamptz-$3::text::interval WHERE message_id=$1"
	atAge("4999 milliseconds", updateLock, dateUpdate, live.ID, "PUT", path(live.ID), `{"latitude":1,"longitude":2}`, 429)
	atAge("5 seconds", updateLock, dateUpdate, live.ID, "PUT", path(live.ID), `{"latitude":1,"longitude":2}`, 204)
	if l := read(2, live.ID); !l.Active || l.Coordinates == nil || *l.Coordinates.Latitude != 1 || *l.Coordinates.Longitude != 2 {
		t.Fatalf("updated %+v", l)
	}
	var payload string
	if err = db.QueryRow(ctx, "SELECT payload::text FROM message_structured_data WHERE message_id=$1", live.ID).Scan(&payload); err != nil || strings.Contains(payload, "12.345678") {
		t.Fatalf("old point retained %q %v", payload, err)
	}
	// An unsuccessful update or stop cannot discard the previous private
	// point or tell other devices that its state changed.
	channels := make([]string, len(ids))
	for i, id := range ids {
		channels[i] = authx.UserChannel(id)
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	checkEvents := func(want bool) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "location-fixture-" + uuid.NewString()
		if n, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || n != 1 {
			t.Fatal("location fixture barrier failed", e)
		}
		seen := map[string]bool{}
		for {
			m, e := sub.ReceiveMessage(wait)
			if e != nil {
				t.Fatal(e)
			}
			if m.Channel == channels[0] && m.Payload == marker {
				break
			}
			var event realtimeEvent
			if !want || seen[m.Channel] || m.Channel != channels[0] && m.Channel != channels[1] && m.Channel != channels[2] || json.Unmarshal([]byte(m.Payload), &event) != nil || event.Type != "location.updated" || event.MessageID != live.ID || event.ConversationID != room || event.Message != nil || strings.Contains(m.Payload, "latitude") || strings.Contains(m.Payload, "longitude") {
				t.Fatal("unexpected, duplicated, or private location event")
			}
			seen[m.Channel] = true
		}
		if want && len(seen) != 3 {
			t.Fatal("missing location update event")
		}
	}
	snapshot := func(id int64) string {
		t.Helper()
		var raw string
		if e := db.QueryRow(ctx, "SELECT jsonb_build_object('message',to_jsonb(m),'data',to_jsonb(d))::text FROM messages m JOIN message_structured_data d ON d.message_id=m.id WHERE m.id=$1", id).Scan(&raw); e != nil {
			t.Fatal(e)
		}
		return raw
	}
	withFault := func(id int64, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("fixture_location_commit_%d", id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture location commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON message_structured_data DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.message_id=%d) EXECUTE FUNCTION %s()", name, id, name))
		defer exec("DROP TRIGGER " + name + " ON message_structured_data")
		attempt()
	}
	exec("UPDATE message_structured_data SET updated_at=NOW()-INTERVAL '6 seconds' WHERE message_id=$1", live.ID)
	before := snapshot(live.ID)
	const newPoint = `{"latitude":3,"longitude":4}`
	withFault(live.ID, func() { call(0, "PUT", path(live.ID), newPoint, 503) })
	if snapshot(live.ID) != before {
		t.Fatal("failed point update changed durable location")
	}
	for _, actor := range []int{1, 2} {
		if l := read(actor, live.ID); !l.Active || l.Coordinates == nil || *l.Coordinates.Latitude != 1 || *l.Coordinates.Longitude != 2 {
			t.Fatal("failed update changed visible point")
		}
	}
	checkEvents(false)
	call(0, "PUT", path(live.ID), newPoint, 204)
	checkEvents(true)
	for _, actor := range []int{1, 2} {
		if l := read(actor, live.ID); !l.Active || l.Coordinates == nil || *l.Coordinates.Latitude != 3 || *l.Coordinates.Longitude != 4 {
			t.Fatal("retry did not synchronize point")
		}
	}
	call(1, "DELETE", path(live.ID), "", 404)
	before = snapshot(live.ID)
	withFault(live.ID, func() { call(0, "DELETE", path(live.ID), "", 503) })
	if snapshot(live.ID) != before {
		t.Fatal("failed stop changed durable location")
	}
	if l := read(1, live.ID); !l.Active || l.Coordinates == nil || *l.Coordinates.Latitude != 3 || *l.Coordinates.Longitude != 4 {
		t.Fatal("failed stop removed current point")
	}
	checkEvents(false)
	call(0, "DELETE", path(live.ID), "", 204)
	checkEvents(true)
	call(0, "DELETE", path(live.ID), "", 204)
	checkInactive(1, live.ID)
	checkWiped(live.ID)
	call(0, "PUT", path(live.ID), `{"latitude":1,"longitude":2}`, 409)
	clearRate()
	expired := create("expired", "live_location", 60)
	exec("UPDATE message_structured_data SET expires_at=NOW()-interval '1 second' WHERE message_id=$1", expired.ID)
	clearRate()
	otherExpired := create("other-expired", "live_location", 15)
	exec("UPDATE message_structured_data SET expires_at=NOW()-interval '1 second' WHERE message_id=$1", otherExpired.ID)
	clearRate()
	active := create("active-during-expiry", "live_location", 480)
	points := []int64{expired.ID, otherExpired.ID, static.ID, active.ID}
	beforeExpiry := map[int64]string{}
	for _, id := range points {
		beforeExpiry[id] = snapshot(id)
	}
	checkInactive(1, expired.ID)
	checkInactive(2, otherExpired.ID)
	// The worker's failed transaction must not partially wipe the batch;
	// both expired points remain hidden through the read API regardless.
	withFault(otherExpired.ID, func() {
		if e := s.expireLiveLocations(ctx); e == nil {
			t.Fatal("expiry worker ignored deferred commit failure")
		}
	})
	for _, id := range points {
		if snapshot(id) != beforeExpiry[id] {
			t.Fatal("failed expiry changed a durable point")
		}
	}
	for _, id := range []int64{expired.ID, otherExpired.ID} {
		checkInactive(1, id)
		checkInactive(2, id)
		call(3, "GET", path(id), "", 404)
	}
	if err = s.expireLiveLocations(ctx); err != nil {
		t.Fatal(err)
	}
	checkWiped(expired.ID)
	checkWiped(otherExpired.ID)
	for _, id := range []int64{static.ID, active.ID} {
		if snapshot(id) != beforeExpiry[id] {
			t.Fatal("expiry worker wiped protected point")
		}
		if l := read(1, id); !l.Active || l.Coordinates == nil || *l.Coordinates.Latitude != 12.345678 || *l.Coordinates.Longitude != 34.567891 {
			t.Fatal("protected point unavailable after expiry")
		}
	}
	afterExpiry := map[int64]string{}
	for _, id := range points {
		afterExpiry[id] = snapshot(id)
	}
	if err = s.expireLiveLocations(ctx); err != nil {
		t.Fatal(err)
	}
	for _, id := range points {
		if snapshot(id) != afterExpiry[id] {
			t.Fatal("expiry replay changed finalized state")
		}
	}
	t.Run("worker_stop_and_restart", func(t *testing.T) {
		// Model the passage of time for synthetic locations. Observe the
		// actual worker's field update, then stop it before the next expiry.
		clearRate()
		first := create("worker-expiry-first", "live_location", 15)
		clearRate()
		future := create("worker-expiry-future", "live_location", 480)
		futureBefore, staticBefore, activeBefore := snapshot(future.ID), snapshot(static.ID), snapshot(active.ID)
		cycle := func(id int64) {
			t.Helper()
			exec("UPDATE message_structured_data SET expires_at=NOW()-interval '1 second' WHERE message_id=$1", id)
			worker, stop := context.WithCancel(ctx)
			done := make(chan struct{})
			go func() {
				defer close(done)
				s.runLiveLocations(worker)
			}()
			defer func() {
				stop()
				select {
				case <-done:
				case <-time.After(3 * time.Second):
					t.Error("live location worker did not stop")
				}
			}()
			deadline, cancel := context.WithTimeout(ctx, 8*time.Second)
			defer cancel()
			ticker := time.NewTicker(10 * time.Millisecond)
			defer ticker.Stop()
			for {
				var wiped bool
				if err := db.QueryRow(deadline, "SELECT payload IS NULL AND stopped_at IS NOT NULL FROM message_structured_data WHERE message_id=$1", id).Scan(&wiped); err != nil {
					t.Fatal(err)
				}
				if wiped {
					break
				}
				select {
				case <-ticker.C:
				case <-deadline.Done():
					t.Fatal("worker did not clear expired location")
				}
			}
			stop()
			select {
			case <-done:
			case <-deadline.Done():
				t.Fatal("live location worker shutdown timed out")
			}
			checkWiped(id)
		}
		cycle(first.ID)
		firstAfter := snapshot(first.ID)
		if snapshot(future.ID) != futureBefore || snapshot(static.ID) != staticBefore || snapshot(active.ID) != activeBefore {
			t.Fatal("worker changed unexpired or static location")
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if snapshot(first.ID) != firstAfter || snapshot(future.ID) != futureBefore {
			t.Fatal("migration altered expired or future data")
		}
		cycle(future.ID)
		if snapshot(first.ID) != firstAfter || snapshot(static.ID) != staticBefore || snapshot(active.ID) != activeBefore {
			t.Fatal("worker restart changed earlier location or unrelated data")
		}
	})
	if t.Failed() {
		return
	}
	clearRate()
	blocked := create("blocked", "live_location", 480)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	checkInactive(2, blocked.ID)
	checkWiped(blocked.ID)
	call(1, "GET", path(blocked.ID), "", 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	clearRate()
	// A concurrent block must either reject start or wipe the new point before commit.
	start := make(chan struct{})
	createResult := make(chan *httptest.ResponseRecorder, 1)
	blockResult := make(chan error, 1)
	go func() {
		<-start
		r := httptest.NewRequest("POST", createPath, strings.NewReader(body("race", "live_location", 15))).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[0])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		createResult <- w
	}()
	go func() {
		<-start
		_, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
		blockResult <- err
	}()
	close(start)
	w := <-createResult
	if err := <-blockResult; err != nil {
		t.Fatal(err)
	}
	if w.Code == 201 {
		var m message
		if err := json.Unmarshal(w.Body.Bytes(), &m); err != nil {
			t.Fatal(err)
		}
		checkWiped(m.ID)
		checkInactive(2, m.ID)
	} else if w.Code != 403 {
		t.Fatalf("start/block race %d: %s", w.Code, w.Body.String())
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	clearRate()
	left := create("left", "live_location", 15)
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[0])
	checkInactive(1, left.ID)
	checkWiped(left.ID)
	call(0, "GET", path(left.ID), "", 404)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", room, ids[0])
	clearRate()
	logout := create("logout", "live_location", 15)
	exec("DELETE FROM auth_sessions WHERE session_id=$1::uuid", sessions[0])
	checkInactive(1, logout.ID)
	checkWiped(logout.ID)
	call(0, "PUT", path(logout.ID), `{"latitude":1,"longitude":2}`, 403)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
}
