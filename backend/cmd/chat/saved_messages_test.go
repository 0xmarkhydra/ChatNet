package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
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
	"github.com/jackc/pgx/v5"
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
	cfg, err := disposableChatDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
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
	if len(list) != 1 || list[0].Text != "edited note" || list[0].SavedKind != "note" ||
		list[0].ID != note.ID || list[0].ClientID != "saved-own-note" || list[0].ConversationID != room ||
		list[0].SenderID != ids[0] || !list[0].CreatedAt.Equal(note.CreatedAt) || list[0].EditedAt == nil {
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
	if saved.Text != "source text" || saved.ConversationID != room || saved.SenderID != ids[0] ||
		saved.Attachments[0].Name != "fixture.pdf" || saved.Attachments[0].ContentType != "application/pdf" ||
		saved.Attachments[0].SizeBytes != 10 || saved.Attachments[0].Kind != "file" {
		t.Fatal("saved copy did not preserve fixture content")
	}
	checkSavedFile := func(got message) {
		t.Helper()
		if got.ID != saved.ID || got.ConversationID != room || got.SenderID != saved.SenderID ||
			got.Text != saved.Text || got.SavedKind != saved.SavedKind || got.Deleted ||
			got.SavedSourceID == nil || *got.SavedSourceID != source || !got.CreatedAt.Equal(saved.CreatedAt) ||
			len(got.Attachments) != len(saved.Attachments) {
			t.Fatalf("saved file snapshot changed: message %d", got.ID)
		}
		// Download URLs are signed per session; only the durable attachment
		// identity and metadata must remain the same across devices.
		for i, attachment := range got.Attachments {
			expected := saved.Attachments[i]
			attachment.URL, expected.URL = "", ""
			if attachment != expected {
				t.Fatalf("saved attachment %d metadata changed", i)
			}
		}
	}
	if list = read(2, "?kind=file"); len(list) != 1 || list[0].ID != saved.ID {
		t.Fatalf("file %+v", list)
	}
	checkSavedFile(list[0])
	var retry message
	if err = json.Unmarshal(call(2, "POST", fmt.Sprintf("%s/source/%d", base, source), "", 200), &retry); err != nil {
		t.Fatal(err)
	}
	checkSavedFile(retry)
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
	checkSavedFile(list[0])
	call(2, "DELETE", fmt.Sprintf("/api/messages/%d", note.ID), "", 200)
	if list = read(0, "?kind=note"); len(list) != 1 || list[0].Text != "old note" {
		t.Fatalf("delete sync %+v", list)
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	// Test private imports independently of the message-list pagination limit.
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	rowCount := func() int {
		t.Helper()
		var n int
		if e := db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=$1", room).Scan(&n); e != nil {
			t.Fatal(e)
		}
		return n
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(ids[0]), authx.UserChannel(ids[1]))
	defer sub.Close()
	for range 2 {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	events := sub.Channel()
	event := func() {
		t.Helper()
		select {
		case m := <-events:
			var e realtimeEvent
			if m.Channel != authx.UserChannel(ids[0]) || json.Unmarshal([]byte(m.Payload), &e) != nil || e.Type != "conversation.updated" || e.ConversationID != room || e.Message != nil {
				t.Fatalf("unexpected import event %s: %s", m.Channel, m.Payload)
			}
		case <-time.After(2 * time.Second):
			t.Fatal("missing import event")
		}
	}
	var markerSeq int
	noEvent := func() {
		t.Helper()
		// Import publishes synchronously before returning. Mark both channels
		// to check for duplicate or misdirected events without fixed sleeps.
		for _, id := range ids {
			markerSeq++
			channel := authx.UserChannel(id)
			marker := fmt.Sprintf("saved-fixture-marker-%d-%d", id, markerSeq)
			if n, e := rdb.Publish(ctx, channel, marker).Result(); e != nil || n != 1 {
				t.Fatalf("marker subscriber count %d: %v", n, e)
			}
			select {
			case m := <-events:
				if m == nil || m.Channel != channel || m.Payload != marker {
					t.Fatalf("unexpected import event before marker: %v", m)
				}
			case <-ctx.Done():
				t.Fatal(ctx.Err())
			case <-time.After(2 * time.Second):
				t.Fatal("missing import marker")
			}
		}
	}
	type item struct {
		ID   string `json:"id"`
		Text string `json:"text"`
		Kind string `json:"kind"`
	}
	encode := func(items []item) string {
		t.Helper()
		b, e := json.Marshal(map[string]any{"items": items})
		if e != nil {
			t.Fatal(e)
		}
		return string(b)
	}
	checkImport := func(actor int, items []item, added, duplicates int) {
		t.Helper()
		var result struct {
			ConversationID       int64
			Imported, Duplicates int
		}
		if e := json.Unmarshal(call(actor, "POST", base+"/import", encode(items), 200), &result); e != nil || result.ConversationID != room || result.Imported != added || result.Duplicates != duplicates {
			t.Fatalf("result %+v err=%v", result, e)
		}
	}
	items := make([]item, 100)
	kinds := []string{"", "location", "translation"}
	for i := range items {
		items[i] = item{fmt.Sprintf(" batch-%03d ", i), fmt.Sprintf(" ghi chú %03d ", i), kinds[i%3]}
	}
	before := rowCount()
	checkImport(0, items, 100, 0)
	event()
	if rowCount() != before+100 {
		t.Fatal("not all rows inserted")
	}
	rows, e := db.Query(ctx, "SELECT client_id,text,request_fingerprint,saved_kind FROM messages WHERE conversation_id=$1 AND text LIKE 'ghi chú %' ORDER BY id", room)
	if e != nil {
		t.Fatal(e)
	}
	i := 0
	for rows.Next() {
		var id, text, fp, kind string
		if e = rows.Scan(&id, &text, &fp, &kind); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		if i >= len(items) {
			rows.Close()
			t.Fatal("too many rows")
		}
		x := items[i]
		wantKind := x.Kind
		if wantKind == "" {
			wantKind = "note"
		}
		key := sha256.Sum256([]byte(strings.TrimSpace(x.ID)))
		hash := sha256.Sum256([]byte(wantKind + "\x00" + strings.TrimSpace(x.Text)))
		if id != "si-"+hex.EncodeToString(key[:])[:60] || text != strings.TrimSpace(x.Text) || fp != hex.EncodeToString(hash[:]) || kind != wantKind {
			rows.Close()
			t.Fatalf("row %d mismatch", i)
		}
		i++
	}
	if e = rows.Err(); e != nil || i != 100 {
		rows.Close()
		t.Fatalf("rows %d, %v", i, e)
	}
	rows.Close()
	checkImport(2, items, 0, 100)
	noEvent()
	duplicate := append([]item(nil), items[:20]...)
	duplicate = append(duplicate, item{"new-duplicate", "same", ""}, item{" new-duplicate ", " same ", "note"})
	checkImport(0, duplicate, 1, 21)
	event()

	// A valid prefix followed by a conflict must leave no rows or event, even
	// for a conflict within the same incoming request.
	bad := append([]item(nil), items[:20]...)
	bad = append(bad, item{"rollback-prefix", "prefix", "note"}, item{"rollback-prefix", "different", "note"})
	before = rowCount()
	call(0, "POST", base+"/import", encode(bad), 409)
	if rowCount() != before {
		t.Fatal("partial import after internal conflict")
	}
	noEvent()
	bad[len(bad)-1] = item{items[0].ID, "different", "note"}
	call(0, "POST", base+"/import", encode(bad), 409)
	if rowCount() != before {
		t.Fatal("partial import after existing conflict")
	}
	noEvent()

	// Client ID uniqueness is account-wide, including other conversations.
	key := sha256.Sum256([]byte("cross-room"))
	hash := sha256.Sum256([]byte("note\x00foreign"))
	exec("INSERT INTO messages(conversation_id,user_id,text,client_id,request_fingerprint) VALUES($1,$2,'foreign',$3,$4)", sourceRoom, ids[0], "si-"+hex.EncodeToString(key[:])[:60], hex.EncodeToString(hash[:]))
	bad[len(bad)-1] = item{"cross-room", "foreign", "note"}
	call(0, "POST", base+"/import", encode(bad), 409)
	if rowCount() != before {
		t.Fatal("cross-room conflict copied data")
	}
	noEvent()
	// Preserve earlier conflict priority even if a later valid-JSON text
	// is rejected by PostgreSQL (NUL cannot be stored in text).
	bad = append(bad, item{"nul-input", "not\x00storable", "note"})
	call(0, "POST", base+"/import", encode(bad), 409)
	bad[len(bad)-2], bad[len(bad)-1] = bad[len(bad)-1], bad[len(bad)-2]
	call(0, "POST", base+"/import", encode(bad), 503)
	if rowCount() != before {
		t.Fatal("partial rows after SQL failure")
	}
	noEvent()

	// A legacy row lacking a fingerprint must never be accepted as a replay.
	key = sha256.Sum256([]byte("null-fingerprint"))
	exec("INSERT INTO messages(conversation_id,user_id,text,client_id) VALUES($1,$2,'legacy',$3)", room, ids[0], "si-"+hex.EncodeToString(key[:])[:60])
	bad = append(append([]item(nil), items[:20]...), item{"null-fingerprint", "legacy", "note"})
	before = rowCount()
	call(0, "POST", base+"/import", encode(bad), 409)
	if rowCount() != before {
		t.Fatal("legacy conflict wrote rows")
	}
	noEvent()

	// ID is hashed, not stored as PostgreSQL text, so NUL in the ID remains legal.
	nulID := append(append([]item(nil), items[:20]...), item{"legacy\x00id", "legacy ID", ""})
	checkImport(0, nulID, 1, 20)
	event()
	checkImport(2, nulID, 0, 21)
	noEvent()
	before = rowCount()

	key = sha256.Sum256([]byte(strings.TrimSpace(items[0].ID)))
	exec("UPDATE messages SET deleted_at=NOW(),text='' WHERE conversation_id=$1 AND client_id=$2", room, "si-"+hex.EncodeToString(key[:])[:60])
	checkImport(0, items, 0, 100)
	noEvent()
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", room, ids[0])
	call(0, "POST", base+"/import", encode(items), 423)
	noEvent()
	exec("UPDATE conversation_members SET locked_at=NULL WHERE conversation_id=$1 AND user_id=$2", room, ids[0])

	for i := range items {
		items[i].ID = fmt.Sprintf("parallel-%d", i)
	}
	parallelBody := encode(items)
	start = make(chan struct{})
	for _, actor := range []int{0, 2} {
		go func(actor int) { <-start; results <- request(actor, "POST", base+"/import", parallelBody) }(actor)
	}
	close(start)
	totalAdded, totalDuplicates := 0, 0
	for range 2 {
		w := <-results
		var result struct{ Imported, Duplicates int }
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil {
			t.Fatalf("parallel response %d %s", w.Code, w.Body.String())
		}
		totalAdded += result.Imported
		totalDuplicates += result.Duplicates
	}
	if totalAdded != 100 || totalDuplicates != 100 || rowCount() != before+100 {
		t.Fatalf("parallel import %+v/%+v", totalAdded, totalDuplicates)
	}
	event()
	noEvent()

	// The outer transaction must also roll back after a successful statement
	// (including a released bulk savepoint) if its deferred constraint fails.
	snapshot := func() string {
		t.Helper()
		var value string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'rooms',(SELECT jsonb_agg(to_jsonb(c) ORDER BY c.id) FROM conversations c WHERE c.id IN ($1,$2)),
 'members',(SELECT jsonb_agg(to_jsonb(cm) ORDER BY cm.conversation_id,cm.user_id) FROM conversation_members cm WHERE cm.conversation_id IN ($1,$2)),
 'messages',(SELECT jsonb_agg(to_jsonb(m) ORDER BY m.id) FROM messages m WHERE m.conversation_id IN ($1,$2)),
 'attachments',(SELECT jsonb_agg(to_jsonb(a) ORDER BY a.id) FROM message_attachments a JOIN messages m ON m.id=a.message_id WHERE m.conversation_id IN ($1,$2)))::text`, room, sourceRoom).Scan(&value); e != nil {
			t.Fatal(e)
		}
		return value
	}
	filters := []string{"?kind=note", "?kind=location", "?kind=translation"}
	projection := func() [2][3]string {
		t.Helper()
		var lists [2][3]string
		for i, actor := range []int{0, 2} {
			for j, filter := range filters {
				lists[i][j] = string(call(actor, "GET", messages+filter, "", 200))
			}
		}
		return lists
	}
	for _, size := range []int{3, 100} {
		t.Logf("deferred outer commit failure, %d input items", size)
		batch := []item{items[0]} // Already committed by the parallel import.
		for i := 1; i < size; i++ {
			batch = append(batch, item{fmt.Sprintf("recovery-%d-%d", size, i), fmt.Sprintf("Khôi phục %d 東京 %d", size, i), []string{"note", "location", "translation"}[i%3]})
		}
		hash := sha256.Sum256([]byte(batch[len(batch)-1].ID))
		faultID := "si-" + hex.EncodeToString(hash[:])[:60]
		ident := pgx.Identifier{fmt.Sprintf("saved_fixture_%d_%d", room, size)}.Sanitize()
		beforeRows, beforeAPI, beforeCount := snapshot(), projection(), rowCount()
		func() {
			exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture saved import commit fault'; END $$")
			defer func() {
				if _, e := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); e != nil {
					t.Error(e)
				}
			}()
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON messages DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d AND NEW.client_id='%s') EXECUTE FUNCTION %s()", ident, room, ids[0], faultID, ident))
			defer func() {
				if _, e := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON messages"); e != nil {
					t.Error(e)
				}
			}()
			call(0, "POST", base+"/import", encode(batch), 503)
			if got := snapshot(); got != beforeRows || rowCount() != beforeCount || projection() != beforeAPI {
				t.Fatal("deferred import failure changed durable state or device view")
			}
			call(1, "GET", messages, "", 403)
			noEvent()
		}()
		if t.Failed() {
			return
		}
		checkImport(2, batch, size-1, 1)
		event()
		noEvent()
		if rowCount() != beforeCount+size-1 {
			t.Fatal("retry did not insert exactly the missing items")
		}
		wantIDs := make(map[int64]item, size-1)
		for _, v := range batch[1:] {
			key := sha256.Sum256([]byte(v.ID))
			fp := sha256.Sum256([]byte(v.Kind + "\x00" + v.Text))
			var id int64
			var text, kind, fingerprint string
			if e := db.QueryRow(ctx, "SELECT id,text,saved_kind,request_fingerprint FROM messages WHERE conversation_id=$1 AND user_id=$2 AND client_id=$3", room, ids[0], "si-"+hex.EncodeToString(key[:])[:60]).Scan(&id, &text, &kind, &fingerprint); e != nil || text != v.Text || kind != v.Kind || fingerprint != hex.EncodeToString(fp[:]) {
				t.Fatalf("recovered item mismatch: %v", e)
			}
			wantIDs[id] = v
		}
		for _, actor := range []int{0, 2} {
			seen := make(map[int64]bool, len(wantIDs))
			for _, filter := range filters {
				for _, m := range read(actor, filter) {
					if v, ok := wantIDs[m.ID]; ok {
						if seen[m.ID] || m.Text != v.Text || m.SavedKind != v.Kind {
							t.Fatal("duplicate or changed item in device view")
						}
						seen[m.ID] = true
					}
				}
			}
			if len(seen) != len(wantIDs) {
				t.Fatalf("device %d sees %d/%d recovered items", actor, len(seen), len(wantIDs))
			}
		}
		call(1, "GET", messages, "", 403)
		committedRows, committedAPI := snapshot(), projection()
		checkImport(0, batch, 0, size)
		noEvent()
		if snapshot() != committedRows || projection() != committedAPI {
			t.Fatal("replay changed committed state or device view")
		}
	}

	t.Run("saved_kind_pagination_across_devices", func(t *testing.T) {
		type record struct {
			id                 int64
			text, kind, client string
		}
		expected := map[string][]record{}
		rows, err := db.Query(ctx, `SELECT id,text,COALESCE(saved_kind,''),COALESCE(client_id,''),kind,deleted_at IS NOT NULL,
			EXISTS(SELECT 1 FROM message_attachments a WHERE a.message_id=m.id)
			FROM messages m WHERE conversation_id=$1 ORDER BY id`, room)
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		for rows.Next() {
			var r record
			var kind string
			var deleted, attachment bool
			if err := rows.Scan(&r.id, &r.text, &r.kind, &r.client, &kind, &deleted, &attachment); err != nil {
				t.Fatal(err)
			}
			if deleted {
				continue
			}
			if r.kind == "" {
				switch {
				case kind == "location" || kind == "live_location":
					r.kind = "location"
				case attachment:
					r.kind = "file"
				default:
					r.kind = "note"
				}
			}
			expected[r.kind] = append(expected[r.kind], r)
		}
		if err := rows.Err(); err != nil {
			t.Fatal(err)
		}
		rows.Close()
		before := snapshot()
		check := func(got []message, want []record) {
			t.Helper()
			if len(got) != len(want) {
				t.Fatalf("page size %d want %d", len(got), len(want))
			}
			for i, m := range got {
				r := want[i]
				if m.ID != r.id || m.Text != r.text || m.SavedKind != r.kind || m.ClientID != r.client || m.Deleted || m.ConversationID != room {
					t.Fatalf("saved page row %d did not match ID/content/kind", i)
				}
				if r.kind == "file" {
					checkSavedFile(m)
				}
			}
		}
		const pageSize = 17
		for _, kind := range []string{"note", "location", "translation", "file"} {
			want := expected[kind]
			if (kind == "file" && len(want) != 1) || (kind != "file" && len(want) < 90) {
				t.Fatal("insufficient saved-kind fixture", kind, len(want))
			}
			prefix := fmt.Sprintf("?kind=%s&limit=%d", kind, pageSize)
			var cursor int64
			n := 0
			for offset := 0; offset < len(want); offset += pageSize {
				end := min(offset+pageSize, len(want))
				actor := []int{0, 2}[n%2]
				check(read(actor, prefix+fmt.Sprintf("&after=%d", cursor)), want[offset:end])
				cursor = want[end-1].id
				n++
			}
			check(read(2, prefix+fmt.Sprintf("&after=%d", cursor)), nil)
			cursor = 0
			for end := len(want); end > 0; {
				start := max(0, end-pageSize)
				filter := prefix
				if cursor > 0 {
					filter += fmt.Sprintf("&before=%d", cursor)
				}
				check(read([]int{2, 0}[n%2], filter), want[start:end])
				cursor = want[start].id
				end = start
				n++
			}
			check(read(0, prefix+fmt.Sprintf("&before=%d", cursor)), nil)
		}
		if snapshot() != before {
			t.Fatal("saved history pagination changed stored data")
		}
		noEvent()
	})
}
