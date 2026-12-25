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
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestCreateCallEligibleRecipientEventsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 40*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [6]int64
	var tokens [6]string
	var rooms []int64
	t.Cleanup(func() {
		c, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		if _, e := db.Exec(c, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", rooms); e != nil {
			t.Error(e)
		}
		if _, e := db.Exec(c, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids[:]); e != nil {
			t.Error(e)
		}
	})
	prefix := fmt.Sprintf("call_recipients_%d_", time.Now().UnixNano())
	for i := range ids {
		name := fmt.Sprintf("%s%d", prefix, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("fixture-only", ids[i], name, name)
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
	newRoom := func(kind string, members []int64) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,'fixture',$2) RETURNING id", kind, ids[0]).Scan(&id); err != nil {
			t.Fatal(err)
		}
		rooms = append(rooms, id)
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,uid,CASE WHEN uid=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) uid", id, ids[0], members)
		return id
	}
	group := newRoom("group", ids[:5])
	exec("UPDATE conversation_members SET role='admin' WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	// Only the creator's two-way blocks determine the initial invitation set.
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$4),($4,$1),($5,$1),($2,$3)", ids[0], ids[1], ids[2], ids[3], ids[4])
	channels := make([]string, len(ids))
	for i, id := range ids {
		channels[i] = authx.UserChannel(id)
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for i := 0; i < len(channels); i++ {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	events := sub.Channel()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, liveKitURL: "wss://rtc.example.invalid", liveKitAPIKey: "fixture", liveKitAPISecret: "fixture-not-a-real-secret"}
	handler := authx.Middleware("fixture-only", http.HandlerFunc(s.createCall))
	call := func(actor int, group int64, want int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest("POST", "/api/calls", strings.NewReader(fmt.Sprintf("{\"conversationId\":%d,\"mediaType\":\"audio\"}", group))).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != want {
			t.Fatalf("call status %d want %d: %s", rec.Code, want, rec.Body.String())
		}
		return rec
	}
	rec := call(0, group, 201)
	var c callSession
	if err = json.Unmarshal(rec.Body.Bytes(), &c); err != nil || c.ID == "" || c.RoomName != "" || strings.Contains(rec.Body.String(), `"roomName"`) {
		t.Fatal("unexpected call response")
	}
	rows, err := db.Query(ctx, "SELECT user_id,role,joined_at IS NOT NULL FROM call_participants WHERE call_id=$1 ORDER BY user_id", c.ID)
	if err != nil {
		t.Fatal(err)
	}
	wantRoles := []string{"host", "cohost", "participant"}
	count := 0
	for rows.Next() {
		var user int64
		var role string
		var joined bool
		if err := rows.Scan(&user, &role, &joined); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		if count >= 3 || user != ids[count] || role != wantRoles[count] || joined != (count == 0) {
			rows.Close()
			t.Fatalf("unexpected invitation user=%d role=%s joined=%t", user, role, joined)
		}
		count++
	}
	err = rows.Err()
	rows.Close()
	if err != nil || count != 3 {
		t.Fatal("invitation count", count, err)
	}
	expected := map[string]bool{channels[0]: true, channels[1]: true, channels[2]: true}
	timer := time.NewTimer(3 * time.Second)
	defer timer.Stop()
	for len(expected) > 0 {
		select {
		case m := <-events:
			if m == nil || !expected[m.Channel] {
				t.Fatal("unexpected event recipient or duplicate")
			}
			var event callEvent
			if json.Unmarshal([]byte(m.Payload), &event) != nil || event.Type != "call.created" || event.CallID != c.ID || event.ConversationID != group || event.Call == nil || event.Call.RoomName != "" || strings.Contains(m.Payload, `"roomName"`) {
				t.Fatal("unexpected event payload")
			}
			delete(expected, m.Channel)
		case <-timer.C:
			t.Fatal("missing invitation events")
		}
	}
	select {
	case <-events:
		t.Fatal("event delivered to blocked or unrelated account")
	case <-time.After(150 * time.Millisecond):
	}
	call(0, group, 409)
	call(5, group, 403)
	direct := newRoom("direct", []int64{ids[0], ids[3]})
	call(0, direct, 403)
	blockedGroup := newRoom("group", []int64{ids[0], ids[3], ids[4]})
	call(0, blockedGroup, 409)
}

func TestPublishCallEventBatchesExactlyOnceIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("disposable Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	trace := &expiryRedisTrace{}
	rdb.AddHook(trace)
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const count = 260
	ids := make([]int64, count)
	channels := make([]string, len(ids))
	expected := make(map[string]bool, len(ids))
	base := time.Now().UnixNano() / 1000
	for i := range ids {
		ids[i] = base + int64(i)
		channels[i] = authx.UserChannel(ids[i])
		expected[channels[i]] = true
	}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	events := sub.Channel()
	s := &server{redis: rdb}
	call := callSession{ID: "call_0123456789abcdef0123456789abcdef", ConversationID: 1}
	trace.trips.Store(0)
	trace.commands.Store(0)
	s.publishCallEvent(ctx, ids, "call.updated", call)
	if trips, commands := trace.trips.Load(), trace.commands.Load(); trips > 3 || commands != count {
		t.Fatalf("fanout must deliver %d publications with at most 3 bounded pipelines: trips=%d commands=%d", count, trips, commands)
	}
	for len(expected) > 0 {
		select {
		case m := <-events:
			if m == nil || !expected[m.Channel] {
				t.Fatal("duplicate or unexpected recipient")
			}
			var ev callEvent
			if err := json.Unmarshal([]byte(m.Payload), &ev); err != nil || ev.Type != "call.updated" || ev.CallID != call.ID || ev.Call == nil {
				t.Fatal("unexpected event payload")
			}
			delete(expected, m.Channel)
		case <-ctx.Done():
			t.Fatalf("missing %d events: %v", len(expected), ctx.Err())
		}
	}
	select {
	case <-events:
		t.Fatal("duplicate event after all recipients received")
	case <-time.After(100 * time.Millisecond):
	}
	trace.trips.Store(0)
	trace.commands.Store(0)
	s.publishRawEvent(ctx, ids[:1], callEvent{Type: "call.reminder", CallID: call.ID})
	if trips, commands := trace.trips.Load(), trace.commands.Load(); trips != 1 || commands != 1 {
		t.Fatalf("single event path: trips=%d commands=%d", trips, commands)
	}
	select {
	case m := <-events:
		if m == nil || m.Channel != channels[0] {
			t.Fatal("single event delivered to the wrong recipient")
		}
		var ev callEvent
		if json.Unmarshal([]byte(m.Payload), &ev) != nil || ev.Type != "call.reminder" {
			t.Fatal("single event payload changed")
		}
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
}
