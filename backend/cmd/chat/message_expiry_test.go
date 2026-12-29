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
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMessageExpiryIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if err = database.MigrateScheduledMessages(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	var tokens [2]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("ttl_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("ttl-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','expiry fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, ids[0], ids[1])
	var gets, deletes atomic.Int32
	var fail atomic.Bool
	fail.Store(true)
	storageMock := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "GET" {
			gets.Add(1)
			w.Header().Set("Content-Type", "application/pdf")
			w.Write([]byte("fixture"))
			return
		}
		if r.Method == "DELETE" && strings.HasSuffix(r.URL.Path, "/expired.pdf") {
			deletes.Add(1)
			if fail.Load() {
				w.WriteHeader(500)
				return
			}
			w.WriteHeader(204)
			return
		}
		t.Errorf("unexpected storage operation %s", r.Method)
		w.WriteHeader(404)
	}))
	defer storageMock.Close()
	t.Setenv("S3_ENDPOINT", storageMock.URL)
	t.Setenv("S3_BUCKET", "fixture")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	s := &server{db: db, redis: rdb, jwtSecret: "ttl-test", storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	mount := func(path string, h http.HandlerFunc) { mux.Handle(path, authx.Middleware("ttl-test", h)) }
	mount("POST /api/conversations/{id}/messages", s.createMessage)
	mount("GET /api/conversations/{id}/messages", s.listMessages)
	mount("GET /api/conversations", s.listConversations)
	mount("GET /api/chat/search", s.quickChatSearch)
	mount("GET /api/conversations/{id}/shared", s.listSharedContent)
	mount("GET /api/conversations/{id}/pins", s.listPinnedMessages)
	mount("GET /api/conversations/unread", s.unreadSummary)
	mount("POST /api/conversations/saved/source/{sourceId}", s.saveSourceMessage)
	mount("POST /api/messages/{id}/report", s.reportMessage)
	mount("PUT /api/messages/{id}", s.editMessage)
	mount("POST /api/conversations/{id}/scheduled-messages", s.scheduleMessage)
	mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	base := fmt.Sprintf("/api/conversations/%d", room)
	call(0, "POST", base+"/messages", `{"text":"not enabled","expiresInSeconds":3600}`, 503)
	call(0, "POST", base+"/scheduled-messages", fmt.Sprintf(`{"text":"not enabled","clientId":"disabled-ttl","sendAt":%q,"expiresInSeconds":3600}`, time.Now().Add(time.Hour).UTC().Format(time.RFC3339Nano)), 503)
	s.messageExpiryEnabled = true
	post := func(body string, status int) message {
		t.Helper()
		var x message
		if err := json.Unmarshal(call(0, "POST", base+"/messages", body, status), &x); err != nil {
			t.Fatal(err)
		}
		return x
	}
	secret := fmt.Sprintf("expirysecret%d", room)
	ttlBody := fmt.Sprintf(`{"text":%q,"clientId":"ttl","expiresInSeconds":3600}`, secret)
	call(0, "POST", base+"/messages", `{"text":"invalid","expiresInSeconds":1}`, 400)
	call(0, "POST", base+"/messages", `{"text":"invalid","forwarded":true,"expiresInSeconds":3600}`, 400)
	normal := post(`{"text":"ordinary","clientId":"normal"}`, 201)
	expiry := post(ttlBody, 201)
	call(0, "POST", base+"/messages", `{"forwarded":true,"forwardSourceMessageId":0,"text":"bad source"}`, 400)
	call(0, "POST", base+"/messages", fmt.Sprintf(`{"forwardSourceMessageId":%d,"text":"not a forward"}`, normal.ID), 400)
	call(0, "POST", base+"/messages", `{"forwarded":true}`, 400)
	// Older clients name no source, and retry with the fingerprint stored then.
	oldForward := `{"forwarded":true,"text":"old client","clientId":"old-forward","attachments":[]}`
	oldSent := post(oldForward, 201)
	if !oldSent.Forwarded || oldSent.Text != "old client" {
		t.Fatal("bad old-client forward", oldSent)
	}
	var stored string
	if err = db.QueryRow(ctx, "SELECT request_fingerprint FROM messages WHERE id=$1", oldSent.ID).Scan(&stored); err != nil || stored != messageRequestFingerprintForwarded(room, "old client", nil, nil, true, 0) {
		t.Fatal("old-client fingerprint changed", stored, err)
	}
	if retry := post(oldForward, 200); retry.ID != oldSent.ID {
		t.Fatal("old-client forward duplicated")
	}
	call(0, "POST", base+"/messages", strings.Replace(oldForward, "old client", "other", 1), 409)
	call(0, "POST", base+"/messages", `{"forwarded":true,"text":"x","attachments":[{"storageRef":"s3://fixture/chatnet/chat/999999999/other.pdf","name":"other.pdf"}]}`, 400)
	call(0, "POST", base+"/messages", fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, expiry.ID), 404)
	call(0, "POST", base+"/messages", fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d,"text":"forged"}`, normal.ID), 409)
	forwardBody := fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d,"clientId":"forward"}`, normal.ID)
	forward := post(forwardBody, 201)
	if !forward.Forwarded || forward.Text != normal.Text || forward.ExpiresAt != nil {
		t.Fatal("bad forward", forward)
	}
	if retry := post(forwardBody, 200); retry.ID != forward.ID {
		t.Fatal("forward retry duplicated")
	}
	call(0, "POST", base+"/messages", fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d,"clientId":"forward"}`, expiry.ID), 409)
	var privateRoom, privateMsg int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','source fixture',$1) RETURNING id", ids[1]).Scan(&privateRoom); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", privateRoom)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", privateRoom, ids[1])
	if err = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'private source') RETURNING id", privateRoom, ids[1]).Scan(&privateMsg); err != nil {
		t.Fatal(err)
	}
	privateForward := fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, privateMsg)
	call(0, "POST", base+"/messages", privateForward, 404)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role,locked_at) VALUES($1,$2,'member',NOW())", privateRoom, ids[0])
	call(0, "POST", base+"/messages", privateForward, 404)
	exec("UPDATE conversation_members SET locked_at=NULL WHERE conversation_id=$1 AND user_id=$2", privateRoom, ids[0])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	call(0, "POST", base+"/messages", privateForward, 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	if normal.ExpiresAt != nil || expiry.ExpiresAt == nil || time.Until(*expiry.ExpiresAt) < 59*time.Minute {
		t.Fatal(normal, expiry)
	}
	if retry := post(ttlBody, 200); retry.ID != expiry.ID {
		t.Fatal("retry duplicated")
	}
	call(0, "POST", base+"/messages", strings.Replace(ttlBody, "3600", "86400", 1), 409)
	call(1, "POST", fmt.Sprintf("/api/conversations/saved/source/%d", expiry.ID), "{}", 404)
	reply := post(fmt.Sprintf(`{"text":"reply","replyToMessageId":%d,"clientId":"reply"}`, expiry.ID), 201)
	if reply.ReplyToText != secret {
		t.Fatal("reply preview missing")
	}
	ref := fmt.Sprintf("s3://fixture/chatnet/chat/%d/expired.pdf", ids[0])
	sharedRef := fmt.Sprintf("s3://fixture/chatnet/chat/%d/shared.pdf", ids[0])
	// Production keeps these durable markers to prevent reuse. Remove only
	// this fixture's two synthetic references after the assertions.
	defer func() {
		cleanup, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		if _, err := db.Exec(cleanup, "DELETE FROM expired_message_media WHERE owner_id=$1 AND storage_ref=ANY($2::text[])", ids[0], []string{ref, sharedRef}); err != nil {
			t.Error("fixture expiry marker cleanup", err)
		}
	}()
	var attachment int64
	if err = db.QueryRow(ctx, "INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'expired.pdf','application/pdf',7,'file') RETURNING id", expiry.ID, ref).Scan(&attachment); err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'shared.pdf','application/pdf',7,'file'),($3,$2,'shared.pdf','application/pdf',7,'file')", expiry.ID, sharedRef, normal.ID)
	var forwardedFile message
	if err = json.Unmarshal(call(1, "POST", base+"/messages", fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, normal.ID), 201), &forwardedFile); err != nil || len(forwardedFile.Attachments) != 1 || forwardedFile.Attachments[0].StorageRef != sharedRef || !forwardedFile.Forwarded {
		t.Fatal("canonical file not copied", forwardedFile, err)
	}
	exec("INSERT INTO message_pins(message_id,pinned_by) VALUES($1,$2)", expiry.ID, ids[0])
	exec("INSERT INTO message_translations(message_id,target_language,translated_text,provider,model) VALUES($1,'en','expiry translation','fixture','fixture')", expiry.ID)
	exec("INSERT INTO message_reactions(message_id,user_id,emoji) VALUES($1,$2,'👍')", expiry.ID, ids[1])
	call(1, "POST", fmt.Sprintf("/api/messages/%d/report", expiry.ID), `{"reason":"fixture report"}`, 201)
	ticket := s.mediaTicket(ctx, attachment, ids[1])
	if string(call(-1, "GET", ticket, "", 200)) != "fixture" {
		t.Fatal("active media missing")
	}
	unread := func() int64 {
		t.Helper()
		var x map[string]int64
		if err = json.Unmarshal(call(1, "GET", "/api/conversations/unread", "", 200), &x); err != nil {
			t.Fatal(err)
		}
		return x["unreadCount"]
	}
	before := unread()
	// Logical expiry must take effect while worker is stopped.
	exec("UPDATE messages SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1", expiry.ID)
	for _, path := range []string{base + "/messages", base + "/pins", "/api/chat/search?q=" + secret, base + "/shared?kind=files", fmt.Sprintf("/api/conversations?id=%d", room)} {
		result := string(call(1, "GET", path, "", 200))
		if strings.Contains(result, secret) || strings.Contains(result, "expired.pdf") || strings.Contains(result, "expiry translation") {
			t.Fatal("expired content leaked", path, result)
		}
	}
	if unread() != before-1 {
		t.Fatal("expired unread not removed", before, unread())
	}
	if _, err = s.loadMessage(ctx, expiry.ID, ids[1]); !errors.Is(err, pgx.ErrNoRows) {
		t.Fatal("load expired", err)
	}
	loaded, err := s.loadMessage(ctx, reply.ID, ids[1])
	if err != nil || loaded.ReplyToText != "" || loaded.ReplyToMessageID != nil {
		t.Fatal("expired reply preview", loaded, err)
	}
	call(-1, "GET", ticket, "", 403)
	if gets.Load() != 1 {
		t.Fatal("expired ticket reached storage")
	}
	call(0, "PUT", fmt.Sprintf("/api/messages/%d", expiry.ID), `{"text":"edit"}`, 404)
	call(0, "POST", base+"/messages", ttlBody, 410)
	// Exactly one worker gets the row; durable cleanup survives the next invocation.
	var wg sync.WaitGroup
	var wins atomic.Int32
	errs := make(chan error, 2)
	for range 2 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			worked, e := s.purgeOneExpiredMessage(ctx)
			if worked {
				wins.Add(1)
			}
			errs <- e
		}()
	}
	wg.Wait()
	close(errs)
	for e := range errs {
		if e != nil {
			t.Fatal(e)
		}
	}
	if wins.Load() != 1 {
		t.Fatal("duplicate purge", wins.Load())
	}
	var snapshot, body string
	var pending int
	if err = db.QueryRow(ctx, "SELECT text,(SELECT snapshot FROM message_reports WHERE target_id=$1),(SELECT count(*) FROM expired_message_media WHERE storage_ref IN ($2,$3) AND state='pending') FROM messages WHERE id=$1", expiry.ID, ref, sharedRef).Scan(&body, &snapshot, &pending); err != nil || body != "" || snapshot != secret || pending != 2 {
		t.Fatal("purge/report snapshot", body, snapshot, pending, err)
	}
	for _, table := range []string{"message_pins", "message_attachments", "message_translations", "message_reactions"} {
		var n int
		if err = db.QueryRow(ctx, "SELECT count(*) FROM "+table+" WHERE message_id=$1", expiry.ID).Scan(&n); err != nil || n != 0 {
			t.Fatal("expired child remains", table, n, err)
		}
	}
	pub := rdb.Subscribe(ctx, fmt.Sprintf("chatnet:user:%d", ids[1]))
	defer pub.Close()
	if _, err = pub.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	if done, e := s.notifyOneExpiredMessage(ctx); e != nil || !done {
		t.Fatal(done, e)
	}
	msg, e := pub.ReceiveMessage(ctx)
	if e != nil || !strings.Contains(msg.Payload, "message.expired") || strings.Contains(msg.Payload, secret) {
		t.Fatal("expiry event", msg, e)
	}
	if done, e := s.notifyOneExpiredMessage(ctx); e != nil || done {
		t.Fatal("notification not checkpointed", done, e)
	}
	if _, e = s.deleteOneExpiredMedia(ctx); e == nil {
		t.Fatal("mock deletion failure was hidden")
	}
	fail.Store(false)
	for range 2 {
		if done, e := s.deleteOneExpiredMedia(ctx); e != nil || !done {
			t.Fatal("media retry/shared", done, e)
		}
	}
	if deletes.Load() != 2 {
		t.Fatal("wrong physical media deletions", deletes.Load())
	}
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if err = checkExpiryMedia(ctx, tx, []mediax.Attachment{{StorageRef: ref}}); !errors.Is(err, errExpiredMedia) {
		tx.Rollback(ctx)
		t.Fatal("deleted ref can be reused", err)
	}
	tx.Rollback(ctx)
	// The timestamp begins at dispatch, not scheduling.
	at := time.Now().Add(time.Hour).UTC().Format(time.RFC3339Nano)
	var job scheduledMessage
	if err = json.Unmarshal(call(0, "POST", base+"/scheduled-messages", fmt.Sprintf(`{"text":"later","clientId":"ttl-scheduled","sendAt":%q,"expiresInSeconds":86400}`, at), 201), &job); err != nil || job.ExpiresInSeconds != 86400 {
		t.Fatal(job, err)
	}
	exec("UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1", job.ID)
	id, _, done, err := s.dispatchScheduledMessage(ctx)
	if err != nil || !done || id == 0 {
		t.Fatal(id, done, err)
	}
	loaded, err = s.loadMessage(ctx, id, ids[0])
	if err != nil || loaded.ExpiresAt == nil || time.Until(*loaded.ExpiresAt) < 23*time.Hour+59*time.Minute || time.Until(*loaded.ExpiresAt) > 24*time.Hour {
		t.Fatal("wrong scheduled TTL", loaded, err)
	}
	t.Run("text_expiry_worker_stop_and_restart", func(t *testing.T) {
		first := post(`{"text":"first worker fixture","clientId":"worker-expiry-first","expiresInSeconds":3600}`, 201)
		future := post(`{"text":"future worker fixture","clientId":"worker-expiry-future","expiresInSeconds":86400}`, 201)
		row := func(id int64) string {
			t.Helper()
			var raw string
			if err := db.QueryRow(ctx, "SELECT to_jsonb(m)::text FROM messages m WHERE id=$1", id).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			return raw
		}
		futureBefore, normalBefore, scheduledBefore := row(future.ID), row(normal.ID), row(id)
		deletesBefore := deletes.Load()
		channels := []string{authx.UserChannel(ids[0]), authx.UserChannel(ids[1])}
		observer := rdb.Subscribe(ctx, channels...)
		defer observer.Close()
		for range channels {
			if _, err := observer.Receive(ctx); err != nil {
				t.Fatal(err)
			}
		}
		cycle := func(mid int64) {
			t.Helper()
			var count int
			if err := db.QueryRow(ctx, `SELECT
			(SELECT count(*) FROM messages WHERE expires_at<=NOW() AND expiry_purged_at IS NULL)+
			(SELECT count(*) FROM messages WHERE expiry_purged_at IS NOT NULL AND expiry_notified_at IS NULL)+
			(SELECT count(*) FROM expired_message_media WHERE state='pending')`).Scan(&count); err != nil || count != 0 {
				t.Fatal("isolated expiry queue not empty", count, err)
			}
			exec("UPDATE messages SET expires_at=NOW()-interval '1 second' WHERE id=$1", mid)
			worker, stop := context.WithCancel(ctx)
			done := make(chan struct{})
			go func() {
				defer close(done)
				s.runMessageExpiry(worker)
			}()
			defer func() {
				stop()
				select {
				case <-done:
				case <-time.After(3 * time.Second):
					t.Error("expiry worker did not stop")
				}
			}()
			deadline, cancel := context.WithTimeout(ctx, 8*time.Second)
			defer cancel()
			want := map[string]bool{channels[0]: true, channels[1]: true}
			for len(want) > 0 {
				m, err := observer.ReceiveMessage(deadline)
				if err != nil {
					t.Fatal("wait for expiry event", err)
				}
				var event realtimeEvent
				if err := json.Unmarshal([]byte(m.Payload), &event); err != nil || event.Type != "message.expired" ||
					event.MessageID != mid || event.ConversationID != room || !want[m.Channel] {
					t.Fatal("unexpected or duplicate expiry event", err)
				}
				delete(want, m.Channel)
			}
			// Expiry publishes before committing its notification marker.
			// Observe the committed marker, not merely the event, before stopping.
			ticker := time.NewTicker(10 * time.Millisecond)
			defer ticker.Stop()
			for {
				var committed bool
				if err := db.QueryRow(deadline, "SELECT text='' AND expiry_purged_at IS NOT NULL AND expiry_notified_at IS NOT NULL FROM messages WHERE id=$1", mid).Scan(&committed); err != nil {
					t.Fatal(err)
				}
				if committed {
					break
				}
				select {
				case <-ticker.C:
				case <-deadline.Done():
					t.Fatal("expiry notification marker did not commit")
				}
			}
			stop()
			select {
			case <-done:
			case <-deadline.Done():
				t.Fatal("expiry worker shutdown timed out")
			}
			marker := fmt.Sprintf("expiry-worker-marker-%d", mid)
			if err := rdb.Publish(deadline, channels[0], marker).Err(); err != nil {
				t.Fatal(err)
			}
			m, err := observer.ReceiveMessage(deadline)
			if err != nil || m.Channel != channels[0] || m.Payload != marker {
				t.Fatal("extra expiry event after shutdown", err)
			}
		}
		cycle(first.ID)
		firstAfter := row(first.ID)
		if row(future.ID) != futureBefore || row(normal.ID) != normalBefore || row(id) != scheduledBefore {
			t.Fatal("worker changed unexpired text")
		}
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
		if row(first.ID) != firstAfter || row(future.ID) != futureBefore {
			t.Fatal("migration changed expired or future message")
		}
		cycle(future.ID)
		if row(first.ID) != firstAfter || row(normal.ID) != normalBefore || row(id) != scheduledBefore || deletes.Load() != deletesBefore {
			t.Fatal("worker restart changed earlier or unrelated data")
		}
	})
}
