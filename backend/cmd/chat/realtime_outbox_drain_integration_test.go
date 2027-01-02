package main

import (
	"context"
	"encoding/binary"
	"encoding/json"
	"errors"
	"net"
	"os"
	"slices"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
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
	if got := s.outboxDrain.snapshot(); got.committed != 2 || got.lockBusy != 1 || got.empty != 1 || got.failed != 0 || got.lastCommittedAgeMS < 0 {
		t.Fatalf("unexpected successful worker metrics: %+v", got)
	}
	if got := failed.outboxDrain.snapshot(); got.failed != 1 || got.committed != 0 {
		t.Fatalf("unexpected failed worker metrics: %+v", got)
	}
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

type outboxCommitFault struct {
	armed  atomic.Bool
	cancel context.CancelFunc
	failed chan struct{}
}

func (*outboxCommitFault) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	return ctx
}

func (f *outboxCommitFault) TraceQueryEnd(_ context.Context, _ *pgx.Conn, data pgx.TraceQueryEndData) {
	var err *pgconn.PgError
	// The fixture raises only at deferred commit. Cancel the worker after
	// PostgreSQL has confirmed rollback, before another drain starts.
	if errors.As(data.Err, &err) && err.Code == "P0001" && f.armed.CompareAndSwap(true, false) {
		f.cancel()
		close(f.failed)
	}
}

