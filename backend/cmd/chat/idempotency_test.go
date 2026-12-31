package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSameMessageRequest(t *testing.T) {
	reply := int64(7)
	base := message{ConversationID: 3, Text: "hello", ReplyToMessageID: &reply,
		Attachments: []mediax.Attachment{{StorageRef: "object/a"}, {StorageRef: "object/b"}}}
	inputs := []mediax.AttachmentInput{{StorageRef: "object/a"}, {StorageRef: "object/b"}}
	if !sameMessageRequest(base, 3, "hello", &reply, inputs) {
		t.Fatal("same request must be accepted")
	}
	if !sameMessageRequestForwarded(base, 3, "hello", &reply, inputs, false, 0) {
		t.Fatal("ordinary message must retain its non-forwarded identity")
	}
	if sameMessageRequestForwarded(base, 3, "hello", &reply, inputs, true, 0) {
		t.Fatal("forwarded requests cannot reuse client IDs of ordinary messages")
	}
	base.Forwarded = true
	if !sameMessageRequestForwarded(base, 3, "hello", &reply, inputs, true, 0) {
		t.Fatal("forwarded request should match its own message")
	}
	base.Forwarded = false
	for _, tc := range []struct {
		name           string
		conversationID int64
		text           string
		reply          *int64
		attachments    []mediax.AttachmentInput
	}{
		{"different conversation", 4, "hello", &reply, inputs},
		{"different body", 3, "another", &reply, inputs},
		{"missing reply", 3, "hello", nil, inputs},
		{"missing attachment", 3, "hello", &reply, inputs[:1]},
		{"reordered attachments", 3, "hello", &reply, []mediax.AttachmentInput{inputs[1], inputs[0]}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if sameMessageRequest(base, tc.conversationID, tc.text, tc.reply, tc.attachments) {
				t.Fatal("reused client ID with different payload must be rejected")
			}
		})
	}
}

func TestMessageRequestFingerprint(t *testing.T) {
	reply := int64(17)
	refs := []mediax.AttachmentInput{
		{StorageRef: "s3://bucket/ref-1"},
		{StorageRef: "s3://bucket/ref-2"},
	}
	baseline := messageRequestFingerprint(3, "hello", &reply, refs)
	if baseline != messageRequestFingerprint(3, "hello", &reply, refs) || len(baseline) != 64 {
		t.Fatal("fingerprint must be deterministic and SHA-256 hex")
	}
	if regular := messageRequestFingerprintForwarded(3, "hello", &reply, refs, false, 0); regular != baseline {
		t.Fatal("ordinary message fingerprints must remain backward compatible")
	}
	if forwarded := messageRequestFingerprintForwarded(3, "hello", &reply, refs, true, 0); forwarded == baseline || forwarded != messageRequestFingerprintForwarded(3, "hello", &reply, refs, true, 0) {
		t.Fatal("forwarded fingerprints must differ from regular messages and remain deterministic")
	}
	for _, tc := range []struct {
		name         string
		conversation int64
		text         string
		reply        *int64
		attachments  []mediax.AttachmentInput
	}{
		{"conversation change", 4, "hello", &reply, refs},
		{"content change", 3, "edited", &reply, refs},
		{"removed reply", 3, "hello", nil, refs},
		{"removed media", 3, "hello", &reply, refs[:1]},
		{"reordered media", 3, "hello", &reply, []mediax.AttachmentInput{refs[1], refs[0]}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := messageRequestFingerprint(tc.conversation, tc.text, tc.reply, tc.attachments); got == baseline {
				t.Fatal("different message request must change immutable fingerprint")
			}
		})
	}
	if baseline != messageRequestFingerprint(3, "hello", &reply,
		[]mediax.AttachmentInput{{StorageRef: " s3://bucket/ref-1 "}, {StorageRef: "s3://bucket/ref-2"}}) {
		t.Fatal("whitespace around storage ref must be normalized")
	}
}

