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
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSavedMessagesIntegration(t *testing.T) {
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
	var ids [2]int64
	var names [2]string
	var tokens [3]string
	for i := range ids {
		names[i] = fmt.Sprintf("sm_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("saved-test", ids[i], names[i], names[i], fmt.Sprintf("fixture-device-%d", i))
		if err != nil {
			t.Fatal(err)
		}
	}
	tokens[2], err = authx.Sign("saved-test", ids[0], names[0], names[0], "fixture-device-two")
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	const base = "/api/conversations/saved"
	for path, h := range map[string]http.HandlerFunc{
		"GET " + base: s.getSavedConversation, "POST " + base + "/import": s.importSavedMessages, "POST " + base + "/source/{sourceId}": s.saveSourceMessage, "GET " + base + "/messages/{id}/source": s.openSavedSource,
		"GET /api/conversations": s.listConversations, "GET /api/conversations/{id}/messages": s.listMessages, "POST /api/conversations/{id}/messages": s.createMessage,
		"PATCH /api/messages/{id}": s.editMessage, "DELETE /api/messages/{id}": s.deleteMessage, "PUT /api/conversations/{id}/read-state": s.setConversationReadState, "GET /api/conversations/unread": s.unreadSummary,
	} {
		mux.Handle(path, authx.Middleware("saved-test", h))
	}
	request := func(actor int, method, path, body string) *httptest.ResponseRecorder {
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		w := request(actor, method, path, body)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	start := make(chan struct{})
	results := make(chan *httptest.ResponseRecorder, 2)
	for _, actor := range []int{0, 2} {
		go func(actor int) { <-start; results <- request(actor, "GET", base, "") }(actor)
	}
	close(start)
	var room int64
	for range 2 {
		w := <-results
		var c conversation
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &c) != nil || c.Type != "saved" || c.MemberCount != 1 || c.ID == 0 || (room != 0 && room != c.ID) {
			t.Fatalf("saved room %d %s", w.Code, w.Body.String())
		}
		room = c.ID
	}
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM conversations WHERE saved_owner_id=$1", ids[0]).Scan(&count); err != nil || count != 1 {
		t.Fatalf("room count %d %v", count, err)
	}
	messages := fmt.Sprintf("/api/conversations/%d/messages", room)
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "1")
	t.Setenv("CHATNET_E2EE_AUTO_DEFAULT", "1")
	var note message
	if err = json.Unmarshal(call(0, "POST", messages, `{"text":"own note","clientId":"saved-own-note"}`, 201), &note); err != nil {
		t.Fatal(err)
	}
	call(1, "GET", messages, "", 403)
	call(1, "POST", messages, `{"text":"intrusion"}`, 403)
	call(2, "PATCH", fmt.Sprintf("/api/messages/%d", note.ID), `{"text":"edited note"}`, 200)
	var list []message
	read := func(actor int, filter string) []message {
		t.Helper()
		var items []message
		if err := json.Unmarshal(call(actor, "GET", messages+filter, "", 200), &items); err != nil {
			t.Fatal(err)
		}
		return items
	}
	list = read(2, "?kind=note")
	if len(list) != 1 || list[0].Text != "edited note" || list[0].SavedKind != "note" {
		t.Fatalf("synced note %+v", list)
	}
	call(0, "PUT", fmt.Sprintf("/api/conversations/%d/read-state", room), `{"unread":true}`, 400)
	var unread struct{ UnreadCount int }
	if err = json.Unmarshal(call(0, "GET", "/api/conversations/unread", "", 200), &unread); err != nil || unread.UnreadCount != 0 {
		t.Fatalf("unread %+v %v", unread, err)
	}
	var rooms []conversation
	if err = json.Unmarshal(call(0, "GET", "/api/conversations?type=saved", "", 200), &rooms); err != nil || len(rooms) != 1 || rooms[0].ID != room || rooms[0].UnreadCount != 0 || rooms[0].ManualUnread {
		t.Fatalf("room list %+v %v", rooms, err)
	}
	body := `{"items":[{"id":"legacy1","text":"old note"},{"id":"legacy2","text":"old location","kind":"location"},{"id":"legacy3","text":"old translation","kind":"translation"}]}`
	var imported struct{ Imported, Duplicates int }
	if err = json.Unmarshal(call(0, "POST", base+"/import", body, 200), &imported); err != nil || imported.Imported != 3 || imported.Duplicates != 0 {
		t.Fatalf("import %+v %v", imported, err)
	}
	if err = json.Unmarshal(call(2, "POST", base+"/import", body, 200), &imported); err != nil || imported.Imported != 0 || imported.Duplicates != 3 {
		t.Fatalf("repeat %+v %v", imported, err)
	}
	call(0, "POST", base+"/import", `{"items":[{"id":"legacy1","text":"changed"}]}`, 409)
	if list = read(2, "?kind=location"); len(list) != 1 || list[0].Text != "old location" {
		t.Fatalf("location %+v", list)
	}
	if list = read(2, "?kind=translation"); len(list) != 1 || list[0].Text != "old translation" {
		t.Fatalf("translation %+v", list)
	}
	var sourceRoom, source int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id", directKey(ids[0], ids[1]), ids[1]).Scan(&sourceRoom); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", sourceRoom)
	if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member'),($1,$3,'member')", sourceRoom, ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'source text') RETURNING id", sourceRoom, ids[1]).Scan(&source); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec(ctx, `INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position)
 VALUES($1,'chat/fixture.pdf','fixture.pdf','application/pdf',10,'file',0)`, source); err != nil {
		t.Fatal(err)
	}
	var saved message
	if err = json.Unmarshal(call(0, "POST", fmt.Sprintf("%s/source/%d", base, source), "", 201), &saved); err != nil || saved.SavedKind != "file" || saved.SavedSourceID == nil || *saved.SavedSourceID != source || len(saved.Attachments) != 1 {
		t.Fatalf("source copy %+v %v", saved, err)
	}
	if list = read(2, "?kind=file"); len(list) != 1 || list[0].ID != saved.ID {
		t.Fatalf("file %+v", list)
	}
	call(2, "POST", fmt.Sprintf("%s/source/%d", base, source), "", 200)
	link := fmt.Sprintf("%s/messages/%d/source", base, saved.ID)
	call(0, "GET", link, "", 200)
	call(1, "GET", link, "", 404)
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0]); err != nil {
		t.Fatal(err)
	}
	call(0, "GET", link, "", 404)
	call(0, "POST", fmt.Sprintf("%s/source/%d", base, source), "", 404)
	if _, err = db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0]); err != nil {
		t.Fatal(err)
	}
	call(0, "GET", link, "", 200)
	if _, err = db.Exec(ctx, "UPDATE messages SET deleted_at=NOW(),text='' WHERE id=$1", source); err != nil {
		t.Fatal(err)
	}
	call(2, "GET", link, "", 404)
	if list = read(2, "?kind=file"); len(list) != 1 || list[0].ID != saved.ID {
		t.Fatalf("snapshot %+v", list)
	}
	call(2, "DELETE", fmt.Sprintf("/api/messages/%d", note.ID), "", 200)
	if list = read(0, "?kind=note"); len(list) != 1 || list[0].Text != "old note" {
		t.Fatalf("delete sync %+v", list)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
}
