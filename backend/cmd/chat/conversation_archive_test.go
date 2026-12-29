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

func TestConversationArchiveIntegration(t *testing.T) {
	dsn, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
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
	if err = database.MigrateScheduledMessages(ctx, db); err != nil {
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
	secret := "conversation-archive-synthetic"
	var ids [4]int64
	var tokens [4]string
	sid := "aa000000-0000-4000-8000-000000000086"
	for i := range ids {
		name := fmt.Sprintf("archive_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	var rooms [3]int64
	for i := range rooms {
		if err = db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group',$1,$2) RETURNING id`, fmt.Sprintf("archiveQA %d", i), ids[0]).Scan(&rooms[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", rooms[i])
		for j, role := range []string{"owner", "admin", "member"} {
			exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", rooms[i], ids[j], role)
		}
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/conversations": s.listConversations, "GET /api/conversations/unread": s.unreadSummary,
		"PUT /api/conversations/{id}/archive": s.setConversationArchive, "DELETE /api/conversations/{id}/archive": s.setConversationArchive,
		"PUT /api/conversations/{id}/pin": s.setConversationPin, "POST /api/conversations/{id}/messages": s.createMessage,
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	request := func(user int, method, path, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		return w
	}
	call := func(user int, method, path, body string, status int) []byte {
		t.Helper()
		w := request(user, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	path := func(room int64, action string) string { return fmt.Sprintf("/api/conversations/%d/%s", room, action) }
	base := "/api/conversations"
	list := func(user int, query string) []conversation {
		t.Helper()
		var values []conversation
		if err := json.Unmarshal(call(user, "GET", base+query, "", 200), &values); err != nil {
			t.Fatal(err)
		}
		return values
	}
	find := func(items []conversation, id int64) (conversation, bool) {
		for _, v := range items {
			if v.ID == id {
				return v, true
			}
		}
		return conversation{}, false
	}
	unread := func(user int, want int64) {
		t.Helper()
		var counts map[string]int64
		if err := json.Unmarshal(call(user, "GET", base+"/unread", "", 200), &counts); err != nil || counts["unreadCount"] != want {
			t.Fatalf("unread: %+v want %d, %v", counts, want, err)
		}
	}
	room := rooms[0]
	archive := path(room, "archive")
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2]), userChannel(ids[3])}
	withEvents := func(want bool, attempt func()) {
		t.Helper()
		sub := rdb.Subscribe(ctx, channels...)
		defer sub.Close()
		for range channels {
			if _, err := sub.Receive(ctx); err != nil {
				t.Fatal(err)
			}
		}
		attempt()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "archive-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channels[0], marker).Result(); err != nil || n != 1 {
			t.Fatal("archive marker", n, err)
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
			var v realtimeEvent
			if !want || seen || msg.Channel != channels[0] || json.Unmarshal([]byte(msg.Payload), &v) != nil || v != (realtimeEvent{Type: "conversation.updated", ConversationID: room}) {
				t.Fatal("unexpected or duplicate archive notification")
			}
			seen = true
		}
		if seen != want {
			t.Fatal("missing archive owner event")
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY conversation_id,user_id),'[]') FROM conversation_members m WHERE conversation_id=ANY($1::bigint[])),
 'archives',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY conversation_id,user_id),'[]') FROM conversation_archives a WHERE conversation_id=ANY($1::bigint[])),
 'messages',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY id),'[]') FROM messages m WHERE conversation_id=ANY($1::bigint[])))::text`, rooms[:]).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failCommit := func(event, row, method, endpoint string) {
		t.Helper()
		before := snapshot()
		own := string(call(0, "GET", base, "", 200))
		archived := string(call(0, "GET", base+"?archived=true", "", 200))
		peer := string(call(1, "GET", base, "", 200))
		unreadBefore := string(call(0, "GET", base+"/unread", "", 200))
		name := fmt.Sprintf("fixture_archive_commit_%d", room)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture archive commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON conversation_archives DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.conversation_id=%d AND %s.user_id=%d) EXECUTE FUNCTION %s()", name, event, row, room, row, ids[0], name))
		defer exec("DROP TRIGGER " + name + " ON conversation_archives")
		withEvents(false, func() { call(0, method, endpoint, "", 500) })
		if snapshot() != before || string(call(0, "GET", base, "", 200)) != own || string(call(0, "GET", base+"?archived=true", "", 200)) != archived || string(call(1, "GET", base, "", 200)) != peer || string(call(0, "GET", base+"/unread", "", 200)) != unreadBefore {
			t.Fatal("failed archive operation changed durable rows or projections", event)
		}
	}
	send := func(user int, text string) {
		t.Helper()
		call(user, "POST", path(room, "messages"), fmt.Sprintf(`{"text":%q}`, text), 201)
	}
	send(1, "first")
	unread(0, 1)
	call(0, "PUT", path(room, "pin"), "", 200)
	failCommit("INSERT", "NEW", "PUT", archive)
	withEvents(true, func() { call(0, "PUT", archive, "", 200) })
	call(0, "PUT", archive, "", 200)
	call(3, "PUT", archive, "", 403)
	if _, ok := find(list(0, ""), room); ok {
		t.Fatal("archive visible in main")
	}
	if v, ok := find(list(0, "?archived=true"), room); !ok || !v.Archived || v.PinnedAt != nil {
		t.Fatalf("archive not unpinned: %+v", v)
	}
	if v, ok := find(list(1, ""), room); !ok || v.Archived {
		t.Fatal("other participant affected")
	}
	if _, ok := find(list(0, "?q=archiveQA"), room); !ok {
		t.Fatal("search hid archived room")
	}
	if _, ok := find(list(0, fmt.Sprintf("?id=%d", room)), room); !ok {
		t.Fatal("exact lookup hid archive")
	}
	unread(0, 0)
	send(1, "second")
	if v, ok := find(list(0, ""), room); !ok || v.Archived {
		t.Fatal("new message did not restore")
	}
	unread(0, 2)
	call(0, "PUT", archive, "", 200)
	exec("INSERT INTO group_notification_preferences(conversation_id,user_id,message_notifications) VALUES($1,$2,FALSE)", room, ids[0])
	send(1, "muted message")
	if _, ok := find(list(0, "?archived=true"), room); !ok {
		t.Fatal("muted room restored")
	}
	unread(0, 0)
	exec("UPDATE group_notification_preferences SET message_notifications=TRUE WHERE conversation_id=$1 AND user_id=$2", room, ids[0])
	if _, ok := find(list(0, "?archived=true"), room); !ok {
		t.Fatal("unmuting restored old messages")
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1])
	send(1, "blocked message")
	if _, ok := find(list(0, "?archived=true"), room); !ok {
		t.Fatal("blocked sender restored room")
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[1])
	call(0, "PUT", path(rooms[1], "archive"), "", 200)
	page0, page1 := list(0, "?archived=true&limit=1&offset=0"), list(0, "?archived=true&limit=1&offset=1")
	if len(page0) != 1 || len(page1) != 1 || page0[0].ID == page1[0].ID {
		t.Fatalf("paging %+v %+v", page0, page1)
	}
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", room, ids[0])
	if _, ok := find(list(0, "?archived=true"), room); ok {
		t.Fatal("locked archive visible")
	}
	if _, ok := find(list(0, "?q=archiveQA"), room); ok {
		t.Fatal("locked archive leaked via search")
	}
	call(0, "DELETE", archive, "", 423)
	key := chatLockSessionKey(ids[0], sid)
	if err = rdb.Set(ctx, key, "1", time.Minute).Err(); err != nil {
		t.Fatal(err)
	}
	defer rdb.Del(context.Background(), key)
	if _, ok := find(list(0, "?archived=true"), room); !ok {
		t.Fatal("unlocked archive hidden")
	}
	failCommit("DELETE", "OLD", "PUT", path(room, "pin"))
	withEvents(true, func() { call(0, "PUT", path(room, "pin"), "", 200) })
	if v, ok := find(list(0, ""), room); !ok || v.Archived || v.PinnedAt == nil {
		t.Fatal("pin failed to restore archive")
	}
	call(0, "PUT", archive, "", 200)
	scheduled, err := s.createScheduledMessage(ctx, room, ids[1], scheduleMessageInput{Text: "scheduled", SendAt: time.Now().Add(time.Minute), ClientID: "archive-scheduled"})
	if err != nil {
		t.Fatal(err)
	}
	exec("UPDATE scheduled_messages SET send_at=NOW()-interval '1 second' WHERE id=$1", scheduled.ID)
	if _, _, processed, err := s.dispatchScheduledMessage(ctx); err != nil || !processed {
		t.Fatalf("dispatch: %v %v", processed, err)
	}
	if _, ok := find(list(0, ""), room); !ok {
		t.Fatal("scheduled message did not restore")
	}
	// Two simultaneous senders hold different membership locks. Archive rows
	// are independent, so both writes can commit without lock upgrades.
	call(0, "PUT", archive, "", 200)
	call(1, "PUT", archive, "", 200)
	status := make(chan int, 2)
	go func() { status <- request(0, "POST", path(room, "messages"), `{"text":"concurrent one"}`).Code }()
	go func() { status <- request(1, "POST", path(room, "messages"), `{"text":"concurrent two"}`).Code }()
	if a, b := <-status, <-status; a != 201 || b != 201 {
		t.Fatalf("concurrent writes %d %d", a, b)
	}
	call(0, "PUT", archive, "", 200)
	failCommit("DELETE", "OLD", "DELETE", archive)
	withEvents(true, func() { call(0, "DELETE", archive, "", 200) })
	call(0, "DELETE", archive, "", 200)
	if _, ok := find(list(0, ""), room); !ok {
		t.Fatal("explicit restore failed")
	}
	// Replaying migrations must retain each account's independent archive,
	// pin, unread cursor and message history, including scheduled delivery.
	projections := func() []string {
		t.Helper()
		var views []string
		for _, actor := range []int{0, 1, 2} {
			for _, query := range []string{"", "?archived=true", "?q=archiveQA", "?archived=true&limit=1&offset=0", "?archived=true&limit=1&offset=1", "/unread"} {
				views = append(views, string(call(actor, "GET", base+query, "", 200)))
			}
		}
		return views
	}
	before := snapshot()
	beforeViews := projections()
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if snapshot() != before || !slices.Equal(projections(), beforeViews) {
			t.Fatal("migration replay changed archive, pin, unread or history")
		}
	}
}