func TestRealtimeOutboxWorkerRestartAfterCommitFailureIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" || !presenceTestLoopbackAddress(addr) {
		t.Fatal("requires local disposable test_d and Redis")
	}
	for _, fallback := range cfg.ConnConfig.Fallbacks {
		if fallback.Host != "127.0.0.1" {
			t.Fatal("nonlocal database fallback")
		}
	}
	fault := &outboxCommitFault{failed: make(chan struct{})}
	db := newChatVolumeFixturePool(t, fault)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	rdb := redis.NewClient(&redis.Options{Addr: addr, DB: 15, ContextTimeoutEnabled: true})
	t.Cleanup(func() { rdb.Close() })
	randomID := uuid.New()
	userID := int64(binary.BigEndian.Uint64(randomID[:8])&((1<<52)-1)) + (1 << 52)
	streamKey := realtimeStreamKey(userID)
	firstKey, secondKey := uuid.NewString(), uuid.NewString()
	markers := []string{streamKey + ":outbox:" + firstKey, streamKey + ":outbox:" + secondKey}
	keys := append([]string{streamKey}, markers...)
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("fixture Redis keys must be absent", err)
	}
	t.Cleanup(func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error("cleanup fixture keys", err)
		}
	})
	if _, err := db.Exec(ctx, `INSERT INTO realtime_outbox(id,event_key,event_type,recipients)
		VALUES(1,$1,'friend.updated',$3),(2,$2,'privacy.updated',$3)`, firstKey, secondKey, []int64{userID}); err != nil {
		t.Fatal(err)
	}
	// Fail the database acknowledgement at COMMIT, after Redis accepted the
	// event. These objects exist only in the owned, disposable fixture schema.
	if _, err := db.Exec(ctx, `CREATE FUNCTION fixture_outbox_commit_failure() RETURNS trigger LANGUAGE plpgsql AS $f$
		BEGIN RAISE EXCEPTION 'fixture outbox acknowledgement failure'; END $f$;
		CREATE CONSTRAINT TRIGGER fixture_outbox_commit_failure AFTER DELETE ON realtime_outbox
		DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION fixture_outbox_commit_failure()`); err != nil {
		t.Fatal(err)
	}
	workerCtx, stopWorker := context.WithCancel(ctx)
	defer stopWorker()
	fault.cancel = stopWorker
	fault.armed.Store(true)
	firstDone := make(chan struct{})
	go func() {
		defer close(firstDone)
		(&server{db: db, redis: rdb}).runRealtimeOutbox(workerCtx)
	}()
	select {
	case <-fault.failed:
	case <-ctx.Done():
		t.Fatal("fixture did not observe commit failure", ctx.Err())
	}
	select {
	case <-firstDone:
	case <-ctx.Done():
		t.Fatal("cancelled outbox worker did not stop", ctx.Err())
	}
	var pending []int64
	if err := db.QueryRow(ctx, "SELECT array_agg(id ORDER BY id) FROM realtime_outbox").Scan(&pending); err != nil || !slices.Equal(pending, []int64{1, 2}) {
		t.Fatal("failed commit must retain both pending rows", err)
	}
	before, err := rdb.XRange(ctx, streamKey, "-", "+").Result()
	if err != nil || len(before) != 1 {
		t.Fatal("first publication must survive failed acknowledgement", err)
	}
	if id, err := rdb.Get(ctx, markers[0]).Result(); err != nil || id != before[0].ID {
		t.Fatal("first publication marker mismatch", err)
	}
	if n, err := rdb.Exists(ctx, markers[1]).Result(); err != nil || n != 0 {
		t.Fatal("later event must remain unpublished", err)
	}
	if _, err := db.Exec(ctx, "DROP TRIGGER fixture_outbox_commit_failure ON realtime_outbox; DROP FUNCTION fixture_outbox_commit_failure()"); err != nil {
		t.Fatal(err)
	}

	recoveredCtx, stopRecovered := context.WithCancel(ctx)
	defer stopRecovered()
	recoveredDone := make(chan struct{})
	go func() {
		defer close(recoveredDone)
		(&server{db: db, redis: rdb}).runRealtimeOutbox(recoveredCtx)
	}()
	ticker := time.NewTicker(20 * time.Millisecond)
	defer ticker.Stop()
	for {
		var n int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM realtime_outbox").Scan(&n); err != nil {
			t.Fatal(err)
		}
		if n == 0 {
			break
		}
		select {
		case <-ticker.C:
		case <-ctx.Done():
			t.Fatal("restarted worker did not drain queue", ctx.Err())
		}
	}
	stopRecovered()
	select {
	case <-recoveredDone:
	case <-ctx.Done():
		t.Fatal("restarted worker did not stop", ctx.Err())
	}
	rows, err := rdb.XRange(ctx, streamKey, "-", "+").Result()
	if err != nil || len(rows) != 2 || rows[0].ID != before[0].ID {
		t.Fatal("recovery must retain the first stream ID and append exactly one later event", err)
	}
	ids, err := rdb.MGet(ctx, markers...).Result()
	if err != nil || len(ids) != 2 || ids[0] != rows[0].ID || ids[1] != rows[1].ID {
		t.Fatal("ordered recovery marker mismatch", err)
	}
	for i, want := range []string{"friend.updated", "privacy.updated"} {
		raw, ok := rows[i].Values["data"].(string)
		var payload struct {
			Type string `json:"type"`
		}
		if !ok || json.Unmarshal([]byte(raw), &payload) != nil || payload.Type != want {
			t.Fatal("recovered payload order mismatch")
		}
	}
}