func TestMessageIdempotencyIntegration(t *testing.T) {
	dbURL, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dbURL == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis via CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR")
	}
	ctx, stop := context.WithTimeout(context.Background(), 90*time.Second)
	defer stop()
	cfg, err := pgxpool.ParseConfig(dbURL)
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
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}

	var users [3]int64
	for i := range users {
		username := fmt.Sprintf("msgretry_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!',$2) RETURNING id`, username+"@example.com", username).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", users[i])
	}
	var conversationID int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by)
		VALUES('direct',$1,$2) RETURNING id`, directKey(users[0], users[1]), users[0]).Scan(&conversationID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", conversationID)
	for _, userID := range users[:2] {
		if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id)
			VALUES($1,$2)`, conversationID, userID); err != nil {
			t.Fatal(err)
		}
	}

	token, err := authx.Sign("test", users[0], "sender", "Sender")
	if err != nil {
		t.Fatal(err)
	}
	handler := authx.Middleware("test", http.HandlerFunc(s.createMessage))
	sendVia := func(h http.Handler, clientID, body string) (int, message) {
		t.Helper()
		r := httptest.NewRequest(http.MethodPost, fmt.Sprintf("/api/conversations/%d/messages", conversationID),
			strings.NewReader(fmt.Sprintf(`{"clientId":%q,"text":%q}`, clientID, body))).WithContext(ctx)
		r.SetPathValue("id", fmt.Sprint(conversationID))
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		var m message
		_ = json.Unmarshal(w.Body.Bytes(), &m)
		return w.Code, m
	}

	send := func(clientID, body string) (int, message) {
		return sendVia(handler, clientID, body)
	}

	// Subscribe as user B before user A sends: this verifies the real Redis fanout.
	pubsub := rdb.Subscribe(ctx, userChannel(users[1]))
	defer pubsub.Close()
	subscribeCtx, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	if _, err := pubsub.Receive(subscribeCtx); err != nil {
		t.Fatal(err)
	}
	events := pubsub.Channel()

	clientID := fmt.Sprintf("retry-%d", time.Now().UnixNano())
	status, original := send(clientID, "hello")
	if status != http.StatusCreated || original.ID <= 0 || original.ClientID != clientID {
		t.Fatalf("first send: status=%d message=%+v", status, original)
	}
	select {
	case event := <-events:
		var update realtimeEvent
		if err := json.Unmarshal([]byte(event.Payload), &update); err != nil || update.Type != "message" || update.Message == nil || update.Message.ID != original.ID {
			t.Fatalf("user B received wrong realtime event: %+v %v", update, err)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("user B did not receive the realtime message")
	}
	// User C was never added to the conversation and cannot fetch its history.
	outsiderToken, err := authx.Sign("test", users[2], "outsider", "Outsider")
	if err != nil {
		t.Fatal(err)
	}
	listRequest := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/conversations/%d/messages", conversationID), nil)
	listRequest.SetPathValue("id", fmt.Sprint(conversationID))
	listRequest.Header.Set("Authorization", "Bearer "+outsiderToken)
	listResult := httptest.NewRecorder()
	authx.Middleware("test", http.HandlerFunc(s.listMessages)).ServeHTTP(listResult, listRequest)
	if listResult.Code != http.StatusForbidden {
		t.Fatalf("user C accessed private conversation: HTTP %d", listResult.Code)
	}
	// A service restart and migration must preserve the durable receipt.
	// Replays now go through a different server instance and connection pools.
	const parallel = 5
	appName := fmt.Sprintf("message-retry-fixture-%d", time.Now().UnixNano())
	reopenedConfig, err := pgxpool.ParseConfig(dbURL)
	if err != nil {
		t.Fatal("invalid disposable database configuration")
	}
	// Each in-flight request needs a connection while waiting at the lock.
	// Name only this fixture pool so the barrier cannot observe other tests.
	reopenedConfig.ConnConfig.RuntimeParams["application_name"] = appName
	reopenedConfig.MaxConns = max(reopenedConfig.MaxConns, parallel+1)
	reopenedDB, err := pgxpool.NewWithConfig(ctx, reopenedConfig)
	if err != nil {
		t.Fatal(err)
	}
	defer reopenedDB.Close()
	if err := database.Migrate(ctx, reopenedDB); err != nil {
		t.Fatal(err)
	}
	reopenedRedis := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer reopenedRedis.Close()
	restarted := &server{db: reopenedDB, redis: reopenedRedis, push: onesignalx.New("", "")}
	handler = authx.Middleware("test", http.HandlerFunc(restarted.createMessage))
	if status, replay := send(clientID, "hello"); status != http.StatusOK || replay.ID != original.ID {
		t.Fatalf("lost ACK replay: status=%d message=%+v", status, replay)
	}
	if status, _ := send(clientID, "different text"); status != http.StatusConflict {
		t.Fatalf("client ID collision should be 409, got %d", status)
	}

	// The handlers publish synchronously. A unique marker on the same Redis
	// channel bounds the observation without guessing how long to sleep.
	expectNoPeerFanout := func(t *testing.T, marker string, messageID int64) {
		t.Helper()
		deadline, cancel := context.WithTimeout(ctx, 3*time.Second)
		defer cancel()
		if err := rdb.Publish(deadline, userChannel(users[1]), marker).Err(); err != nil {
			t.Fatalf("publish fixture marker: %v", err)
		}
		for {
			select {
			case event, ok := <-events:
				if !ok || event == nil {
					t.Fatal("peer fixture subscription closed")
				}
				if event.Payload == marker {
					return
				}
				var update realtimeEvent
				if json.Unmarshal([]byte(event.Payload), &update) == nil && update.Type == "message" &&
					update.Message != nil && update.Message.ID == messageID {
					t.Fatalf("unexpected repeat peer fanout for message %d", messageID)
				}
			case <-deadline.Done():
				t.Fatal("peer did not receive the fixture marker")
			}
		}
	}
	expectNoPeerFanout(t, "retry-fanout-end-"+clientID, original.ID)

	t.Run("publish failure leaves the message committed", func(t *testing.T) {
		failedRedis := redis.NewClient(&redis.Options{Addr: redisAddr})
		if err := failedRedis.Close(); err != nil {
			t.Fatalf("close isolated publish client: %v", err)
		}
		failedPublisher := &server{db: db, redis: failedRedis, push: onesignalx.New("", "")}
		failedHandler := authx.Middleware("test", http.HandlerFunc(failedPublisher.createMessage))
		failedClientID := "publish-failure-" + clientID
		const text = "persist despite publication failure"
		status, created := sendVia(failedHandler, failedClientID, text)
		if status != http.StatusCreated || created.ID <= 0 || created.ClientID != failedClientID {
			t.Fatalf("create with closed Redis client: status=%d message=%+v", status, created)
		}
		var savedID int64
		if err := db.QueryRow(ctx, "SELECT id FROM messages WHERE user_id=$1 AND client_id=$2",
			users[0], failedClientID).Scan(&savedID); err != nil || savedID != created.ID {
			t.Fatalf("message not persisted after publication failure: id=%d err=%v", savedID, err)
		}
		if status, receipt := send(failedClientID, text); status != http.StatusOK || receipt.ID != created.ID {
			t.Fatalf("retry against healthy Redis must reuse receipt: status=%d message=%+v", status, receipt)
		}
		expectNoPeerFanout(t, "failed-publish-end-"+clientID, created.ID)
		// The peer missed the live event. A reconnect from the last seen
		// cursor must recover exactly the committed message once.
		peerToken, err := authx.Sign("test", users[1], "peer", "Peer")
		if err != nil {
			t.Fatal(err)
		}
		load := func(after int64) []message {
			t.Helper()
			r := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/conversations/%d/messages?after=%d", conversationID, after), nil)
			r.SetPathValue("id", fmt.Sprint(conversationID))
			r.Header.Set("Authorization", "Bearer "+peerToken)
			w := httptest.NewRecorder()
			authx.Middleware("test", http.HandlerFunc(restarted.listMessages)).ServeHTTP(w, r)
			var items []message
			if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &items) != nil {
				t.Fatalf("reconnect history HTTP %d", w.Code)
			}
			return items
		}
		items := load(original.ID)
		if len(items) != 1 || items[0].ID != created.ID || items[0].Text != text || items[0].ClientID != failedClientID {
			t.Fatal("reconnect lost or duplicated the durable message")
		}
		if items := load(created.ID); len(items) != 0 {
			t.Fatal("reconnect repeated the acknowledged message")
		}

	})

	t.Run("commit failure preserves archives and retry", func(t *testing.T) {
		var actual, schema string
		if err := db.QueryRow(ctx, "SELECT current_database(), current_schema()").Scan(&actual, &schema); err != nil || actual != cfg.ConnConfig.Database || schema != "public" {
			t.Fatal("message fault requires public disposable database")
		}
		exec := func(q string, args ...any) {
			t.Helper()
			if _, err := db.Exec(ctx, q, args...); err != nil {
				t.Fatal(err)
			}
		}
		faultID := "commit-fault-" + clientID
		const body = "message committed only after successful retry"
		exec("INSERT INTO conversation_archives(conversation_id,user_id,archived_at) VALUES($1,$2,'2026-12-01T00:00:00Z'),($1,$3,'2026-12-02T00:00:00Z')", conversationID, users[0], users[1])
		var channels [2]<-chan *redis.Message
		for i, user := range users[:2] {
			sub := rdb.Subscribe(ctx, userChannel(user))
			defer sub.Close()
			if _, err := sub.Receive(ctx); err != nil {
				t.Fatal(err)
			}
			channels[i] = sub.Channel()
		}
		// The handler publishes synchronously only after commit. Markers bound
		// both channel observations without relying on an arbitrary sleep.
		checkEvents := func(t *testing.T, wantID int64, want int) {
			t.Helper()
			for i, user := range users[:2] {
				marker := fmt.Sprintf("commit-fault-end-%d-%d", i, time.Now().UnixNano())
				deadline, cancel := context.WithTimeout(ctx, 3*time.Second)
				if n, err := rdb.Publish(deadline, userChannel(user), marker).Result(); err != nil || n < 1 {
					cancel()
					t.Fatal("marker publish failed", err)
				}
				messages, updates := 0, 0
			read:
				for {
					select {
					case msg, ok := <-channels[i]:
						if !ok || msg == nil {
							cancel()
							t.Fatal("fixture channel closed")
						}
						if msg.Payload == marker {
							break read
						}
						var event realtimeEvent
						if err := json.Unmarshal([]byte(msg.Payload), &event); err != nil {
							cancel()
							t.Fatal("invalid realtime event", err)
						}
						if event.ConversationID != conversationID {
							continue
						}
						switch event.Type {
						case "message":
							if event.Message == nil || event.Message.ID != wantID || event.Message.ClientID != faultID {
								cancel()
								t.Fatal("unexpected message event")
							}
							messages++
						case "conversation.updated":
							updates++
						}
					case <-deadline.Done():
						cancel()
						t.Fatal("fixture marker timeout")
					}
				}
				cancel()
				if messages != want || updates != want {
					t.Fatalf("actor %d events message=%d archive=%d want %d each", i, messages, updates, want)
				}
			}
		}
		checkState := func(t *testing.T, wantMessage, wantArchives int) {
			t.Helper()
			var messages, archives, preserved int
			if err := db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM messages WHERE user_id=$1 AND client_id=$2),
 (SELECT count(*) FROM conversation_archives WHERE conversation_id=$3),
 (SELECT count(*) FROM conversation_archives WHERE conversation_id=$3 AND ((user_id=$1 AND archived_at='2026-12-01T00:00:00Z') OR (user_id=$4 AND archived_at='2026-12-02T00:00:00Z')))`, users[0], faultID, conversationID, users[1]).Scan(&messages, &archives, &preserved); err != nil || messages != wantMessage || archives != wantArchives || preserved != wantArchives {
				t.Fatalf("message/archive state %d/%d/%d err=%v", messages, archives, preserved, err)
			}
		}
		t.Run("deferred commit fault", func(t *testing.T) {
			ident := pgx.Identifier{fmt.Sprintf("message_fixture_fault_%d", time.Now().UnixNano())}.Sanitize()
			exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture message commit fault'; END $$")
			t.Cleanup(func() {
				if _, err := db.Exec(context.Background(), "DROP FUNCTION "+ident+"()"); err != nil {
					t.Error(err)
				}
			})
			// Client ID and conversation are both synthetic, generated locally.
			if _, err := db.Exec(ctx, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON messages DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d AND NEW.client_id='%s') EXECUTE FUNCTION %s()", ident, conversationID, users[0], faultID, ident)); err != nil {
				t.Fatal(err)
			}
			t.Cleanup(func() {
				if _, err := db.Exec(context.Background(), "DROP TRIGGER "+ident+" ON messages"); err != nil {
					t.Error(err)
				}
			})
			if status, _ := send(faultID, body); status != http.StatusInternalServerError {
				t.Fatalf("fault status=%d want 500", status)
			}
			checkState(t, 0, 2)
			checkEvents(t, 0, 0)
		})
		if t.Failed() {
			return
		}
		status, created := send(faultID, body)
		if status != http.StatusCreated || created.ID <= 0 || created.ClientID != faultID || created.Text != body {
			t.Fatalf("retry status=%d", status)
		}
		checkState(t, 1, 0)
		var fingerprint string
		if err := db.QueryRow(ctx, "SELECT request_fingerprint FROM messages WHERE id=$1", created.ID).Scan(&fingerprint); err != nil || fingerprint != messageRequestFingerprint(conversationID, body, nil, nil) {
			t.Fatal("retry fingerprint mismatch", err)
		}
		checkEvents(t, created.ID, 1)
		if status, replay := send(faultID, body); status != 200 || replay.ID != created.ID {
			t.Fatalf("replay status=%d", status)
		}
		if status, _ := send(faultID, "different body"); status != 409 {
			t.Fatalf("different body status=%d", status)
		}
		checkState(t, 1, 0)
		checkEvents(t, created.ID, 0)
		peerToken, err := authx.Sign("test", users[1], "peer", "Peer")
		if err != nil {
			t.Fatal(err)
		}
		r := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/conversations/%d/messages?after=%d", conversationID, created.ID-1), nil).WithContext(ctx)
		r.SetPathValue("id", fmt.Sprint(conversationID))
		r.Header.Set("Authorization", "Bearer "+peerToken)
		w := httptest.NewRecorder()
		authx.Middleware("test", http.HandlerFunc(restarted.listMessages)).ServeHTTP(w, r)
		var messages []message
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &messages) != nil || len(messages) != 1 || messages[0].ID != created.ID || messages[0].Text != body {
			t.Fatal("peer history did not contain exactly one recovered message")
		}
	})

	// Lost HTTP ACK can arrive after the original has been edited/recalled.
	// The immutable request fingerprint must still identify the original POST.
	editReq := httptest.NewRequest(http.MethodPatch, fmt.Sprintf("/api/messages/%d", original.ID), strings.NewReader(`{"text":"updated on another device"}`))
	editReq.SetPathValue("id", fmt.Sprint(original.ID))
	editReq.Header.Set("Authorization", "Bearer "+token)
	editResponse := httptest.NewRecorder()
	authx.Middleware("test", http.HandlerFunc(s.editMessage)).ServeHTTP(editResponse, editReq)
	if editResponse.Code != http.StatusOK {
		t.Fatalf("could not edit original: %s", editResponse.Body.String())
	}
	if status, replay := send(clientID, "hello"); status != http.StatusOK || replay.ID != original.ID || replay.Text != "updated on another device" {
		t.Fatalf("retry after edit must reuse original ID: status=%d msg=%+v", status, replay)
	}
	if status, _ := send(clientID, "updated on another device"); status != http.StatusConflict {
		t.Fatalf("mutated text must not become accepted as original fingerprint, got %d", status)
	}

	// A blocked sender cannot deliver new text by editing an old message.
	if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[1], users[0]); err != nil {
		t.Fatal(err)
	}
	blockedReq := httptest.NewRequest(http.MethodPatch, fmt.Sprintf("/api/messages/%d", original.ID), strings.NewReader(`{"text":"after block"}`))
	blockedReq.SetPathValue("id", fmt.Sprint(original.ID))
	blockedReq.Header.Set("Authorization", "Bearer "+token)
	blockedResponse := httptest.NewRecorder()
	authx.Middleware("test", http.HandlerFunc(s.editMessage)).ServeHTTP(blockedResponse, blockedReq)
	var storedText string
	if err := db.QueryRow(ctx, "SELECT text FROM messages WHERE id=$1", original.ID).Scan(&storedText); err != nil || blockedResponse.Code != http.StatusForbidden || storedText != "updated on another device" {
		t.Fatalf("edit after block: status=%d text=%q err=%v", blockedResponse.Code, storedText, err)
	}
	if _, err := db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1", users[1]); err != nil {
		t.Fatal(err)
	}

	revokeReq := httptest.NewRequest(http.MethodDelete, fmt.Sprintf("/api/messages/%d", original.ID), nil)
	revokeReq.SetPathValue("id", fmt.Sprint(original.ID))
	revokeReq.Header.Set("Authorization", "Bearer "+token)
	revokeResponse := httptest.NewRecorder()
	authx.Middleware("test", http.HandlerFunc(s.deleteMessage)).ServeHTTP(revokeResponse, revokeReq)
	if revokeResponse.Code != http.StatusOK {
		t.Fatalf("could not recall original: %s", revokeResponse.Body.String())
	}
	if status, replay := send(clientID, "hello"); status != http.StatusOK || replay.ID != original.ID || !replay.Deleted {
		t.Fatalf("retry after recall must reuse recalled message ID: status=%d msg=%+v", status, replay)
	}

	// Hold this conversation's parent row. All five real requests must
	// pass the initial receipt lookup and reach guardPlaintextDuringMLS'
	// FOR SHARE before any can INSERT. This makes the unique-index conflict
	// recovery deterministic, rather than depending on goroutine scheduling.
	hold, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer hold.Rollback(context.Background())
	var lockedID int64
	if err := hold.QueryRow(ctx, "SELECT id FROM conversations WHERE id=$1 FOR UPDATE", conversationID).Scan(&lockedID); err != nil || lockedID != conversationID {
		t.Fatal("cannot establish fixture conversation lock")
	}
	var wg sync.WaitGroup
	codes := make(chan int, parallel)
	ids := make(chan int64, parallel)
	for i := 0; i < parallel; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			status, m := send("parallel-"+clientID, "race")
			codes <- status
			ids <- m.ID
		}()
	}
	// Poll PostgreSQL's actual wait state, not an arbitrary delay. A
	// transaction can wait on the tuple or its owning transaction, so use
	// the named fixture pool and exact guarded SELECT to identify all five.
	barrier, cancelBarrier := context.WithTimeout(ctx, 10*time.Second)
	ticker := time.NewTicker(5 * time.Millisecond)
	var waiting int
	var barrierErr error
wait:
	for {
		barrierErr = db.QueryRow(barrier, `SELECT count(*) FROM pg_stat_activity
			WHERE application_name=$1 AND wait_event_type='Lock'
			AND query LIKE '%FROM conversations WHERE id=$1 FOR SHARE%'`, appName).Scan(&waiting)
		if barrierErr != nil || waiting == parallel {
			break
		}
		select {
		case <-barrier.Done():
			barrierErr = barrier.Err()
			break wait
		case <-ticker.C:
		}
	}
	ticker.Stop()
	cancelBarrier()
	// Release and join even on a barrier error, so no fixture worker survives.
	releaseErr := hold.Commit(ctx)
	wg.Wait()
	close(codes)
	close(ids)
	if barrierErr != nil || waiting != parallel || releaseErr != nil {
		t.Fatalf("concurrent retry lock barrier: %d/%d waiting (barrier=%v, release=%v)", waiting, parallel, barrierErr, releaseErr)
	}
	t.Logf("deterministic concurrent retry: %d/%d requests passed receipt lookup and waited before INSERT", waiting, parallel)
	var raceID int64
	created, replayed := 0, 0
	for code := range codes {
		switch code {
		case http.StatusCreated:
			created++
		case http.StatusOK:
			replayed++
		default:
			t.Fatalf("concurrent retry status=%d", code)
		}
	}
	if created != 1 || replayed != parallel-1 {
		t.Fatalf("concurrent status counts created=%d replayed=%d", created, replayed)
	}
	for id := range ids {
		if id <= 0 || (raceID != 0 && id != raceID) {
			t.Fatalf("multiple IDs for same client ID: %d and %d", raceID, id)
		}
		raceID = id
	}
	var count int
	if err := db.QueryRow(ctx, `SELECT COUNT(*) FROM messages WHERE user_id=$1 AND client_id=$2`,
		users[0], "parallel-"+clientID).Scan(&count); err != nil || count != 1 {
		t.Fatalf("expected exactly one durable message, count=%d err=%v", count, err)
	}
	// The real winning request emits one message event; the four conflict
	// recovery responses must not republish it. The marker follows all five
	// responses on the same subscriber channel.
	marker := "parallel-retry-end-" + clientID
	fanoutCtx, cancelFanout := context.WithTimeout(ctx, 3*time.Second)
	defer cancelFanout()
	if err := rdb.Publish(fanoutCtx, userChannel(users[1]), marker).Err(); err != nil {
		t.Fatal("cannot publish fixture barrier")
	}
	fanout := 0
readFanout:
	for {
		select {
		case event, ok := <-events:
			if !ok || event == nil {
				t.Fatal("peer subscription closed")
			}
			if event.Payload == marker {
				break readFanout
			}
			var update realtimeEvent
			if json.Unmarshal([]byte(event.Payload), &update) == nil && update.Type == "message" && update.Message != nil && update.Message.ID == raceID {
				fanout++
			}
		case <-fanoutCtx.Done():
			t.Fatal("peer did not receive parallel retry marker")
		}
	}
	if fanout != 1 {
		t.Fatalf("parallel retry fanout count=%d want=1", fanout)
	}
	t.Logf("deterministic concurrent retry: created=%d replayed=%d durable=%d peer events=%d", created, replayed, count, fanout)

	t.Run("story reply authorization, history and immutable receipt", func(t *testing.T) {
		createStory := func(owner int64) int64 {
			t.Helper()
			var id int64
			if err := db.QueryRow(ctx, `INSERT INTO stories(user_id,kind,text_content,text_background)
				VALUES($1,'text','test story','berry') RETURNING id`, owner).Scan(&id); err != nil {
				t.Fatal(err)
			}
			return id
		}
		peerStory, otherStory, ownStory := createStory(users[1]), createStory(users[2]), createStory(users[0])
		secondStory := createStory(users[1])
		storyClientID := "story-" + clientID
		sendStory := func(actorToken string, ref int64, id string) (int, message) {
			t.Helper()
			req := httptest.NewRequest(http.MethodPost, fmt.Sprintf("/api/conversations/%d/messages", conversationID),
				strings.NewReader(fmt.Sprintf(`{"clientId":%q,"text":"story reply","replyToStoryId":%d}`, id, ref)))
			req.SetPathValue("id", fmt.Sprint(conversationID))
			req.Header.Set("Authorization", "Bearer "+actorToken)
			res := httptest.NewRecorder()
			handler.ServeHTTP(res, req)
			var msg message
			_ = json.Unmarshal(res.Body.Bytes(), &msg)
			return res.Code, msg
		}
		for _, ref := range []int64{otherStory, ownStory} {
			if code, _ := sendStory(token, ref, fmt.Sprintf("wrong-story-%d", ref)); code != http.StatusNotFound {
				t.Fatalf("non-peer Story must be rejected, got %d", code)
			}
		}
		if code, _ := sendStory(outsiderToken, peerStory, "outsider-"+storyClientID); code != http.StatusForbidden {
			t.Fatalf("nonmember Story reply must be rejected, got %d", code)
		}
		code, original := sendStory(token, peerStory, storyClientID)
		if code != http.StatusCreated || original.ReplyToStoryID == nil || *original.ReplyToStoryID != peerStory {
			t.Fatalf("Story reply receipt: status=%d msg=%+v", code, original)
		}
		// Earlier events may already be buffered; inspect the exact new message.
		deadline := time.After(3 * time.Second)
		for received := false; !received; {
			select {
			case event := <-events:
				if event == nil {
					t.Fatal("realtime subscription closed")
				}
				var update realtimeEvent
				if json.Unmarshal([]byte(event.Payload), &update) == nil && update.Type == "message" &&
					update.Message != nil && update.Message.ID == original.ID {
					if update.Message.ReplyToStoryID == nil || *update.Message.ReplyToStoryID != peerStory {
						t.Fatal("realtime receipt omitted Story reference")
					}
					received = true
				}
			case <-deadline:
				t.Fatal("peer did not receive Story reply realtime")
			}
		}
		if code, _ := sendStory(token, secondStory, storyClientID); code != http.StatusConflict {
			t.Fatalf("changed Story reference must conflict: %d", code)
		}
		peerToken, err := authx.Sign("test", users[1], "peer", "Peer")
		if err != nil {
			t.Fatal(err)
		}
		readHistory := func(actorToken string) message {
			t.Helper()
			req := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/conversations/%d/messages", conversationID), nil)
			req.SetPathValue("id", fmt.Sprint(conversationID))
			req.Header.Set("Authorization", "Bearer "+actorToken)
			res := httptest.NewRecorder()
			authx.Middleware("test", http.HandlerFunc(s.listMessages)).ServeHTTP(res, req)
			var history []message
			if res.Code != http.StatusOK || json.Unmarshal(res.Body.Bytes(), &history) != nil {
				t.Fatalf("history: %d %s", res.Code, res.Body.String())
			}
			for _, item := range history {
				if item.ID == original.ID {
					return item
				}
			}
			t.Fatal("Story reply missing from history")
			return message{}
		}
		for _, actorToken := range []string{token, peerToken} {
			if item := readHistory(actorToken); item.ReplyToStoryID == nil || *item.ReplyToStoryID != peerStory {
				t.Fatalf("Story reference missing in history: %+v", item)
			}
		}
		if _, err := db.Exec(ctx, "UPDATE stories SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1", peerStory); err != nil {
			t.Fatal(err)
		}
		if code, _ := sendStory(token, peerStory, "expired-"+storyClientID); code != http.StatusNotFound {
			t.Fatalf("new reply to expired Story must fail: %d", code)
		}
		if code, receipt := sendStory(token, peerStory, storyClientID); code != http.StatusOK || receipt.ID != original.ID || receipt.ReplyToStoryID == nil || *receipt.ReplyToStoryID != peerStory {
			t.Fatalf("replay after expiry must return original receipt: %d %+v", code, receipt)
		}
		if _, err := db.Exec(ctx, "DELETE FROM stories WHERE id=$1", peerStory); err != nil {
			t.Fatal(err)
		}
		if item := readHistory(peerToken); item.ReplyToStoryID == nil || *item.ReplyToStoryID != peerStory {
			t.Fatal("deleted Story must not delete historical reply reference")
		}
		if code, receipt := sendStory(token, peerStory, storyClientID); code != http.StatusOK || receipt.ID != original.ID {
			t.Fatalf("replay after Story deletion failed: %d %+v", code, receipt)
		}
		for _, pair := range [][2]int64{{users[0], users[1]}, {users[1], users[0]}} {
			if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1]); err != nil {
				t.Fatal(err)
			}
			code, _ := sendStory(token, secondStory, fmt.Sprintf("blocked-%d-%s", pair[0], clientID))
			if _, err := db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1]); err != nil {
				t.Fatal(err)
			}
			if code != http.StatusForbidden {
				t.Fatalf("blocked direct reply must fail: %d", code)
			}
		}
		recall := httptest.NewRequest(http.MethodDelete, fmt.Sprintf("/api/messages/%d", original.ID), nil)
		recall.SetPathValue("id", fmt.Sprint(original.ID))
		recall.Header.Set("Authorization", "Bearer "+token)
		res := httptest.NewRecorder()
		authx.Middleware("test", http.HandlerFunc(s.deleteMessage)).ServeHTTP(res, recall)
		if res.Code != http.StatusOK {
			t.Fatalf("recall: %d %s", res.Code, res.Body.String())
		}
		if item := readHistory(peerToken); !item.Deleted || item.ReplyToStoryID != nil {
			t.Fatalf("recalled Story reference exposed: %+v", item)
		}
		if code, receipt := sendStory(token, peerStory, storyClientID); code != http.StatusOK || receipt.ID != original.ID || !receipt.Deleted || receipt.ReplyToStoryID != nil {
			t.Fatalf("recalled Story reply receipt: %d %+v", code, receipt)
		}
	})

	t.Run("kicked member loses write and history privileges", func(t *testing.T) {
		var groupID int64
		if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by)
			VALUES('group','ACL integration', $1) RETURNING id`, users[0]).Scan(&groupID); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", groupID)
		for i, userID := range users[:2] {
			role := "member"
			if i == 0 {
				role = "owner"
			}
			if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role)
				VALUES($1,$2,$3)`, groupID, userID, role); err != nil {
				t.Fatal(err)
			}
		}
		memberToken, err := authx.Sign("test", users[1], "member", "Member")
		if err != nil {
			t.Fatal(err)
		}
		sendGroup := func() (int, message) {
			req := httptest.NewRequest(http.MethodPost,
				fmt.Sprintf("/api/conversations/%d/messages", groupID),
				strings.NewReader(`{"text":"before kick","clientId":"group-pre-kick"}`))
			req.SetPathValue("id", fmt.Sprint(groupID))
			req.Header.Set("Authorization", "Bearer "+memberToken)
			result := httptest.NewRecorder()
			authx.Middleware("test", http.HandlerFunc(s.createMessage)).ServeHTTP(result, req)
			var saved message
			_ = json.Unmarshal(result.Body.Bytes(), &saved)
			return result.Code, saved
		}
		status, groupMessage := sendGroup()
		if status != http.StatusCreated || groupMessage.ID <= 0 {
			t.Fatalf("member could not send prior to kick: HTTP %d msg=%+v", status, groupMessage)
		}
		if _, err := db.Exec(ctx,
			"DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2",
			groupID, users[1]); err != nil {
			t.Fatal(err)
		}

		if status, _ := sendGroup(); status != http.StatusForbidden {
			t.Fatalf("kicked member sent message: HTTP %d", status)
		}
		call := func(method, endpoint, body, messageID string, handler http.HandlerFunc) int {
			req := httptest.NewRequest(method, endpoint, strings.NewReader(body))
			req.SetPathValue("id", messageID)
			req.Header.Set("Authorization", "Bearer "+memberToken)
			result := httptest.NewRecorder()
			authx.Middleware("test", handler).ServeHTTP(result, req)
			return result.Code
		}
		endpoint := fmt.Sprintf("/api/messages/%d", groupMessage.ID)
		if code := call(http.MethodPatch, endpoint, `{"text":"illegal edit"}`, fmt.Sprint(groupMessage.ID), s.editMessage); code == http.StatusOK {
			t.Fatal("kicked member edited old message")
		}
		if code := call(http.MethodDelete, endpoint, "", fmt.Sprint(groupMessage.ID), s.deleteMessage); code == http.StatusOK {
			t.Fatal("kicked member recalled old message")
		}
		if code := call(http.MethodPost, endpoint+"/reactions", `{"emoji":"👍"}`, fmt.Sprint(groupMessage.ID), s.toggleMessageReaction); code != http.StatusForbidden {
			t.Fatalf("kicked member reaction was not rejected: HTTP %d", code)
		}
		if code := call(http.MethodGet, fmt.Sprintf("/api/conversations/%d/messages", groupID),
			"", fmt.Sprint(groupID), s.listMessages); code != http.StatusForbidden {
			t.Fatalf("kicked member read history: HTTP %d", code)
		}
		if code := call(http.MethodGet, fmt.Sprintf("/api/conversations/%d/shared", groupID),
			"", fmt.Sprint(groupID), s.listSharedContent); code != http.StatusForbidden {
			t.Fatalf("kicked member read shared media: HTTP %d", code)
		}
		var savedText string
		var deleted bool
		if err := db.QueryRow(ctx, "SELECT text,deleted_at IS NOT NULL FROM messages WHERE id=$1",
			groupMessage.ID).Scan(&savedText, &deleted); err != nil || savedText != "before kick" || deleted {
			t.Fatalf("denied writes altered stored message: %q deleted=%v err=%v", savedText, deleted, err)
		}
	})
}
