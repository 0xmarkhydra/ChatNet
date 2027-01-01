package main

import (
	"bufio"
	"context"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/redisx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestRealtimeOutboxIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" || addr[:min(len(addr), 10)] != "127.0.0.1:" {
		t.Fatal("outbox test requires local test_d and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr, DB: 15})
	defer rdb.Close()
	s := &server{db: db, redis: rdb}
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	var ids [2]int64
	defer func() {
		_, _ = db.Exec(context.Background(), "DELETE FROM realtime_outbox WHERE recipients && $1::bigint[]", ids[:])
	}()
	for i := range ids {
		name := "outbox_" + uuid.NewString()[:8]
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		defer rdb.Del(context.Background(), realtimeStreamKey(ids[i]))
	}
	var room int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','outbox fixture',$1) RETURNING id`, ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')`, room, ids[0], ids[1])
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = tx.Exec(ctx, `INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'rolled back')`, room, ids[0]); err != nil {
		t.Fatal(err)
	}
	if err = tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	var message int64
	if err = db.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'committed') RETURNING id`, room, ids[0]).Scan(&message); err != nil {
		t.Fatal(err)
	}
	var event realtimeOutboxEvent
	err = db.QueryRow(ctx, `SELECT id,event_key::text,event_type,conversation_id,message_id,removed_user_id,recipients
		FROM realtime_outbox WHERE message_id=$1`, message).Scan(&event.ID, &event.Key, &event.Type,
		&event.ConversationID, &event.MessageID, &event.RemovedUserID, &event.Recipients)
	if err != nil || event.Type != "message" || len(event.Recipients) != 2 {
		t.Fatalf("missing committed event: %+v %v", event, err)
	}
	var rolledBack int
	if err := db.QueryRow(ctx, `SELECT count(*) FROM realtime_outbox WHERE conversation_id=$1 AND event_type='message'`, room).Scan(&rolledBack); err != nil || rolledBack != 1 {
		t.Fatalf("rolled-back message escaped: %d %v", rolledBack, err)
	}
	// Simulate a crash after Redis accepted the event but before the DB acknowledged it.
	for range 2 {
		if err = s.publishOutboxEvent(ctx, event); err != nil {
			t.Fatal(err)
		}
	}
	for _, id := range ids {
		if n, err := rdb.XLen(ctx, realtimeStreamKey(id)).Result(); err != nil || n != 1 {
			t.Fatalf("stream %d has %d events: %v", id, n, err)
		}
		defer rdb.Del(context.Background(), fmt.Sprintf("%s:outbox:%s", realtimeStreamKey(id), event.Key))
	}
	stream, err := rdb.XRange(ctx, realtimeStreamKey(ids[1]), "-", "+").Result()
	if err != nil || len(stream) != 1 {
		t.Fatalf("missing stream event: %v %v", stream, err)
	}
	payload, ok := stream[0].Values["data"].(string)
	if !ok {
		t.Fatal("invalid stream payload")
	}
	recipient := &authx.Claims{UserID: ids[1]}
	if _, visible := s.renderRealtime(ctx, payload, recipient); !visible {
		t.Fatal("member cannot replay message")
	}
	token, err := authx.Sign("stream-test", ids[1], "viewer", "Viewer")
	if err != nil {
		t.Fatal(err)
	}
	httpServer := httptest.NewServer(authx.Middleware("stream-test", http.HandlerFunc(s.events)))
	defer httpServer.Close()
	firstID := stream[0].ID
	if err := redisx.PublishRealtime(ctx, rdb, ids[1], `{"type":"friend.updated","conversationId":0}`); err != nil {
		t.Fatal(err)
	}
	readFrame := func(after, header, want string) {
		t.Helper()
		request, err := http.NewRequestWithContext(ctx, http.MethodGet, httpServer.URL+"/api/events?after="+after, nil)
		if err != nil {
			t.Fatal(err)
		}
		request.Header.Set("Authorization", "Bearer "+token)
		request.Header.Set("Last-Event-ID", header)
		response, err := httpServer.Client().Do(request)
		if err != nil {
			t.Fatal(err)
		}
		defer response.Body.Close()
		reader := bufio.NewReader(response.Body)
		for {
			line, err := reader.ReadString('\n')
			if err != nil {
				t.Fatal(err)
			}
			if strings.HasPrefix(line, "event: ") {
				if strings.TrimSpace(line) != "event: "+want {
					t.Fatalf("got %q, want %q", line, want)
				}
				return
			}
		}
	}
	readFrame(firstID, "invalid", "update")
	readFrame("invalid", firstID, "resync")
	if _, err = db.Exec(ctx, `UPDATE messages SET text='edited',edited_at=NOW() WHERE id=$1`, message); err != nil {
		t.Fatal(err)
	}
	exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[0], ids[1])
	if _, visible := s.renderRealtime(ctx, payload, recipient); visible {
		t.Fatal("blocked message was replayed")
	}
	exec(`DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2`, room, ids[1])
	if rendered, visible, lookupErr := s.renderRealtimeChecked(ctx, payload, recipient); visible || lookupErr != nil || rendered != "" {
		t.Fatal("confirmed filtering did not stay fail-closed")
	}
	// A separate closed fixture pool models a temporary projection outage.
	unavailable, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	unavailable.Close()
	unavailableServer := &server{db: unavailable}
	if rendered, visible, lookupErr := unavailableServer.renderRealtimeChecked(ctx, payload, recipient); visible || lookupErr == nil || rendered != "" {
		t.Fatal("temporary lookup failure did not stay fail-closed")
	}
	for kind, want := range map[string]int{"message.updated": 1, "privacy.updated": 1, "conversation.updated": 3} {
		var count int
		if err := db.QueryRow(ctx, `SELECT count(*) FROM realtime_outbox WHERE event_type=$1 AND recipients && $2::bigint[]`, kind, ids[:]).Scan(&count); err != nil || count != want {
			t.Fatalf("%s: got %d want %d: %v", kind, count, want, err)
		}
	}
}