// A malformed synthetic head must preserve both recipient streams and later
// queue rows. Repair is explicit in this fixture, never an automatic skip.
func TestRealtimeOutboxInvalidRevisionRetainsQueueIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	host, _, addrErr := net.SplitHostPort(addr)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Database != "test_d" || addrErr != nil || host != "127.0.0.1" {
		t.Fatal("isolated test_d PostgreSQL and Redis required")
	}
	db := newChatVolumeFixturePool(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	rdb := redis.NewClient(&redis.Options{Addr: addr, DB: 15})
	defer rdb.Close()
	random := uuid.New()
	a := int64(binary.BigEndian.Uint64(random[:8])&((1<<51)-1)) + (1 << 51)
	b := a + 1
	ka, kb := realtimeStreamKey(a), realtimeStreamKey(b)
	poisonKey, laterKey := uuid.NewString(), uuid.NewString()
	keys := []string{ka, kb, ka + ":outbox:" + poisonKey, kb + ":outbox:" + poisonKey, ka + ":outbox:" + laterKey, kb + ":outbox:" + laterKey}
	if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("fixture keys occupied")
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
		}
	}()
	invalid, err := json.Marshal([]map[string]int64{{"ownerId": a, "revision": 1}})
	if err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, `INSERT INTO realtime_outbox(id,event_key,event_type,recipients,contact_changes,created_at) VALUES(1,$1,'contact.changed',$3,$4::jsonb,now()-interval '90 seconds'),(2,$2,'friend.updated',$3,NULL,now()-interval '5 seconds')`, poisonKey, laterKey, []int64{a, b}, string(invalid)); err != nil {
		t.Fatal(err)
	}
	assertQueue := func(want ...int64) {
		t.Helper()
		var got []int64
		if err := db.QueryRow(ctx, "SELECT COALESCE(array_agg(id ORDER BY id),ARRAY[]::bigint[]) FROM realtime_outbox").Scan(&got); err != nil || !slices.Equal(got, want) {
			t.Fatalf("queue=%v want=%v err=%v", got, want, err)
		}
	}
	s := &server{db: db, redis: rdb}
	for range 2 {
		drained, err := s.drainRealtimeOutbox(ctx)
		if drained || !errors.Is(err, errOutboxMissingContactRevision) {
			t.Fatalf("malformed head result=%t err=%v", drained, err)
		}
		assertQueue(1, 2)
		if n, err := rdb.Exists(ctx, keys...).Result(); err != nil || n != 0 {
			t.Fatal("partial delivery or dedup key escaped invalid head")
		}
	}
	failedSample := s.outboxDrain.snapshot()
	if got := failedSample; got.failed != 2 || got.committed != 0 || got.selectedFailures != 2 || got.lastFailedHeadAgeMS < 89000 || got.lastCommittedAgeMS != 0 {
		t.Fatalf("unexpected invalid-head metrics: %+v", got)
	}
	repaired, err := json.Marshal([]map[string]int64{{"ownerId": a, "revision": 1}, {"ownerId": b, "revision": 2}})
	if err != nil {
		t.Fatal(err)
	}
	// Only this disposable row is corrected to prove ordered recovery.
	if tag, err := db.Exec(ctx, "UPDATE realtime_outbox SET contact_changes=$1::jsonb WHERE id=1 AND event_key=$2", string(repaired), poisonKey); err != nil || tag.RowsAffected() != 1 {
		t.Fatal("fixture repair failed")
	}
	if drained, err := s.drainRealtimeOutbox(ctx); !drained || err != nil {
		t.Fatalf("repaired drain=%t err=%v", drained, err)
	}
	assertQueue(2)
	if drained, err := s.drainRealtimeOutbox(ctx); !drained || err != nil {
		t.Fatalf("later drain=%t err=%v", drained, err)
	}
	assertQueue()
	for _, tc := range []struct {
		key      string
		revision string
	}{{ka, `{"revision":1,"type":"contact.changed"}`}, {kb, `{"revision":2,"type":"contact.changed"}`}} {
		rows, err := rdb.XRange(ctx, tc.key, "-", "+").Result()
		if err != nil || len(rows) != 2 {
			t.Fatalf("unexpected recovered stream rows=%d err=%v", len(rows), err)
		}
		if rows[0].Values["data"] != tc.revision || rows[1].Values["data"] != `{"conversationId":0,"type":"friend.updated"}` {
			t.Fatal("recovered stream order or recipient revision differs")
		}
	}
	if got := s.outboxDrain.snapshot(); got.failed != 2 || got.committed != 2 || got.selectedFailures != failedSample.selectedFailures || got.lastFailedHeadAgeMS != failedSample.lastFailedHeadAgeMS || got.lastCommittedAgeMS >= got.lastFailedHeadAgeMS {
		t.Fatalf("unexpected recovered worker metrics: %+v", got)
	}
	t.Logf("failed head sampled count=%d age_ms=%d; preserved after ordered recovery", failedSample.selectedFailures, failedSample.lastFailedHeadAgeMS)
	t.Log("invalid head retained; no partial Redis data; fixture repair restored ordered delivery")
}
