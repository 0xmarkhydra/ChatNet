package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// One account, two sessions: only the session that entered the PIN may read
// the locked chat, over HTTP, over the event stream and through media links.
func TestLockedChatIsClosedPerSession(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid disposable database configuration")
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err := database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	insert := func(query string, args ...any) (id int64) {
		t.Helper()
		if err := db.QueryRow(ctx, query, args...).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}

	files := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "image/png")
		io.WriteString(w, "fixture")
	}))
	defer files.Close()
	for key, value := range map[string]string{
		"S3_ENDPOINT": files.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture",
		"S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true", "CHATNET_E2EE_EXPERIMENTAL": "0",
	} {
		t.Setenv(key, value)
	}

	stamp := time.Now().UnixNano()
	user := func(name string) int64 {
		name = fmt.Sprintf("%s_%d", name, stamp)
		id := insert(`INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name)
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
			defer stop()
			if tag, err := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", id); err != nil || tag.RowsAffected() != 1 {
				t.Error("locked chat fixture user cleanup failed", err)
			}
		})
		return id
	}
	owner, peer := user("lock_owner"), user("lock_peer")
	group := insert(`INSERT INTO conversations(type,name,created_by) VALUES('group','secret group',$1) RETURNING id`, owner)
	t.Cleanup(func() {
		cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		if tag, err := db.Exec(cleanup, "DELETE FROM conversations WHERE id=$1", group); err != nil || tag.RowsAffected() != 1 {
			t.Error("locked chat fixture conversation cleanup failed", err)
		}
	})
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role,locked_at) VALUES($1,$2,'owner',NOW()),($1,$3,'member',NULL)`, group, owner, peer)
	msg := insert(`INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'secret text') RETURNING id`, group, owner)
	attachment := insert(`INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'a.png','image/png',7,'image') RETURNING id`,
		msg, fmt.Sprintf("s3://fixture/chatnet/chat/%d/a.png", owner))
	exec(`INSERT INTO message_pins(message_id,pinned_by) VALUES($1,$2)`, msg, owner)

	const secret = "lock-access-test"
	s := &server{db: db, redis: rdb, jwtSecret: secret, storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/conversations/{id}/messages":           s.listMessages,
		"GET /api/conversations/{id}/pins":               s.listPinnedMessages,
		"GET /api/conversations/{id}/channels":           s.listGroupChannels,
		"GET /api/conversations/{id}/activities":         s.listGroupActivities,
		"GET /api/conversations/{id}/scheduled-messages": s.listScheduledMessages,
		"GET /api/contacts/{id}/common-groups":           s.listCommonGroups,
		"GET /api/messages/{id}/reactions":               s.listMessageReactionUsers,
		"POST /api/messages/{id}/reactions":              s.toggleMessageReaction,
		"PATCH /api/messages/{id}":                       s.editMessage,
		"DELETE /api/messages/{id}":                      s.deleteMessage,
		"PUT /api/messages/{id}/pin":                     s.setMessagePin,
		"GET /api/events":                                s.events,
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
	web := httptest.NewServer(mux)
	var readers sync.WaitGroup
	defer func() {
		// Stop the SSE request before closing the server and database fixture.
		cancel()
		web.Close()
		readers.Wait()
	}()

	type session struct{ id, token string }
	newSession := func(userID int64, n int) session {
		id := fmt.Sprintf("00000000-0000-4000-8000-%012d", (stamp+int64(n))%1e12)
		token, err := authx.Sign(secret, userID, "fixture", "fixture", id)
		if err != nil {
			t.Fatal(err)
		}
		exec(`INSERT INTO auth_sessions(token_hash,session_id,user_id,expires_at) VALUES($1::text,$1::uuid,$2,NOW()+INTERVAL '1 hour')`, id, userID)
		return session{id, token}
	}
	open, closed := newSession(owner, 1), newSession(owner, 2)
	key := chatLockSessionKey(owner, open.id)
	presence := presenceKey(owner)
	keys := []string{key, presence, presence + ":streams", presence + ":offlineSince"}
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("locked chat fixture Redis keys not empty", err)
	}
	unlock := func() {
		t.Helper()
		if err := rdb.Set(ctx, key, "1", time.Minute).Err(); err != nil {
			t.Fatal(err)
		}
	}
	t.Cleanup(func() {
		cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error("locked chat fixture key cleanup failed", err)
		}
	})
	unlock()

	call := func(as session, method, path, body string, want int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+as.token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s: status %d want %d: %s", method, path, w.Code, want, w.Body.String())
		}
		return w.Body.String()
	}
	room, message := fmt.Sprintf("/api/conversations/%d", group), fmt.Sprintf("/api/messages/%d", msg)
	for _, path := range []string{room + "/messages", room + "/pins", room + "/channels", room + "/activities", room + "/scheduled-messages", message + "/reactions"} {
		call(closed, "GET", path, "", 423)
		call(open, "GET", path, "", 200)
	}
	call(closed, "POST", message+"/reactions", `{"emoji":"👍"}`, 423)
	call(closed, "PATCH", message, `{"text":"changed"}`, 423)
	call(closed, "PUT", message+"/pin", "", 423)
	call(closed, "DELETE", message, "", 423)
	// Group tools and history go through the real routes.
	routes := s.routes()
	route := func(as session, method, path, body string, want int) {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+as.token)
		w := httptest.NewRecorder()
		routes.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s: status %d want %d: %s", method, path, w.Code, want, w.Body.String())
		}
	}
	for _, c := range []struct{ method, path, body string }{
		{"DELETE", room + "/history", ""},
		{"GET", room + "/members", ""},
		{"GET", room + "/group-settings", ""},
		{"PATCH", room + "/group-settings", `{}`},
		{"GET", room + "/admin-audit", ""},
		{"POST", room + "/activities", `{}`},
		{"POST", room + "/activities/1/vote", `{}`},
		{"PUT", room + "/activities/1/pin", ""},
	} {
		route(closed, c.method, c.path, c.body, 423)
	}
	route(open, "GET", room+"/members", "", 200)
	var hidden bool
	if err := db.QueryRow(ctx, `SELECT history_hidden FROM conversation_members WHERE conversation_id=$1 AND user_id=$2`, group, owner).Scan(&hidden); err != nil || hidden {
		t.Fatal("locked session cleared the history", hidden, err)
	}
	common := fmt.Sprintf("/api/contacts/%d/common-groups", peer)
	if body := call(closed, "GET", common, "", 200); strings.Contains(body, "secret group") {
		t.Fatal("locked group named in common groups")
	}
	if body := call(open, "GET", common, "", 200); !strings.Contains(body, "secret group") {
		t.Fatal("unlocked group missing from common groups")
	}
	// The refused delete and edit must not have changed the message.
	if body := call(open, "GET", room+"/messages", "", 200); !strings.Contains(body, "secret text") {
		t.Fatal("message changed by a locked session", body)
	}

	// Media links belong to the session that loaded the message.
	var pins []pinnedMessage
	if err := json.Unmarshal([]byte(call(open, "GET", room+"/pins", "", 200)), &pins); err != nil || len(pins) != 1 {
		t.Fatal(pins, err)
	}
	attachments := pins[0].Message.Attachments
	if len(attachments) != 1 || strings.Contains(attachments[0].URL, open.id) {
		t.Fatal("media link missing or reveals the session ID", attachments)
	}
	media := func(raw string, want int) {
		t.Helper()
		link, err := url.Parse(raw)
		if err != nil {
			t.Fatal(err)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, httptest.NewRequest("GET", link.RequestURI(), nil).WithContext(ctx))
		if w.Code != want {
			t.Fatalf("media status %d want %d: %s", w.Code, want, w.Body.String())
		}
	}
	link := attachments[0].URL
	media(link, 200)
	media(strings.Replace(link, "&session=", "&session=0", 1), 403)
	plain := s.mediaTicket(ctx, attachment, owner) // names no session
	media(plain, 423)
	unlocked := authx.ChatLockSession(open.id)
	media(plain+"&session="+unlocked, 403)
	media(plain+"&session="+unlocked+"&session=x", 403)
	media(s.mediaTicket(ctx, attachment, peer), 200) // the peer did not lock it
	if err := rdb.Del(ctx, key).Err(); err != nil {
		t.Fatal(err)
	}
	media(link, 423)
	unlock()

	// Events: the closed session learns only that the list changed.
	listen := func(as session) <-chan string {
		t.Helper()
		r, _ := http.NewRequestWithContext(ctx, "GET", web.URL+"/api/events", nil)
		r.Header.Set("Authorization", "Bearer "+as.token)
		resp, err := http.DefaultClient.Do(r)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { resp.Body.Close() })
		lines := make(chan string, 16)
		readers.Add(1)
		go func() {
			defer readers.Done()
			defer close(lines)
			scanner := bufio.NewScanner(resp.Body)
			for scanner.Scan() {
				if data, ok := strings.CutPrefix(scanner.Text(), "data: "); ok {
					select {
					case lines <- data:
					case <-ctx.Done():
						return
					}
				}
			}
		}()
		return lines
	}
	openEvents, closedEvents := listen(open), listen(closed)
	for deadline := time.Now().Add(5 * time.Second); ; time.Sleep(20 * time.Millisecond) {
		subs, err := rdb.PubSubNumSub(ctx, userChannel(owner)).Result()
		if err != nil || time.Now().After(deadline) {
			t.Fatal("streams did not subscribe", subs, err)
		}
		if subs[userChannel(owner)] == 2 {
			break
		}
	}
	// A durable message marker is the replay contract; its projection is
	// resolved by each session when the frame is rendered.
	marker, err := json.Marshal(realtimeEvent{Type: "message", ConversationID: group, MessageID: msg})
	if err != nil {
		t.Fatal(err)
	}
	if err = redisx.PublishRealtime(ctx, rdb, owner, marker); err != nil {
		t.Fatal(err)
	}
	s.publishConversationEvent(ctx, []int64{owner}, realtimeEvent{Type: "conversation.typing", ConversationID: group, SenderID: peer, DisplayName: "secret peer"})
	s.publishConversationEvent(ctx, []int64{owner}, realtimeEvent{Type: "conversation.updated", ConversationID: group, Conversation: &conversation{ID: group, Name: "secret group"}})
	if err := rdb.Publish(ctx, userChannel(owner), fmt.Sprintf(`{"type":"call.created","conversationId":%d,"callId":"c1"}`, group)).Err(); err != nil {
		t.Fatal(err)
	}
	next := func(events <-chan string) string {
		t.Helper()
		select {
		case data, ok := <-events:
			if !ok {
				t.Fatal("event stream closed")
			}
			return data
		case <-time.After(5 * time.Second):
			t.Fatal("no event")
			return ""
		}
	}
	// Durable replay and transient events are independent Redis lanes. The
	// two expected closed-session frames may therefore arrive in either order.
	closedExpected := map[string]bool{
		fmt.Sprintf(`{"type":"conversation.updated","conversationId":%d}`, group):       true,
		fmt.Sprintf(`{"type":"call.created","conversationId":%d,"callId":"c1"}`, group): true,
	}
	for range 2 {
		got := next(closedEvents)
		if !closedExpected[got] {
			t.Fatal("unexpected closed-session event")
		}
		delete(closedExpected, got)
	}
	openExpected := map[string]bool{"message": true, "conversation.typing": true, "conversation.updated": true, "call.created": true}
	for range 4 {
		var event realtimeEvent
		if err := json.Unmarshal([]byte(next(openEvents)), &event); err != nil || !openExpected[event.Type] {
			t.Fatal("unexpected open-session event", err)
		}
		delete(openExpected, event.Type)
		if event.Type == "message" {
			if event.Message == nil || event.Message.Text != "secret text" || len(event.Message.Attachments) != 1 {
				t.Fatal("open session missed the message")
			}
			media(event.Message.Attachments[0].URL, 200)
		}
	}

	// A failed lookup must not open the chat. Close a separate pool so
	// the original server and fixture cleanup still have a valid database.
	failedDB, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	failedDB.Close()
	failedServer := &server{db: failedDB, redis: rdb}
	r := httptest.NewRequest("GET", room, nil).WithContext(ctx)
	w := httptest.NewRecorder()
	if !failedServer.rejectIfConversationLocked(w, r, group, &authx.Claims{UserID: owner, SessionID: closed.id}) || w.Code != 503 {
		t.Fatal("database failure opened a locked chat", w.Code)
	}
}
