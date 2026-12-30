package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"slices"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestClearConversationHistoryIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("CHATNET_TEST_DATABASE_URL must point to a disposable test database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	userIDs := make([]int64, 3)
	tokens := make([]string, 3)
	prefix := fmt.Sprintf("clear_test_%d", time.Now().UnixNano())
	for i := range userIDs {
		username := fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!', $2) RETURNING id`, username+"@example.invalid", username).Scan(&userIDs[i]); err != nil {
			t.Fatal(err)
		}
		id := userIDs[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		tokens[i], err = authx.Sign("test", id, username, username)
		if err != nil {
			t.Fatal(err)
		}
	}
	var conversationID int64
	if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','History test',$1) RETURNING id", userIDs[0]).Scan(&conversationID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", conversationID)
	for _, id := range userIDs[:2] {
		if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", conversationID, id); err != nil {
			t.Fatal(err)
		}
	}
	for _, id := range userIDs[:2] {
		if _, err := db.Exec(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,$3)", conversationID, id, "Private old text https://example.invalid/"+prefix); err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/conversations", authx.Middleware("test", http.HandlerFunc(s.listConversations)))
	mux.Handle("DELETE /api/conversations/{id}/history", authx.Middleware("test", http.HandlerFunc(s.clearConversationHistory)))
	mux.Handle("GET /api/conversations/{id}/messages", authx.Middleware("test", http.HandlerFunc(s.listMessages)))
	mux.Handle("GET /api/conversations/{id}/shared", authx.Middleware("test", http.HandlerFunc(s.listSharedContent)))
	request := func(user int, method, suffix string, want int) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, fmt.Sprintf("/api/conversations/%d/%s", conversationID, suffix), nil).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != want {
			t.Fatalf("%s %s: got %d want %d: %s", method, suffix, w.Code, want, w.Body.String())
		}
		return w
	}
	readCount := func(user, want int) {
		t.Helper()
		var messages []message
		if err := json.Unmarshal(request(user, "GET", "messages", 200).Body.Bytes(), &messages); err != nil {
			t.Fatal(err)
		}
		if len(messages) != want {
			t.Fatalf("user %d saw %d messages, want %d", user, len(messages), want)
		}
	}
	listed := func(user int, want int) {
		t.Helper()
		req := httptest.NewRequest("GET", fmt.Sprintf("/api/conversations?id=%d", conversationID), nil)
		req.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		var items []conversation
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &items) != nil || len(items) != want {
			t.Fatalf("user %d list: got %d items, want %d: %s", user, len(items), want, w.Body.String())
		}
	}
	listed(0, 1)
	listed(1, 1)
	readCount(0, 2)
	readCount(1, 2)
	// Existing messages can have NULL channel_id; shared content still belongs
	// to the default channel and must be readable before history is cleared.
	var legacyShared sharedContentPage
	if err := json.Unmarshal(request(0, "GET", "shared?kind=links&channelId=0", 200).Body.Bytes(), &legacyShared); err != nil {
		t.Fatal(err)
	}
	if len(legacyShared.Items) != 2 {
		t.Fatalf("shared links from legacy messages: got %d want 2", len(legacyShared.Items))
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'members',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY user_id),'[]') FROM conversation_members m WHERE conversation_id=$1),
 'messages',(SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY id),'[]') FROM messages m WHERE conversation_id=$1))::text`, conversationID).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	messageRows := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(m) ORDER BY id),'[]')::text FROM messages m WHERE conversation_id=$1", conversationID).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	failClear := func(messageCount int) {
		t.Helper()
		before := snapshot()
		own := request(0, "GET", "messages", 200).Body.String()
		peer := request(1, "GET", "messages", 200).Body.String()
		shared := request(0, "GET", "shared?kind=links", 200).Body.String()
		name := fmt.Sprintf("fixture_history_commit_%d", conversationID)
		exec := func(q string) {
			t.Helper()
			if _, err := db.Exec(ctx, q); err != nil {
				t.Fatal(err)
			}
		}
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture history commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON conversation_members DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d AND NEW.history_hidden) EXECUTE FUNCTION %s()", name, conversationID, userIDs[0], name))
		defer exec("DROP TRIGGER " + name + " ON conversation_members")
		request(0, "DELETE", "history", 503)
		if snapshot() != before || request(0, "GET", "messages", 200).Body.String() != own || request(1, "GET", "messages", 200).Body.String() != peer || request(0, "GET", "shared?kind=links", 200).Body.String() != shared {
			t.Fatal("failed clear changed durable rows or history projections")
		}
		readCount(0, messageCount)
		listed(0, 1)
	}
	clear := func(want int64) {
		t.Helper()
		before := messageRows()
		var peerBefore, peerAfter []message
		if err := json.Unmarshal(request(1, "GET", "messages", 200).Body.Bytes(), &peerBefore); err != nil {
			t.Fatal(err)
		}
		w := request(0, "DELETE", "history", 200)
		var result struct {
			ClearedThroughMessageID int64
			HistoryHidden           bool
		}
		if w.Header().Get("Cache-Control") != "no-store" || json.Unmarshal(w.Body.Bytes(), &result) != nil || result.ClearedThroughMessageID != want || !result.HistoryHidden {
			t.Fatal("history cutoff incorrect", result)
		}
		// Clearing advances the caller's read cursor, which legitimately
		// updates the peer's read receipts but must never change their data.
		for i := range peerBefore {
			m := &peerBefore[i]
			if m.ID <= want && m.SenderID != userIDs[0] && !slices.Contains(m.ReadByUserIDs, userIDs[0]) {
				m.ReadByUserIDs = append(m.ReadByUserIDs, userIDs[0])
				slices.Sort(m.ReadByUserIDs)
			}
		}
		if err := json.Unmarshal(request(1, "GET", "messages", 200).Body.Bytes(), &peerAfter); err != nil || messageRows() != before || !reflect.DeepEqual(peerAfter, peerBefore) {
			t.Fatal("private clear changed peer data beyond expected read receipts", err)
		}
	}
	var oldMax int64
	if err := db.QueryRow(ctx, "SELECT max(id) FROM messages WHERE conversation_id=$1", conversationID).Scan(&oldMax); err != nil {
		t.Fatal(err)
	}
	request(2, "DELETE", "history", 403)
	failClear(2)
	clear(oldMax)
	readCount(0, 0)
	readCount(1, 2)
	listed(0, 0)
	listed(1, 1)
	var shared sharedContentPage
	if err := json.Unmarshal(request(0, "GET", "shared?kind=links", 200).Body.Bytes(), &shared); err != nil {
		t.Fatal(err)
	}
	if len(shared.Items) != 0 {
		t.Fatal("cleared shared content still visible")
	}
	var newID int64
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'new text') RETURNING id", conversationID, userIDs[1]).Scan(&newID); err != nil {
		t.Fatal(err)
	}
	readCount(0, 1)
	readCount(1, 3)
	listed(0, 1)
	listed(1, 1)
	failClear(1)
	clear(newID)
	clear(newID)
	readCount(0, 0)
	readCount(1, 3)
	listed(0, 0)
	beforeReplay := snapshot()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != beforeReplay {
		t.Fatal("migration replay changed clear-history checkpoint or messages")
	}

	// A private channel's newer message must not advance a non-member's
	// clear checkpoint. Granting access later must reveal that message.
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	var channelID, visibleID, hiddenID int64
	exec("UPDATE conversation_members SET role='owner' WHERE conversation_id=$1 AND user_id=$2", conversationID, userIDs[1])
	if err := db.QueryRow(ctx, "INSERT INTO group_channels(conversation_id,name,created_by,private) VALUES($1,'Private history fixture',$2,true) RETURNING id", conversationID, userIDs[1]).Scan(&channelID); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'Visible before private') RETURNING id", conversationID, userIDs[1]).Scan(&visibleID); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,channel_id,text) VALUES($1,$2,$3,'Hidden private https://example.invalid/private-history') RETURNING id", conversationID, userIDs[1], channelID).Scan(&hiddenID); err != nil || hiddenID <= visibleID {
		t.Fatal("private fixture order", hiddenID, visibleID, err)
	}
	privateHistory := fmt.Sprintf("messages?channelId=%d", channelID)
	privateLinks := fmt.Sprintf("shared?kind=links&channelId=%d", channelID)
	readPrivate := func(actor, count int) {
		t.Helper()
		var history []message
		if err := json.Unmarshal(request(actor, "GET", privateHistory, 200).Body.Bytes(), &history); err != nil || len(history) != count {
			t.Fatal("private history count", actor, count, err)
		}
		if count == 1 && (history[0].ID != hiddenID || history[0].ChannelID != channelID || history[0].Text != "Hidden private https://example.invalid/private-history") {
			t.Fatal("private message data mismatch")
		}
		var links sharedContentPage
		if err := json.Unmarshal(request(actor, "GET", privateLinks, 200).Body.Bytes(), &links); err != nil || len(links.Items) != count {
			t.Fatal("private links count", actor, count, err)
		}
	}
	request(0, "GET", privateHistory, 404)
	request(0, "GET", privateLinks, 404)
	readPrivate(1, 1)
	privateBefore := messageRows()
	clear(visibleID)
	readCount(0, 0)
	readPrivate(1, 1)
	request(0, "GET", privateHistory, 404)
	request(0, "GET", privateLinks, 404)
	grant := func() {
		exec("INSERT INTO group_channel_members(channel_id,conversation_id,user_id) VALUES($1,$2,$3)", channelID, conversationID, userIDs[0])
	}
	revoke := func() {
		exec("DELETE FROM group_channel_members WHERE channel_id=$1 AND user_id=$2", channelID, userIDs[0])
	}
	grant()
	readPrivate(0, 1)
	revoke()
	request(0, "GET", privateHistory, 404)
	request(0, "GET", privateLinks, 404)
	grant()
	readPrivate(0, 1)
	clear(hiddenID)
	readPrivate(0, 0)
	readPrivate(1, 1)
	if messageRows() != privateBefore {
		t.Fatal("private clear or membership changes lost messages")
	}
	revoke()
	request(0, "GET", privateHistory, 404)
	grant()
	readPrivate(0, 0)
	readPrivate(1, 1)
}
