package main

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func assertContactReplayUnacknowledged(t *testing.T, ctx context.Context, s *server, owner, revision int64) {
	t.Helper()
	var w bytes.Buffer
	frame := realtimeFrame{id: "1-0", payload: fmt.Sprintf("{\"type\":\"contact.changed\",\"revision\":%d}", revision)}
	err := writeReplayFrame(&w, frame, func(payload string) (string, bool, error) {
		return s.renderRealtimeChecked(ctx, payload, &authx.Claims{UserID: owner})
	})
	if err == nil || w.Len() != 0 {
		t.Fatal("temporary lookup failure must leave the durable contact frame unacknowledged")
	}
}

func TestContactReplayClosedPool(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	// No connection is opened: this lazy pool is deliberately closed first.
	cfg, err := pgxpool.ParseConfig("postgres://fixture@127.0.0.1:1/test_fixture?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	cfg.MinConns = 0
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	db.Close()
	assertContactReplayUnacknowledged(t, ctx, &server{db: db}, 1, 3)
}

type contactReplayReadFault struct{ mode atomic.Int32 }

func (f *contactReplayReadFault) TraceQueryStart(ctx context.Context, _ *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	head := strings.Contains(d.SQL, "FROM contact_sync_heads") && f.mode.CompareAndSwap(1, 0)
	delta := strings.Contains(d.SQL, "FROM contact_sync_changes") && f.mode.CompareAndSwap(2, 0)
	if head || delta {
		c, cancel := context.WithCancel(ctx)
		cancel()
		return c
	}
	return ctx
}

func (*contactReplayReadFault) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

func TestContactReplayTemporaryReadIntegration(t *testing.T) {
	fault := &contactReplayReadFault{}
	db := newChatVolumeFixturePool(t, fault)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	var users [2]int64
	for i, name := range []string{"contact_replay_owner", "contact_replay_peer"} {
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", users[0], users[1]); err != nil {
		t.Fatal(err)
	}
	var revision int64
	if err := db.QueryRow(ctx, "SELECT revision FROM contact_sync_heads WHERE owner_id=$1", users[0]).Scan(&revision); err != nil || revision < 1 {
		t.Fatal("fixture contact revision unavailable")
	}
	s := &server{db: db}
	assertFrame := func(t *testing.T, requested int64, kind string) {
		t.Helper()
		payload := fmt.Sprintf("{\"type\":\"contact.changed\",\"revision\":%d}", requested)
		rendered, visible, err := s.renderRealtimeChecked(ctx, payload, &authx.Claims{UserID: users[0]})
		var frame struct {
			Type     string
			Revision int64
			Entities json.RawMessage
		}
		if err != nil || !visible || json.Unmarshal([]byte(rendered), &frame) != nil || frame.Type != kind || frame.Revision != revision {
			t.Fatal("unexpected contact replay frame")
		}
		if kind == "contacts.changed" && len(frame.Entities) == 0 {
			t.Fatal("missing current contact delta")
		}
	}
	assertFrame(t, revision, "contacts.changed")
	assertFrame(t, revision-1, "contacts.resync")
	for _, tc := range []struct {
		name string
		mode int32
	}{
		{"head", 1},
		{"delta", 2},
	} {
		t.Run(tc.name, func(t *testing.T) {
			fault.mode.Store(tc.mode)
			assertContactReplayUnacknowledged(t, ctx, s, users[0], revision)
			if fault.mode.Load() != 0 {
				t.Fatal("expected fixture read interruption")
			}
			assertFrame(t, revision, "contacts.changed")
		})
	}
}

// Exercise the actual SSE handler rather than only the projection helper. A
// temporary contact read must not acknowledge that frame or the following one.
func TestContactReplayReconnectHTTPIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" ||
		(!strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it") ||
		!presenceTestLoopbackAddress(addr) {
		t.Fatal("requires loopback disposable PostgreSQL and Redis")
	}
	for _, fallback := range cfg.ConnConfig.Fallbacks {
		if fallback.Host != "127.0.0.1" {
			t.Fatal("nonlocal database fallback")
		}
	}
	fault := &contactReplayReadFault{}
	db := newChatVolumeFixturePool(t, fault)
	ctx, cancel := context.WithTimeout(context.Background(), 25*time.Second)
	defer cancel()

	owner := time.Now().UnixMilli() * 100
	peer := owner + 1
	for _, id := range []int64{owner, peer} {
		name := fmt.Sprintf("replay_http_%d", id)
		if _, err := db.Exec(ctx, "INSERT INTO users(id,email,username,password_hash,display_name) VALUES($1,$2,$3,'!',$3)", id, name+"@example.invalid", name); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')", owner, peer); err != nil {
		t.Fatal(err)
	}
	var revision int64
	if err := db.QueryRow(ctx, "SELECT revision FROM contact_sync_heads WHERE owner_id=$1", owner).Scan(&revision); err != nil || revision < 1 {
		t.Fatal("contact revision unavailable", err)
	}
	sid := uuid.NewString()
	if _, err := db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,session_id,user_id,expires_at) VALUES($1,$2::uuid,$3,NOW()+INTERVAL '1 hour')", sid, sid, owner); err != nil {
		t.Fatal(err)
	}
	const secret = "contact-replay-http-fixture"
	token, err := authx.Sign(secret, owner, "replay", "Replay", sid)
	if err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr, DB: 15, ContextTimeoutEnabled: true})
	t.Cleanup(func() { rdb.Close() })
	key, presence := realtimeStreamKey(owner), presenceKey(owner)
	keys := []string{key, presence, presence + ":streams", presence + ":offlineSince",
		fmt.Sprintf("chatnet:auth:session:active:%d:%s", owner, sid),
		fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", owner, sid)}
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("fixture Redis keys must be absent", err)
	}
	t.Cleanup(func() {
		cleanup, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error("cleanup fixture keys", err)
		}
	})
	s := &server{db: db, redis: rdb}
	finished := make(chan struct{}, 8)
	web := httptest.NewServer(authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		defer func() { finished <- struct{}{} }()
		s.events(w, r)
	})))
	t.Cleanup(web.Close)

	add := func(t *testing.T, data string) string {
		t.Helper()
		id, err := rdb.XAdd(ctx, &redis.XAddArgs{Stream: key, Values: map[string]any{"data": data}}).Result()
		if err != nil {
			t.Fatal(err)
		}
		return id
	}
	connect := func(t *testing.T, cursor string) (*http.Response, *bufio.Reader) {
		t.Helper()
		req, err := http.NewRequestWithContext(ctx, http.MethodGet, web.URL+"/api/events?after="+cursor, nil)
		if err != nil {
			t.Fatal(err)
		}
		req.Header.Set("Authorization", "Bearer "+token)
		resp, err := web.Client().Do(req)
		if err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { resp.Body.Close() })
		if resp.StatusCode != http.StatusOK {
			t.Fatalf("SSE status %d", resp.StatusCode)
		}
		reader := bufio.NewReader(resp.Body)
		for _, want := range []string{": connected\n", "\n"} {
			if line, err := reader.ReadString('\n'); err != nil || line != want {
				t.Fatalf("SSE connected marker: %q %v", line, err)
			}
		}
		return resp, reader
	}
	readFrame := func(t *testing.T, reader *bufio.Reader, id, kind string) map[string]any {
		t.Helper()
		for _, want := range []string{"id: " + id + "\n", "event: update\n"} {
			if line, err := reader.ReadString('\n'); err != nil || line != want {
				t.Fatalf("unexpected replay line: %q %v", line, err)
			}
		}
		line, err := reader.ReadString('\n')
		var data map[string]any
		if err != nil || !strings.HasPrefix(line, "data: ") || json.Unmarshal([]byte(strings.TrimPrefix(line, "data: ")), &data) != nil || data["type"] != kind {
			t.Fatal("unexpected replay payload", err)
		}
		if line, err := reader.ReadString('\n'); err != nil || line != "\n" {
			t.Fatal("incomplete replay frame", err)
		}
		return data
	}
	waitClosed := func(t *testing.T) {
		t.Helper()
		select {
		case <-finished:
		case <-ctx.Done():
			t.Fatal("SSE handler did not finish", ctx.Err())
		}
	}
	cursor := add(t, `{"type":"friend.updated"}`)
	for _, tc := range []struct {
		name string
		mode int32
	}{{"head", 1}, {"delta", 2}} {
		t.Run(tc.name, func(t *testing.T) {
			contactID := add(t, fmt.Sprintf(`{"type":"contact.changed","revision":%d}`, revision))
			trailingID := add(t, `{"type":"privacy.updated"}`)
			fault.mode.Store(tc.mode)
			failed, reader := connect(t, cursor)
			rest, err := io.ReadAll(reader)
			failed.Body.Close()
			if err != nil || ctx.Err() != nil || len(rest) != 0 || fault.mode.Load() != 0 {
				t.Fatalf("temporary read did not close unacknowledged: bytes=%d fault=%d err=%v", len(rest), fault.mode.Load(), err)
			}
			waitClosed(t)
			recovered, reader := connect(t, cursor)
			data := readFrame(t, reader, contactID, "contacts.changed")
			if data["revision"] != float64(revision) || data["entities"] == nil {
				t.Fatal("missing recovered contact revision")
			}
			readFrame(t, reader, trailingID, "privacy.updated")
			recovered.Body.Close()
			// Wait for the prior reader and presence cleanup before arming another fault.
			waitClosed(t)
			cursor = trailingID
		})
	}
	nextID := add(t, `{"type":"friend.updated"}`)
	last, reader := connect(t, cursor)
	readFrame(t, reader, nextID, "friend.updated")
	last.Body.Close()
	waitClosed(t)

	// A cursor that has left the retained stream cannot be replayed safely.
	// The real HTTP endpoint must send one resync at the current head and
	// then deliver only events after that head.
	t.Run("trimmed cursor", func(t *testing.T) {
		if n, err := rdb.XDel(ctx, key, cursor).Result(); err != nil || n != 1 {
			t.Fatal("could not remove the owned fixture cursor", err)
		}
		reset, reader := connect(t, cursor)
		for _, want := range []string{"id: " + nextID + "\n", "event: resync\n", "data: {\"scope\":\"all\"}\n", "\n"} {
			if line, err := reader.ReadString('\n'); err != nil || line != want {
				t.Fatalf("unexpected resync line: %q %v", line, err)
			}
		}
		afterReset := add(t, `{"type":"privacy.updated"}`)
		readFrame(t, reader, afterReset, "privacy.updated")
		reset.Body.Close()
		waitClosed(t)
	})
}
