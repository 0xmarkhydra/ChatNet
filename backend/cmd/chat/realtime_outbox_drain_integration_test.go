package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"net"
	"os"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestRealtimeOutboxDrainRecoveryIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	host, _, redisAddrErr := net.SplitHostPort(addr)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" || redisAddrErr != nil || host != "127.0.0.1" {
		t.Fatal("outbox drain test requires local disposable test_d and Redis")
	}
	// Reuse the migrated, schema-isolated PostgreSQL fixture. Its worker pool
	// cannot see the shared queue; Redis keys are isolated separately below.
	db := newChatVolumeFixturePool(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()

	rdb := redis.NewClient(&redis.Options{Addr: addr, DB: 15})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	// A random synthetic ID and unique event keys keep existing Redis data untouched.
	randomID := uuid.New()
	userID := int64(binary.BigEndian.Uint64(randomID[:8])&((1<<52)-1)) + (1 << 52)
	streamKey := realtimeStreamKey(userID)
	firstKey, secondKey := uuid.NewString(), uuid.NewString()
	keys := []string{streamKey, streamKey + ":outbox:" + firstKey, streamKey + ":outbox:" + secondKey}
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatalf("synthetic Redis scope unavailable: keys=%d, err=%v", n, err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
		}
	}()
	// Insert in reverse physical order: the worker must honor the queue IDs.
	if _, err := db.Exec(ctx, `INSERT INTO realtime_outbox
		(id,event_key,event_type,conversation_id,message_id,removed_user_id,recipients,created_at)
		VALUES (2,$1,'privacy.updated',0,0,0,$3,now()),(1,$2,'friend.updated',0,0,0,$3,now())`,
		secondKey, firstKey, []int64{userID}); err != nil {
		t.Fatal(err)
	}
	assertQueue := func(want ...int64) {
		t.Helper()
		var got []int64
		if err := db.QueryRow(ctx, "SELECT COALESCE(array_agg(id ORDER BY id),ARRAY[]::bigint[]) FROM realtime_outbox").Scan(&got); err != nil || !slices.Equal(got, want) {
			t.Fatalf("queue=%v, want %v: %v", got, want, err)
		}
	}
	assertStream := func(want ...string) {
		t.Helper()
		rows, err := rdb.XRange(ctx, streamKey, "-", "+").Result()
		if err != nil {
			t.Fatal(err)
		}
		got := make([]string, 0, len(rows))
		for _, row := range rows {
			var payload struct {
				Type string `json:"type"`
			}
			data, ok := row.Values["data"].(string)
			if !ok || json.Unmarshal([]byte(data), &payload) != nil {
				t.Fatal("invalid synthetic stream payload")
			}
			got = append(got, payload.Type)
		}
		if !slices.Equal(got, want) {
			t.Fatalf("stream=%v, want %v", got, want)
		}
	}
	s := &server{db: db, redis: rdb}
	assertQueue(1, 2)
	assertStream()

	// Another worker owns the publisher lock: no row or stream changes.
	tx, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())
	var locked bool
	if err := tx.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock(hashtextextended('chatnet:realtime-outbox',0))").Scan(&locked); err != nil || !locked {
		t.Fatalf("fixture publisher lock unavailable: %v", err)
	}
	if drained, err := s.drainRealtimeOutbox(ctx); err != nil || drained {
		t.Fatalf("contended drain=%v, err=%v", drained, err)
	}
	assertQueue(1, 2)
	assertStream()
	if err := tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}

	// Model temporary publisher unavailability without touching Redis itself.
	unavailable := redis.NewClient(&redis.Options{Addr: addr, DB: 15})
	if err := unavailable.Close(); err != nil {
		t.Fatal(err)
	}
	failed := &server{db: db, redis: unavailable}
	if drained, err := failed.drainRealtimeOutbox(ctx); err == nil || drained {
		t.Fatalf("failed drain=%v, err=%v", drained, err)
	}
	assertQueue(1, 2)
	assertStream()

	// Simulate publish succeeded but database acknowledgment was interrupted.
	if err := s.publishOutboxEvent(ctx, realtimeOutboxEvent{
		ID: 1, Key: firstKey, Type: "friend.updated", Recipients: []int64{userID},
	}); err != nil {
		t.Fatal(err)
	}
	assertQueue(1, 2)
	assertStream("friend.updated")
	if drained, err := s.drainRealtimeOutbox(ctx); err != nil || !drained {
		t.Fatalf("first recovered drain=%v, err=%v", drained, err)
	}
	assertQueue(2)
	assertStream("friend.updated")
	if drained, err := s.drainRealtimeOutbox(ctx); err != nil || !drained {
		t.Fatalf("second recovered drain=%v, err=%v", drained, err)
	}
	assertQueue()
	assertStream("friend.updated", "privacy.updated")
	if drained, err := s.drainRealtimeOutbox(ctx); err != nil || drained {
		t.Fatalf("empty drain=%v, err=%v", drained, err)
	}
	assertQueue()
	assertStream("friend.updated", "privacy.updated")
	// Rows from concurrent transactions become drainable only after commit.
	// Characterize the existing visible-ID ordering without changing it:
	// an earlier allocated ID may commit after a later ID has been drained.
	earlyKey, laterKey := uuid.NewString(), uuid.NewString()
	nextKeys := []string{streamKey + ":outbox:" + earlyKey, streamKey + ":outbox:" + laterKey}
	if n, err := rdb.Exists(ctx, nextKeys...).Result(); err != nil || n != 0 {
		t.Fatal("synthetic event scope unavailable")
	}
	keys = append(keys, nextKeys...)
	early, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer early.Rollback(context.Background())
	later, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer later.Rollback(context.Background())
	const insert = "INSERT INTO realtime_outbox(id,event_key,event_type,recipients) VALUES($1,$2,$3,$4)"
	if _, err = early.Exec(ctx, insert, 3, earlyKey, "friend.updated", []int64{userID}); err != nil {
		t.Fatal(err)
	}
	if _, err = later.Exec(ctx, insert, 4, laterKey, "privacy.updated", []int64{userID}); err != nil {
		t.Fatal(err)
	}
	assertQueue()
	if drained, err := s.drainRealtimeOutbox(ctx); drained || err != nil {
		t.Fatalf("uncommitted rows became drainable: %v, %v", drained, err)
	}
	assertStream("friend.updated", "privacy.updated")
	if err = later.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	assertQueue(4)
	if drained, err := s.drainRealtimeOutbox(ctx); !drained || err != nil {
		t.Fatalf("later committed row was not drained: %v, %v", drained, err)
	}
	assertQueue()
	assertStream("friend.updated", "privacy.updated", "privacy.updated")
	if err = early.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	assertQueue(3)
	if drained, err := s.drainRealtimeOutbox(ctx); !drained || err != nil {
		t.Fatalf("earlier ID committed later was not drained: %v, %v", drained, err)
	}
	assertQueue()
	assertStream("friend.updated", "privacy.updated", "privacy.updated", "friend.updated")
	// A bounded backlog sample measures the current sequential drain without
	// touching the shared queue. Marker IDs prove exact correspondence.
	const backlog = 100
	eventKeys := make([]string, backlog)
	markerKeys := make([]string, backlog)
	for i := range eventKeys {
		eventKeys[i] = uuid.NewString()
		markerKeys[i] = streamKey + ":outbox:" + eventKeys[i]
	}
	if n, err := rdb.Exists(ctx, markerKeys...).Result(); err != nil || n != 0 {
		t.Fatal("synthetic backlog marker scope unavailable")
	}
	keys = append(keys, markerKeys...)
	if _, err = db.Exec(ctx, "INSERT INTO realtime_outbox(id,event_key,event_type,recipients) SELECT 1000+ord,event_key::uuid,'friend.updated',$2::bigint[] FROM unnest($1::text[]) WITH ORDINALITY k(event_key,ord)", eventKeys, []int64{userID}); err != nil {
		t.Fatal(err)
	}
	latencies := make([]time.Duration, backlog)
	var beforeCount int
	var oldestAgeMS float64
	if err = db.QueryRow(ctx, "SELECT count(*),EXTRACT(EPOCH FROM clock_timestamp()-min(created_at))::double precision*1000 FROM realtime_outbox").Scan(&beforeCount, &oldestAgeMS); err != nil || beforeCount != backlog {
		t.Fatalf("backlog seed count=%d, err=%v", beforeCount, err)
	}
	start := time.Now()
	for i := range latencies {
		begin := time.Now()
		drained, err := s.drainRealtimeOutbox(ctx)
		latencies[i] = time.Since(begin)
		if !drained || err != nil {
			t.Fatalf("backlog drain %d: drained=%v err=%v", i, drained, err)
		}
	}
	elapsed := time.Since(start)
	assertQueue()
	rows, err := rdb.XRange(ctx, streamKey, "-", "+").Result()
	if err != nil || len(rows) != backlog+4 {
		t.Fatalf("backlog stream count=%d err=%v", len(rows), err)
	}
	ids, err := rdb.MGet(ctx, markerKeys...).Result()
	if err != nil || len(ids) != backlog {
		t.Fatal("backlog markers unavailable", err)
	}
	for i, id := range ids {
		if id != rows[i+4].ID {
			t.Fatalf("backlog marker %d does not correspond to stream order", i)
		}
	}
	if drained, err := s.drainRealtimeOutbox(ctx); drained || err != nil {
		t.Fatalf("drained empty backlog: %v, %v", drained, err)
	}
	slices.Sort(latencies)
	t.Logf("backlog=%d initial_oldest_row_age_ms=%.2f drain_elapsed=%s rate_per_second=%.2f p50=%s p95=%s p99=%s",
		backlog, oldestAgeMS, elapsed, backlog/elapsed.Seconds(), latencies[49], latencies[94], latencies[98])
}
