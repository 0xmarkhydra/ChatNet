package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"testing"
	"time"

	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestScheduledMessageCommitRecoveryIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if os.Getenv("CHATNET_SCHEDULED_TEST_DATABASE_URL") == "" || addr == "" {
		t.Skip("isolated scheduled-message PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, requireDisposableChatDB(t, "CHATNET_SCHEDULED_TEST_DATABASE_URL"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if err = database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
	t.Setenv("CHATNET_E2EE_AUTO_DEFAULT", "0")
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", ""), messageExpiryEnabled: true}
	exec := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(cleanup, sql, args...); err != nil {
				t.Error(err)
			}
		})
	}
	var users [3]int64
	stamp := time.Now().UnixNano()
	for i := range users {
		name := fmt.Sprintf("scheduled_recovery_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL(t, "DELETE FROM users WHERE id=$1", users[i])
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id", directKey(users[0], users[1]), users[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	cleanupSQL(t, "DELETE FROM conversations WHERE id=$1", room)
	exec(t, "INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)", room, users[0], users[1])
	exec(t, "INSERT INTO conversation_archives(conversation_id,user_id,archived_at) VALUES($1,$2,'2026-12-01T00:00:00Z'),($1,$3,'2026-12-02T00:00:00Z')", room, users[0], users[1])
	const body = "Tin nhắn hẹn giờ: giữ nguyên khi commit lỗi 🧳"
	input := scheduleMessageInput{Text: body, ClientID: "recovery-fixture", SendAt: time.Now().Add(time.Hour).UTC().Truncate(time.Microsecond), Silent: true, ExpiresInSeconds: 3600}
	job, err := s.createScheduledMessage(ctx, room, users[0], input)
	if err != nil || job.ID <= 0 {
		t.Fatal("create fixture schedule", err)
	}
	// The worker scans the entire due queue. Never claim another fixture's job.
	var dueCount int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM scheduled_messages WHERE state='pending' AND send_at<=NOW()").Scan(&dueCount); err != nil || dueCount != 0 {
		t.Fatal("isolated due queue not empty", dueCount, err)
	}
	var due time.Time
	if err = db.QueryRow(ctx, "UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1 RETURNING send_at", job.ID).Scan(&due); err != nil {
		t.Fatal(err)
	}
	var channels [3]<-chan *redis.Message
	for i, user := range users {
		sub := rdb.Subscribe(ctx, userChannel(user))
		defer sub.Close()
		if _, err = sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	checkEvents := func(t *testing.T, wantID int64, want int) {
		t.Helper()
		for i, user := range users {
			marker := fmt.Sprintf("scheduled-recovery-%d-%d-%d", stamp, i, time.Now().UnixNano())
			deadline, stop := context.WithTimeout(ctx, 3*time.Second)
			if n, err := rdb.Publish(deadline, userChannel(user), marker).Result(); err != nil || n < 1 {
				stop()
				t.Fatal("marker publish failed", err)
			}
			messages, updates := 0, 0
		read:
			for {
				select {
				case msg, ok := <-channels[i]:
					if !ok || msg == nil {
						stop()
						t.Fatal("fixture channel closed")
					}
					if msg.Payload == marker {
						break read
					}
					var event realtimeEvent
					if err := json.Unmarshal([]byte(msg.Payload), &event); err != nil {
						stop()
						t.Fatal("invalid realtime event", err)
					}
					if event.ConversationID != room {
						stop()
						t.Fatal("unexpected fixture room")
					}
					switch event.Type {
					case "message":
						if event.Message == nil || event.Message.ID != wantID || event.Message.Text != body || !event.Message.Silent || event.Message.ExpiresAt == nil {
							stop()
							t.Fatal("unexpected scheduled message event")
						}
						messages++
					case "conversation.updated":
						updates++
					default:
						stop()
						t.Fatalf("unexpected event type %s", event.Type)
					}
				case <-deadline.Done():
					stop()
					t.Fatal("fixture marker timeout")
				}
			}
			stop()
			expected := want
			if i == 2 {
				expected = 0
			}
			if messages != expected || updates != expected {
				t.Fatalf("actor %d message/update=%d/%d want %d", i, messages, updates, expected)
			}
		}
	}
	checkState := func(t *testing.T, wantState string, wantMessages, wantArchives int) scheduledMessage {
		t.Helper()
		m, err := scanScheduled(db.QueryRow(ctx, "SELECT "+scheduledColumns+" FROM scheduled_messages WHERE id=$1", job.ID))
		if err != nil || m.State != wantState || !m.SendAt.Equal(due) || !m.Silent || m.ExpiresInSeconds != input.ExpiresInSeconds {
			t.Fatalf("queue state=%s want %s; err=%v", m.State, wantState, err)
		}
		if wantState == "pending" && (m.Text == nil || *m.Text != body || m.MessageID != nil) ||
			wantState == "sent" && (m.Text != nil || m.MessageID == nil || *m.MessageID <= 0) {
			t.Fatal("queue body or message link does not match state")
		}
		var fingerprint string
		var messages, archives, preserved int
		if err = db.QueryRow(ctx, `SELECT request_fingerprint,
 (SELECT count(*) FROM messages WHERE conversation_id=$2),
 (SELECT count(*) FROM conversation_archives WHERE conversation_id=$2),
 (SELECT count(*) FROM conversation_archives WHERE conversation_id=$2 AND ((user_id=$3 AND archived_at='2026-12-01T00:00:00Z') OR (user_id=$4 AND archived_at='2026-12-02T00:00:00Z')))
 FROM scheduled_messages WHERE id=$1`, job.ID, room, users[0], users[1]).Scan(&fingerprint, &messages, &archives, &preserved); err != nil || fingerprint != input.fingerprint(room) || messages != wantMessages || archives != wantArchives || preserved != wantArchives {
			t.Fatalf("fixture state messages=%d archives=%d preserved=%d err=%v", messages, archives, preserved, err)
		}
		return m
	}
	t.Run("deferred commit failure", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("scheduled_recovery_%d", stamp)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture scheduled commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON scheduled_messages DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND NEW.state='sent') EXECUTE FUNCTION %s()", ident, job.ID, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON scheduled_messages")
		id, sender, processed, err := s.dispatchScheduledMessage(ctx)
		var pgErr *pgconn.PgError
		if id != 0 || sender != 0 || processed || !errors.As(err, &pgErr) || pgErr.Code != "P0001" || pgErr.Message != "fixture scheduled commit fault" {
			t.Fatalf("expected deferred commit failure: id=%d sender=%d processed=%t err=%v", id, sender, processed, err)
		}
		checkState(t, "pending", 0, 2)
		checkEvents(t, 0, 0)
		// The actual drain loop also stops on the same error without emitting.
		s.drainScheduledMessages(ctx)
		checkState(t, "pending", 0, 2)
		checkEvents(t, 0, 0)
	})
	if t.Failed() {
		return
	}
	s.drainScheduledMessages(ctx)
	sent := checkState(t, "sent", 1, 0)
	var actualBody string
	var sender int64
	var silent bool
	var expiresAt, createdAt time.Time
	if err = db.QueryRow(ctx, "SELECT text,user_id,silent,expires_at,created_at FROM messages WHERE id=$1 AND conversation_id=$2", *sent.MessageID, room).Scan(&actualBody, &sender, &silent, &expiresAt, &createdAt); err != nil || actualBody != body || sender != users[0] || !silent || expiresAt.Sub(createdAt) != time.Hour {
		t.Fatal("delivered message or flags differ", err)
	}
	checkEvents(t, *sent.MessageID, 1)
	replayed, err := s.createScheduledMessage(ctx, room, users[0], input)
	if err != nil || replayed.ID != job.ID || replayed.MessageID == nil || *replayed.MessageID != *sent.MessageID {
		t.Fatal("retry did not return delivered job", err)
	}
	s.drainScheduledMessages(ctx)
	checkState(t, "sent", 1, 0)
	checkEvents(t, *sent.MessageID, 0)
	t.Log("deferred commit rollback preserved queue and archives; retry emitted once to both members and never to outsider")
	t.Run("worker_stop_and_restart", func(t *testing.T) {
		// Reuse the real queue and subscriptions to exercise the ticker
		// lifecycle, not just synchronous calls to the drain method.
		makeJob := func(key string) scheduledMessage {
			t.Helper()
			in := input
			in.ClientID = key
			m, err := s.createScheduledMessage(ctx, room, users[0], in)
			if err != nil || m.State != "pending" || m.Text == nil || *m.Text != body {
				t.Fatal("worker fixture job creation", err)
			}
			return m
		}
		first, future := makeJob("worker-first"), makeJob("worker-future")
		queueRow := func(id int64) string {
			t.Helper()
			var raw string
			if err := db.QueryRow(ctx, "SELECT to_jsonb(q)::text FROM scheduled_messages q WHERE id=$1", id).Scan(&raw); err != nil {
				t.Fatal(err)
			}
			return raw
		}
		futureBefore := queueRow(future.ID)
		run := func(id int64) int64 {
			t.Helper()
			var count int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM scheduled_messages WHERE state='pending' AND send_at<=NOW()").Scan(&count); err != nil || count != 0 {
				t.Fatal("isolated queue unexpectedly contains another due job", err)
			}
			exec(t, "INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2),($1,$3)", room, users[0], users[1])
			exec(t, "UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1", id)
			observer := rdb.Subscribe(ctx, userChannel(users[0]), userChannel(users[1]))
			defer observer.Close()
			for range 2 {
				if _, err := observer.Receive(ctx); err != nil {
					t.Fatal(err)
				}
			}
			worker, stop := context.WithCancel(ctx)
			done := make(chan struct{})
			go func() {
				defer close(done)
				s.runScheduledMessages(worker)
			}()
			defer func() {
				stop()
				select {
				case <-done:
				case <-time.After(3 * time.Second):
					t.Error("scheduled worker did not stop")
				}
			}()
			deadline, cancel := context.WithTimeout(ctx, 8*time.Second)
			defer cancel()
			seen := map[string]bool{}
			for len(seen) < 4 {
				msg, err := observer.ReceiveMessage(deadline)
				if err != nil {
					t.Fatal("wait for scheduled worker events", err)
				}
				var ev realtimeEvent
				if err := json.Unmarshal([]byte(msg.Payload), &ev); err != nil || ev.ConversationID != room ||
					(ev.Type != "message" && ev.Type != "conversation.updated") {
					t.Fatal("unexpected worker event", err)
				}
				key := msg.Channel + "/" + ev.Type
				if seen[key] {
					t.Fatal("duplicate worker event")
				}
				seen[key] = true
			}
			stop()
			select {
			case <-done:
			case <-deadline.Done():
				t.Fatal("scheduled worker did not stop")
			}
			m, err := scanScheduled(db.QueryRow(ctx, "SELECT "+scheduledColumns+" FROM scheduled_messages WHERE id=$1", id))
			if err != nil || m.State != "sent" || m.MessageID == nil || m.Text != nil {
				t.Fatal("worker did not commit delivered job", err)
			}
			checkEvents(t, *m.MessageID, 1)
			return *m.MessageID
		}
		firstMessage := run(first.ID)
		if queueRow(future.ID) != futureBefore {
			t.Fatal("shutdown changed future job")
		}
		firstBefore := queueRow(first.ID)
		if err := database.MigrateScheduledMessages(ctx, db); err != nil {
			t.Fatal(err)
		}
		if queueRow(first.ID) != firstBefore || queueRow(future.ID) != futureBefore {
			t.Fatal("migration changed worker queue")
		}
		futureMessage := run(future.ID)
		if futureMessage == firstMessage || queueRow(first.ID) != firstBefore {
			t.Fatal("restarted worker duplicated prior message")
		}
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=$1", room).Scan(&count); err != nil || count != 3 {
			t.Fatal("worker restart lost or duplicated messages", count, err)
		}
	})
}
