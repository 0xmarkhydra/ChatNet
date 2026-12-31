package main

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"slices"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgtype"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/livekit/protocol/livekit"
	"github.com/redis/go-redis/v9"
	"google.golang.org/protobuf/encoding/protowire"
	"google.golang.org/protobuf/proto"
)

type revocationLifecycleFixture struct {
	ctx           context.Context
	db            *pgxpool.Pool
	store         postgresRevocationStore
	actor, target int64
	jobs          []int64
}

func newRevocationLifecycleFixture(t testing.TB) *revocationLifecycleFixture {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires disposable test database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	t.Cleanup(cancel)
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	f := &revocationLifecycleFixture{ctx: ctx, db: db, store: postgresRevocationStore{db: db}, actor: time.Now().UnixNano()}
	f.target = f.actor + 1
	t.Cleanup(func() {
		c, done := context.WithTimeout(context.Background(), 10*time.Second)
		defer done()
		if len(f.jobs) > 0 {
			if _, err := db.Exec(c, "DELETE FROM call_revocations WHERE id=ANY($1::bigint[])", f.jobs); err != nil {
				t.Error(err)
			}
		}
	})
	return f
}
func (f *revocationLifecycleFixture) exec(t testing.TB, q string, args ...any) {
	t.Helper()
	if _, err := f.db.Exec(f.ctx, q, args...); err != nil {
		t.Fatal(err)
	}
}
func (f *revocationLifecycleFixture) seed(t testing.TB, at time.Time, locked, processed, dead *time.Time, attempts int, window *time.Time, last *string) int64 {
	t.Helper()
	var id int64
	err := f.db.QueryRow(f.ctx, `INSERT INTO call_revocations(reason,actor_user_id,target_user_id,available_at,locked_until,processed_at,dead_lettered_at,attempts,revocation_window_started_at,last_error)
VALUES('block',$1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`, f.actor, f.target, at, locked, processed, dead, attempts, window, last).Scan(&id)
	if err != nil {
		t.Fatal(err)
	}
	f.jobs = append(f.jobs, id)
	return id
}

type revocationLifecycleState struct {
	Available                       time.Time
	Locked, Processed, Dead, Window *time.Time
	Attempts                        int
	Error                           *string
}

func (f *revocationLifecycleFixture) state(t testing.TB, id int64) revocationLifecycleState {
	t.Helper()
	var v revocationLifecycleState
	if err := f.db.QueryRow(f.ctx, "SELECT available_at,locked_until,processed_at,dead_lettered_at,revocation_window_started_at,attempts,last_error FROM call_revocations WHERE id=$1", id).Scan(&v.Available, &v.Locked, &v.Processed, &v.Dead, &v.Window, &v.Attempts, &v.Error); err != nil {
		t.Fatal(err)
	}
	return v
}
func (f *revocationLifecycleFixture) claim(t testing.TB, n int, want ...int64) []callRevocation {
	t.Helper()
	jobs, err := f.store.claim(f.ctx, n)
	if err != nil {
		t.Fatal(err)
	}
	got := make([]int64, len(jobs))
	for i, j := range jobs {
		got[i] = j.ID
	}
	if !slices.Equal(got, want) {
		t.Fatalf("claimed=%v want=%v", got, want)
	}
	return jobs
}

func TestPostgresRevocationQueueLifecycleIntegration(t *testing.T) {
	f := newRevocationLifecycleFixture(t)
	base := time.Date(1900, 1, 1, 0, 0, 0, 0, time.UTC)
	now := time.Now().UTC().Truncate(time.Microsecond)
	future := now.Add(time.Hour)
	errorCode := "fixture_error"
	depth, oldest, err := f.store.queueStats(f.ctx)
	if err != nil {
		t.Fatal(err)
	}
	// Insert deliberately out of priority order. Only the oldest ready jobs are claimable.
	newest := f.seed(t, base.Add(3*time.Second), nil, nil, nil, 0, nil, nil)
	old := f.seed(t, base, nil, nil, nil, 2, &now, &errorCode)
	middle := f.seed(t, base.Add(time.Second), nil, nil, nil, 4, &now, &errorCode)
	locked := f.seed(t, base.Add(-time.Second), &future, nil, nil, 0, nil, nil)
	delayed := f.seed(t, future, nil, nil, nil, 0, nil, nil)
	processed := f.seed(t, base.Add(-2*time.Second), nil, &now, nil, 0, nil, nil)
	dead := f.seed(t, base.Add(-3*time.Second), nil, nil, &now, 0, nil, nil)
	wantOldest := base.Add(-time.Second)
	if depth > 0 && oldest.Before(wantOldest) {
		wantOldest = oldest
	}
	n, at, err := f.store.queueStats(f.ctx)
	if err != nil || n != depth+5 || !at.Equal(wantOldest) {
		t.Fatalf("queue stats depth=%d oldest=%v err=%v", n, at, err)
	}
	jobs := f.claim(t, 2, old, middle)
	for _, j := range jobs {
		state := f.state(t, j.ID)
		if state.Locked == nil || state.Locked.Before(now.Add(9*time.Minute)) || state.Locked.After(time.Now().Add(11*time.Minute)) {
			t.Fatal("invalid claim lease")
		}
	}
	retryAt := now.Add(20 * time.Minute)
	if err = f.store.retry(f.ctx, jobs[0], retryAt, "retry_fixture"); err != nil {
		t.Fatal(err)
	}
	v := f.state(t, old)
	if v.Locked != nil || v.Window != nil || v.Processed != nil || v.Dead != nil || v.Attempts != 3 || v.Error == nil || *v.Error != "retry_fixture" || !v.Available.Equal(retryAt) {
		t.Fatalf("retry state %+v", v)
	}
	deferAt := now.Add(15 * time.Minute)
	if err = f.store.deferUntil(f.ctx, jobs[1], deferAt, now); err != nil {
		t.Fatal(err)
	}
	v = f.state(t, middle)
	if v.Locked != nil || v.Window == nil || !v.Window.Equal(now) || v.Error != nil || v.Attempts != 4 || !v.Available.Equal(deferAt) {
		t.Fatalf("defer state %+v", v)
	}
	finishJob := f.claim(t, 1, newest)[0]
	if err = f.store.complete(f.ctx, finishJob); err != nil {
		t.Fatal(err)
	}
	v = f.state(t, newest)
	if v.Processed == nil || v.Locked != nil || v.Error != nil {
		t.Fatal("complete did not clear claim")
	}
	terminal := f.state(t, newest)
	if err = f.store.retry(f.ctx, finishJob, retryAt, "ignored"); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(terminal, f.state(t, newest)) {
		t.Fatal("retry modified terminal job")
	}
	// Simulate expiration of a lock without waiting ten minutes.
	f.exec(t, "UPDATE call_revocations SET locked_until=$2 WHERE id=$1", locked, now.Add(-time.Second))
	deadJob := f.claim(t, 1, locked)[0]
	if err = f.store.deadLetter(f.ctx, deadJob, "fixture_dead"); err != nil {
		t.Fatal(err)
	}
	v = f.state(t, locked)
	if v.Dead == nil || v.Processed != nil || v.Locked != nil || v.Attempts != 1 || v.Error == nil || *v.Error != "fixture_dead" {
		t.Fatalf("dead-letter state %+v", v)
	}
	terminal = f.state(t, locked)
	if err = f.store.complete(f.ctx, deadJob); err != nil {
		t.Fatal(err)
	}
	if !reflect.DeepEqual(terminal, f.state(t, locked)) {
		t.Fatal("complete modified dead-lettered job")
	}
	for _, id := range []int64{delayed, processed, dead} {
		v := f.state(t, id)
		if id == delayed && (!v.Available.Equal(future) || v.Locked != nil || v.Processed != nil || v.Dead != nil) {
			t.Fatal("future job altered")
		}
		if id == processed && (v.Processed == nil || !v.Processed.Equal(now)) {
			t.Fatal("processed fixture altered")
		}
		if id == dead && (v.Dead == nil || !v.Dead.Equal(now)) {
			t.Fatal("dead fixture altered")
		}
	}
	n, _, err = f.store.queueStats(f.ctx)
	if err != nil || n != depth+3 {
		t.Fatalf("queue terminal stats=%d expected=%d err=%v", n, depth+3, err)
	}
}

func TestPostgresRevocationConcurrentClaimsIntegration(t *testing.T) {
	f := newRevocationLifecycleFixture(t)
	base := time.Date(1900, 1, 2, 0, 0, 0, 0, time.UTC)
	want := map[int64]bool{}
	for i := range 48 {
		want[f.seed(t, base.Add(time.Duration(i)*time.Second), nil, nil, nil, 0, nil, nil)] = true
	}
	start := make(chan struct{})
	type result struct {
		jobs []callRevocation
		err  error
	}
	out := make(chan result, 4)
	for range 4 {
		go func() { <-start; j, err := f.store.claim(f.ctx, 12); out <- result{j, err} }()
	}
	close(start)
	seen := map[int64]bool{}
	for range 4 {
		res := <-out
		if res.err != nil || len(res.jobs) != 12 {
			t.Errorf("batch count=%d err=%v", len(res.jobs), res.err)
		}
		for _, job := range res.jobs {
			if !want[job.ID] || seen[job.ID] {
				t.Errorf("unexpected/duplicate claim %d", job.ID)
			}
			seen[job.ID] = true
		}
	}
	if len(seen) != 48 {
		t.Fatalf("claimed %d unique jobs", len(seen))
	}
	for id := range want {
		v := f.state(t, id)
		if v.Locked == nil || v.Processed != nil || v.Dead != nil {
			t.Fatal("claim did not lock job")
		}
	}
}

func TestPostgresRevocationStaleWorkerIntegration(t *testing.T) {
	f := newRevocationLifecycleFixture(t)
	future := time.Now().UTC().Add(time.Hour).Truncate(time.Microsecond)
	for _, tc := range []struct {
		name   string
		mutate func(callRevocation) error
	}{
		{"complete", func(job callRevocation) error { return f.store.complete(f.ctx, job) }},
		{"retry", func(job callRevocation) error { return f.store.retry(f.ctx, job, future, "stale_fixture") }},
		{"dead_letter", func(job callRevocation) error { return f.store.deadLetter(f.ctx, job, "stale_fixture") }},
		{"defer", func(job callRevocation) error {
			return f.store.deferUntil(f.ctx, job, future, future.Add(-time.Minute))
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			id := f.seed(t, time.Date(1900, 1, 3, 0, 0, 0, 0, time.UTC), nil, nil, nil, 0, nil, nil)
			old := f.claim(t, 1, id)[0]
			first := f.state(t, id)
			if first.Locked == nil || !first.Locked.Equal(old.LockedUntil) {
				t.Fatal("first lease missing")
			}
			f.exec(t, "UPDATE call_revocations SET locked_until=NOW()-INTERVAL '1 second' WHERE id=$1", id)
			current := f.claim(t, 1, id)[0]
			newState := f.state(t, id)
			if newState.Locked == nil || !newState.Locked.Equal(current.LockedUntil) || old.LockedUntil.Equal(current.LockedUntil) {
				t.Fatal("new lease missing or unchanged")
			}
			if err := tc.mutate(old); err != nil {
				t.Fatal(err)
			}
			if !reflect.DeepEqual(newState, f.state(t, id)) {
				t.Fatal("stale worker modified the new worker's claim")
			}
			if err := f.store.complete(f.ctx, current); err != nil {
				t.Fatal(err)
			}
			if state := f.state(t, id); state.Processed == nil || state.Locked != nil {
				t.Fatal("current worker could not complete")
			}
		})
	}
}

func TestPostgresRevocationWorkerCompletesClaimedBatchIntegration(t *testing.T) {
	f := newRevocationLifecycleFixture(t)
	at := time.Date(1900, 1, 4, 0, 0, 0, 0, time.UTC)
	for i := range callRevocationBatchSize {
		f.seed(t, at.Add(time.Duration(i)*time.Second), nil, nil, nil, 0, nil, nil)
	}
	// The synthetic IDs have no calls. Exercise the real worker and store without media/provider access.
	s := &server{db: f.db}
	s.processPendingCallRevocation(f.ctx)
	for _, id := range f.jobs {
		v := f.state(t, id)
		if v.Processed == nil || v.Locked != nil || v.Attempts != 0 || v.Dead != nil {
			t.Fatalf("worker failed to complete its claim: %d", id)
		}
	}
	c, cancel := context.WithCancel(f.ctx)
	cancel()
	if _, _, err := f.store.queueStats(c); err == nil {
		t.Fatal("canceled stats should fail")
	}
	if _, err := f.store.claim(c, 1); err == nil {
		t.Fatal("canceled claim should fail")
	}
}

func TestPostgresRevocationEnqueueLifecycleIntegration(t *testing.T) {
	f := newRevocationLifecycleFixture(t)
	var ids [2]int64
	name := "queue_fixture_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:12]
	for i := range ids {
		u := fmt.Sprintf("%s_%d", name, i)
		if err := f.db.QueryRow(f.ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", u+"@example.invalid", u).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	var conv int64
	if err := f.db.QueryRow(f.ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','queue fixture',$1) RETURNING id", ids[0]).Scan(&conv); err != nil {
		t.Fatal(err)
	}
	callID := uuid.NewString()
	t.Cleanup(func() {
		f.exec(t, "DELETE FROM call_revocations WHERE call_id=$1", callID)
		f.exec(t, "DELETE FROM conversations WHERE id=$1", conv)
		f.exec(t, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids[:])
	})
	f.exec(t, "INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,started_at) VALUES($1,$2,$3,'audio','active',$1,NOW())", callID, conv, ids[0])
	f.exec(t, "INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'participant',NOW())", callID, ids[0], ids[1])
	call := callSession{ID: callID, ConversationID: conv, CreatedBy: ids[0]}
	for range 2 {
		if err := f.store.enqueueCallFinished(f.ctx, call); err != nil {
			t.Fatal(err)
		}
	}
	for range 2 {
		if err := f.store.markLeftAndEnqueue(f.ctx, call, ids[1], true); err != nil {
			t.Fatal(err)
		}
	}
	var left, declined *time.Time
	var finished, leaved int
	if err := f.db.QueryRow(f.ctx, "SELECT left_at,declined_at FROM call_participants WHERE call_id=$1 AND user_id=$2", callID, ids[1]).Scan(&left, &declined); err != nil || left == nil || declined == nil || !left.Equal(*declined) {
		t.Fatal("participant leave/decline not recorded atomically", err)
	}
	if err := f.db.QueryRow(f.ctx, "SELECT count(*) FILTER (WHERE reason='call_finished'),count(*) FILTER (WHERE reason='participant_left' AND target_user_id=$2) FROM call_revocations WHERE call_id=$1", callID, ids[1]).Scan(&finished, &leaved); err != nil || finished != 1 || leaved != 1 {
		t.Fatalf("finished=%d left=%d err=%v", finished, leaved, err)
	}
	// Force only this fixture's next enqueue to fail. The participant mutation must roll back.
	fn := "fixture_revoke_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:12]
	tr := "fixture_revoke_tr_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:12]
	f.exec(t, fmt.Sprintf(`CREATE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.call_id='%s' AND NEW.reason='participant_left' THEN RAISE EXCEPTION 'fixture enqueue failure'; END IF; RETURN NEW; END $$`, fn, callID))
	t.Cleanup(func() { f.exec(t, "DROP FUNCTION "+fn+"()") })
	f.exec(t, fmt.Sprintf("CREATE TRIGGER %s BEFORE INSERT ON call_revocations FOR EACH ROW EXECUTE FUNCTION %s()", tr, fn))
	t.Cleanup(func() { f.exec(t, "DROP TRIGGER "+tr+" ON call_revocations") })
	if err := f.store.markLeftAndEnqueue(f.ctx, call, ids[0], false); err == nil {
		t.Fatal("expected synthetic enqueue failure")
	}
	left = nil
	if err := f.db.QueryRow(f.ctx, "SELECT left_at FROM call_participants WHERE call_id=$1 AND user_id=$2", callID, ids[0]).Scan(&left); err != nil || left != nil {
		t.Fatal("failed enqueue left participant mutation committed", err)
	}
}

func TestCallRevocationCommitRecoveryIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	f := newRevocationLifecycleFixture(t)
	ctx, db := f.ctx, f.db
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	if e := rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	exec := func(q string, args ...any) { t.Helper(); f.exec(t, q, args...) }
	var ids [3]int64
	var group int64
	t.Cleanup(func() {
		if group != 0 {
			exec("DELETE FROM conversations WHERE id=$1", group)
		}
		exec("DELETE FROM users WHERE id=ANY($1::bigint[])", ids[:])
	})
	for i := range ids {
		name := "revoke_commit_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:12]
		if e := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
	}
	if e := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','revocation fixture',$1) RETURNING id", ids[0]).Scan(&group); e != nil {
		t.Fatal(e)
	}
	callID, room := "call_"+strings.ReplaceAll(uuid.NewString(), "-", ""), "room_"+strings.ReplaceAll(uuid.NewString(), "-", "")
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member'),($1,$4,'member')", group, ids[0], ids[1], ids[2])
	exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,started_at) VALUES($1,$2,$3,'audio','active',$4,NOW())", callID, group, ids[0], room)
	exec("INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'participant',NOW()),($1,$4,'participant',NOW())", callID, ids[0], ids[1], ids[2])
	exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", group, ids[1])
	var jobID int64
	if e := db.QueryRow(ctx, `INSERT INTO call_revocations(reason,conversation_id,actor_user_id,target_user_id,available_at)
 VALUES('member_removed',$1,$2,$3,'1800-01-01'::timestamptz) RETURNING id`, group, ids[0], ids[1]).Scan(&jobID); e != nil {
		t.Fatal(e)
	}
	f.jobs = append(f.jobs, jobID)
	claim := func() callRevocation {
		t.Helper()
		var first int64
		if e := db.QueryRow(ctx, `SELECT id FROM call_revocations WHERE processed_at IS NULL AND dead_lettered_at IS NULL AND available_at<=NOW()
 AND (locked_until IS NULL OR locked_until<=NOW()) ORDER BY available_at,id LIMIT 1`).Scan(&first); e != nil || first != jobID {
			t.Fatal("fixture must be the next ready job", e)
		}
		jobs, e := f.store.claim(ctx, 1)
		if e != nil || len(jobs) != 1 || jobs[0].ID != jobID {
			t.Fatal("fixture claim failed", e)
		}
		return jobs[0]
	}
	makeReady := func() { exec("UPDATE call_revocations SET available_at='1800-01-01'::timestamptz WHERE id=$1", jobID) }
	var requests atomic.Int32
	mock := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		raw, e := io.ReadAll(io.LimitReader(r.Body, 64<<10))
		var req livekit.RoomParticipantIdentity
		if e != nil || proto.Unmarshal(raw, &req) != nil || !strings.HasSuffix(r.URL.Path, "/RemoveParticipant") || req.Room != room || req.Identity != participantIdentity(ids[1]) || !strings.HasPrefix(r.Header.Get("Authorization"), "Bearer ") {
			t.Error("invalid local revocation request")
			http.Error(w, "invalid fixture request", 400)
			return
		}
		field, kind, n := protowire.ConsumeTag(req.ProtoReflect().GetUnknown())
		if n < 1 || field != 3 || kind != protowire.VarintType {
			t.Error("mock request missing revoke timestamp")
			http.Error(w, "missing revoke timestamp", 400)
			return
		}
		ts, m := protowire.ConsumeVarint(req.ProtoReflect().GetUnknown()[n:])
		if m < 1 || ts == 0 || ts > uint64(time.Now().Unix()) {
			t.Error("invalid revoke timestamp")
			http.Error(w, "invalid revoke timestamp", 400)
			return
		}
		switch requests.Add(1) {
		case 1:
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(503)
			_, _ = w.Write([]byte(`{"code":"unavailable","msg":"synthetic unavailable"}`))
		case 2:
			w.Header().Set("Content-Type", "application/protobuf")
			w.WriteHeader(200)
		default:
			w.Header().Set("Content-Type", "application/json")
			w.WriteHeader(404)
			_, _ = w.Write([]byte(`{"code":"not_found","msg":"synthetic absent participant"}`))
		}
	}))
	defer mock.Close()
	// Only a loopback TLS listener is configured; trust its ephemeral test
	// certificate for these synchronous calls and restore the transport.
	transport := http.DefaultTransport
	http.DefaultTransport = mock.Client().Transport
	defer func() { http.DefaultTransport = transport }()
	s := &server{db: db, redis: rdb, liveKitURL: "wss://" + strings.TrimPrefix(mock.URL, "https://"), liveKitAPIKey: "fixture", liveKitAPISecret: "synthetic-fixture-secret"}
	channels := []string{authx.UserChannel(ids[0]), authx.UserChannel(ids[1]), authx.UserChannel(ids[2])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, e := sub.Receive(ctx); e != nil {
			t.Fatal(e)
		}
	}
	var activeKeys, targetKeys []string
	expiries := map[string]time.Duration{}
	for i, id := range ids {
		for _, key := range []string{publicKeyRedisKey(callID, id), envelopeRedisKey(callID, id), translationConsentKey(callID, id)} {
			if i == 1 {
				targetKeys = append(targetKeys, key)
			} else {
				activeKeys = append(activeKeys, key)
			}
			if e := rdb.Set(ctx, key, "fixture-value", 5*time.Minute).Err(); e != nil {
				t.Fatal(e)
			}
			exp, e := rdb.PExpireTime(ctx, key).Result()
			if e != nil || exp <= 0 {
				t.Fatal("fixture expiry missing", e)
			}
			expiries[key] = exp
		}
	}
	defer rdb.Del(context.Background(), append(activeKeys, targetKeys...)...)
	checkKeys := func(keys []string, present bool) {
		t.Helper()
		for _, key := range keys {
			v, e := rdb.Get(ctx, key).Result()
			if !present {
				if e != redis.Nil {
					t.Fatal("revoked credential remained", e)
				}
				continue
			}
			exp, e2 := rdb.PExpireTime(ctx, key).Result()
			if e != nil || e2 != nil || v != "fixture-value" || exp != expiries[key] {
				t.Fatal("existing credential changed", e, e2)
			}
		}
	}
	snapshot := func() string {
		t.Helper()
		var out string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object('call',(SELECT to_jsonb(c) FROM call_sessions c WHERE id=$1),
 'participants',(SELECT jsonb_agg(to_jsonb(p) ORDER BY user_id) FROM call_participants p WHERE call_id=$1))::text`, callID).Scan(&out); e != nil {
			t.Fatal(e)
		}
		return out
	}
	before := snapshot()
	claimed := claim()
	affected, err := s.processCallRevocation(ctx, claimed)
	if affected || err == nil || safeCallErrorCode(err) != "unavailable" || snapshot() != before {
		t.Fatal("mock failure changed call state or was not recognized", err)
	}
	checkKeys(activeKeys, true)
	checkKeys(targetKeys, true)
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
	s.retryCallRevocation(ctx, claimed, err)
	first := f.state(t, jobID)
	if first.Processed != nil || first.Locked != nil || first.Dead != nil || first.Attempts != 1 || first.Error == nil || *first.Error != "unavailable" || !first.Available.After(time.Now()) {
		t.Fatal("failed provider job not scheduled for retry")
	}

	makeReady()
	claimed = claim()
	withCallParticipantCommitFault(t, exec, ids[1], "UPDATE", fmt.Sprintf("NEW.call_id='%s' AND NEW.user_id=%d AND NEW.left_at IS NOT NULL", callID, ids[1]), func() {
		affected, err = s.processCallRevocation(ctx, claimed)
		if affected || err == nil || safeCallErrorCode(err) != "P0001" || snapshot() != before {
			t.Fatal("participant COMMIT fault changed durable state", err)
		}
		checkKeys(targetKeys, false)
		checkKeys(activeKeys, true)
		checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
		s.retryCallRevocation(ctx, claimed, err)
	})
	second := f.state(t, jobID)
	if second.Processed != nil || second.Locked != nil || second.Dead != nil || second.Attempts != 2 || second.Error == nil || *second.Error != "P0001" {
		t.Fatal("database failure lost pending job")
	}

	makeReady()
	claimed = claim()
	if affected, err = s.processCallRevocation(ctx, claimed); err != nil || !affected {
		t.Fatal("absent participant revoke retry failed", err)
	}
	var left *time.Time
	if e := db.QueryRow(ctx, "SELECT left_at FROM call_participants WHERE call_id=$1 AND user_id=$2", callID, ids[1]).Scan(&left); e != nil || left == nil {
		t.Fatal("retry failed to revoke target", e)
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "call.updated", callID, group, channels...)
	checkKeys(targetKeys, false)
	checkKeys(activeKeys, true)
	revoked := snapshot()
	if affected, err = s.processCallRevocation(ctx, claimed); err != nil || !affected || snapshot() != revoked {
		t.Fatal("repeat revoke altered persisted left timestamp", err)
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
	checkKeys(targetKeys, false)
	checkKeys(activeKeys, true)
	if requests.Load() != 4 {
		t.Fatal("incorrect local provider retry count", requests.Load())
	}
	// The actual worker defers a member-removal job through the media-token
	// safety window. A failed deferral must not lose the lease or mark it done.
	now := time.Now().UTC()
	started := callRevocationWindowStart(claimed, now)
	claimed.RevocationWindowStartedAt = pgtype.Timestamptz{Time: started, Valid: true}
	next, pending := callRevocationPollAt(claimed, now)
	if !pending || next.Before(now) || next.After(now.Add(callRevocationPollInterval)) {
		t.Fatal("revocation safety window not pending")
	}
	beforeDeferral := f.state(t, jobID)
	func() {
		ident := fmt.Sprintf("revoke_defer_fixture_%d", jobID)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture defer commit fault'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON call_revocations DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND NEW.revocation_window_started_at IS NOT NULL) EXECUTE FUNCTION %s()", ident, jobID, ident))
		defer exec("DROP TRIGGER " + ident + " ON call_revocations")
		if e := f.store.deferUntil(ctx, claimed, next, started); e == nil || !reflect.DeepEqual(f.state(t, jobID), beforeDeferral) {
			t.Fatal("failed deferral changed lease or durable state", e)
		}
	}()
	if e := f.store.deferUntil(ctx, claimed, next, started); e != nil {
		t.Fatal(e)
	}
	final := f.state(t, jobID)
	if final.Locked != nil || final.Processed != nil || final.Dead != nil || final.Error != nil || final.Attempts != 2 || final.Window == nil || !final.Window.Equal(started.Truncate(time.Microsecond)) {
		t.Fatal("deferral retry did not preserve pending safety window")
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
}

func TestFinishedCallCleanupRecoveryIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	f := newRevocationLifecycleFixture(t)
	ctx, db := f.ctx, f.db
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) { t.Helper(); f.exec(t, q, args...) }
	var ids [2]int64
	var group int64
	t.Cleanup(func() {
		if group != 0 {
			exec("DELETE FROM conversations WHERE id=$1", group)
		}
		exec("DELETE FROM users WHERE id=ANY($1::bigint[])", ids[:])
	})
	for i := range ids {
		name := "finish_" + strings.ReplaceAll(uuid.NewString(), "-", "")[:12]
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','finish fixture',$1) RETURNING id", ids[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	callID, room := "call_"+strings.ReplaceAll(uuid.NewString(), "-", ""), "room_"+strings.ReplaceAll(uuid.NewString(), "-", "")
	otherID, otherRoom := "call_"+strings.ReplaceAll(uuid.NewString(), "-", ""), "room_"+strings.ReplaceAll(uuid.NewString(), "-", "")
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", group, ids[0], ids[1])
	exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,started_at,ended_at) VALUES($1,$2,$3,'audio','ended',$4,NOW(),NOW()),($5,$2,$3,'audio','active',$6,NOW(),NULL)", callID, group, ids[0], room, otherID, otherRoom)
	for _, id := range []string{callID, otherID} {
		exec("INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'participant',NOW())", id, ids[0], ids[1])
	}
	var jobID int64
	if err := db.QueryRow(ctx, "INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id,available_at) VALUES('call_finished',$1,$2,$3,$3,'1800-01-01'::timestamptz) RETURNING id", group, callID, ids[0]).Scan(&jobID); err != nil {
		t.Fatal(err)
	}
	f.jobs = append(f.jobs, jobID)
	claim := func() callRevocation {
		t.Helper()
		var first int64
		if err := db.QueryRow(ctx, "SELECT id FROM call_revocations WHERE processed_at IS NULL AND dead_lettered_at IS NULL AND available_at<=NOW() AND (locked_until IS NULL OR locked_until<=NOW()) ORDER BY available_at,id LIMIT 1").Scan(&first); err != nil || first != jobID {
			t.Fatal("fixture must be next ready job", err)
		}
		return f.claim(t, 1, jobID)[0]
	}

	// Exact provider request order across five attempts. A failed kick must
	// never reach room listing/deletion. An absent room is a successful replay.
	type step struct{ rpc, identity, response string }
	kick := func(id int64, response string) step {
		return step{"RemoveParticipant", participantIdentity(id), response}
	}
	steps := []step{
		kick(ids[0], "ok"), kick(ids[1], "unavailable"),
		kick(ids[0], "absent"), kick(ids[1], "ok"), {"ListRooms", "", "unavailable"},
		kick(ids[0], "absent"), kick(ids[1], "absent"), {"ListRooms", "", "present"}, {"DeleteRoom", "", "unavailable"},
		kick(ids[0], "absent"), kick(ids[1], "absent"), {"ListRooms", "", "present"}, {"DeleteRoom", "", "ok"},
		kick(ids[0], "absent"), kick(ids[1], "absent"), {"ListRooms", "", "absent"},
	}
	var requests atomic.Int32
	mock := httptest.NewTLSServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		i := int(requests.Add(1)) - 1
		b, err := io.ReadAll(io.LimitReader(r.Body, 64<<10))
		if err != nil || i >= len(steps) || !strings.HasPrefix(r.Header.Get("Authorization"), "Bearer ") {
			t.Error("unexpected mock request")
			http.Error(w, "invalid fixture request", 400)
			return
		}
		next := steps[i]
		valid := strings.HasSuffix(r.URL.Path, "/"+next.rpc)
		switch next.rpc {
		case "RemoveParticipant":
			var req livekit.RoomParticipantIdentity
			valid = valid && proto.Unmarshal(b, &req) == nil && req.Room == room && req.Identity == next.identity
			field, kind, n := protowire.ConsumeTag(req.ProtoReflect().GetUnknown())
			if n < 1 || field != 3 || kind != protowire.VarintType {
				valid = false
			} else {
				ts, m := protowire.ConsumeVarint(req.ProtoReflect().GetUnknown()[n:])
				valid = valid && m > 0 && ts > 0 && ts <= uint64(time.Now().Unix())
			}
		case "ListRooms":
			var req livekit.ListRoomsRequest
			valid = valid && proto.Unmarshal(b, &req) == nil && slices.Equal(req.Names, []string{room})
		case "DeleteRoom":
			var req livekit.DeleteRoomRequest
			valid = valid && proto.Unmarshal(b, &req) == nil && req.Room == room
		}
		if !valid {
			t.Errorf("invalid request at step %d (%s)", i, next.rpc)
			http.Error(w, "invalid fixture request", 400)
			return
		}
		if next.response == "unavailable" || next.response == "absent" && next.rpc == "RemoveParticipant" {
			w.Header().Set("Content-Type", "application/json")
			if next.response == "unavailable" {
				w.WriteHeader(503)
				_, _ = w.Write([]byte(`{"code":"unavailable","msg":"synthetic failure"}`))
			} else {
				w.WriteHeader(404)
				_, _ = w.Write([]byte(`{"code":"not_found","msg":"synthetic absent participant"}`))
			}
			return
		}
		w.Header().Set("Content-Type", "application/protobuf")
		if next.rpc == "ListRooms" {
			res := &livekit.ListRoomsResponse{Rooms: []*livekit.Room{{Name: otherRoom}}}
			if next.response == "present" {
				res.Rooms = append(res.Rooms, &livekit.Room{Name: room})
			}
			raw, e := proto.Marshal(res)
			if e != nil {
				t.Error(e)
				http.Error(w, "invalid fixture response", 500)
				return
			}
			_, _ = w.Write(raw)
		}
	}))
	defer mock.Close()
	transport := http.DefaultTransport
	http.DefaultTransport = mock.Client().Transport
	defer func() { http.DefaultTransport = transport }()
	s := &server{db: db, redis: rdb, liveKitURL: "wss://" + strings.TrimPrefix(mock.URL, "https://"), liveKitAPIKey: "fixture", liveKitAPISecret: "synthetic-fixture-secret"}
	channels := []string{authx.UserChannel(ids[0]), authx.UserChannel(ids[1])}
	sub := rdb.Subscribe(ctx, channels...)
	defer sub.Close()
	for range channels {
		if _, err := sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
	}
	var keys []string
	expiries := map[string]time.Duration{}
	defer func() {
		if len(keys) > 0 {
			rdb.Del(context.Background(), keys...)
		}
	}()
	for _, id := range []string{callID, otherID} {
		for _, user := range ids {
			for _, k := range []string{publicKeyRedisKey(id, user), envelopeRedisKey(id, user), translationConsentKey(id, user)} {
				keys = append(keys, k)
				if err := rdb.Set(ctx, k, "fixture-value", 5*time.Minute).Err(); err != nil {
					t.Fatal(err)
				}
				exp, err := rdb.PExpireTime(ctx, k).Result()
				if err != nil || exp <= 0 {
					t.Fatal("missing fixture expiry", err)
				}
				expiries[k] = exp
			}
		}
	}
	checkKeys := func(revoked int) {
		t.Helper()
		for i, k := range keys {
			val, err := rdb.Get(ctx, k).Result()
			if i < revoked*3 {
				if err != redis.Nil {
					t.Fatal("revoked credential remains", err)
				}
			} else {
				exp, e := rdb.PExpireTime(ctx, k).Result()
				if err != nil || e != nil || val != "fixture-value" || exp != expiries[k] {
					t.Fatal("unrelated credential changed", err, e)
				}
			}
		}
	}
	snapshot := func(id string) string {
		t.Helper()
		var out string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object('call',(SELECT to_jsonb(c) FROM call_sessions c WHERE id=$1),'participants',(SELECT jsonb_agg(to_jsonb(p) ORDER BY user_id) FROM call_participants p WHERE call_id=$1))::text`, id).Scan(&out); err != nil {
			t.Fatal(err)
		}
		return out
	}
	otherBefore := snapshot(otherID)
	// Revocation may only set left_at; preserve the entire call and all
	// other participant fields, including the original join timestamps.
	history := func() string {
		t.Helper()
		var out string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object('call',(SELECT to_jsonb(c) FROM call_sessions c WHERE id=$1),
 'participants',(SELECT jsonb_agg(to_jsonb(p)-'left_at' ORDER BY user_id) FROM call_participants p WHERE call_id=$1))::text`, callID).Scan(&out); err != nil {
			t.Fatal(err)
		}
		return out
	}
	historyBefore := history()
	var revokedAt [2]*time.Time
	checkRows := func(revoked int) {
		t.Helper()
		if snapshot(otherID) != otherBefore || history() != historyBefore {
			t.Fatal("call history or unrelated call changed")
		}
		for i, id := range ids {
			var left *time.Time
			if err := db.QueryRow(ctx, "SELECT left_at FROM call_participants WHERE call_id=$1 AND user_id=$2", callID, id).Scan(&left); err != nil {
				t.Fatal(err)
			}
			if i < revoked {
				if left == nil || revokedAt[i] != nil && !left.Equal(*revokedAt[i]) {
					t.Fatal("revoked timestamp missing or changed")
				}
				revokedAt[i] = left
			} else if left != nil {
				t.Fatal("participant not yet revoked was marked left")
			}
		}
	}
	checkRows(0)
	for i, wantRequests := range []int32{2, 5, 9} {
		claimed := claim()
		affected, err := s.processCallRevocation(ctx, claimed)
		if affected || err == nil || safeCallErrorCode(err) != "unavailable" || requests.Load() != wantRequests {
			t.Fatal("wrong failed cleanup sequence", i, err, requests.Load())
		}
		revoked := min(i+1, 2)
		checkRows(revoked)
		checkKeys(revoked)
		if i < 2 {
			checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "call.updated", callID, group, channels...)
		} else {
			checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
		}
		s.retryCallRevocation(ctx, claimed, err)
		state := f.state(t, jobID)
		if state.Processed != nil || state.Locked != nil || state.Dead != nil || state.Attempts != i+1 || state.Error == nil || *state.Error != "unavailable" || !state.Available.After(time.Now()) {
			t.Fatal("failed cleanup was not kept pending")
		}
		exec("UPDATE call_revocations SET available_at='1800-01-01'::timestamptz WHERE id=$1", jobID)
	}
	terminalCall := snapshot(callID)
	claimed := claim()
	if affected, err := s.processCallRevocation(ctx, claimed); err != nil || !affected || requests.Load() != 13 {
		t.Fatal("room deletion retry failed", err, requests.Load())
	}
	checkRows(2)
	checkKeys(2)
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
	leased := f.state(t, jobID)
	func() {
		ident := fmt.Sprintf("finish_complete_fixture_%d", jobID)
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture completion commit fault'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON call_revocations DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d AND NEW.processed_at IS NOT NULL) EXECUTE FUNCTION %s()", ident, jobID, ident))
		defer exec("DROP TRIGGER " + ident + " ON call_revocations")
		if err := f.store.complete(ctx, claimed); err == nil || safeCallErrorCode(err) != "P0001" || !reflect.DeepEqual(leased, f.state(t, jobID)) {
			t.Fatal("completion fault lost pending lease", err)
		}
	}()
	exec("UPDATE call_revocations SET locked_until=NOW()-INTERVAL '1 second' WHERE id=$1", jobID)
	reclaimed := claim()
	if affected, err := s.processCallRevocation(ctx, reclaimed); err != nil || !affected || requests.Load() != int32(len(steps)) {
		t.Fatal("absent room replay failed", err, requests.Load())
	}
	checkRows(2)
	checkKeys(2)
	if snapshot(callID) != terminalCall {
		t.Fatal("terminal call history changed")
	}
	checkCallFixtureEvents(t, ctx, rdb, sub, channels[0], "", "", 0)
	if err := f.store.complete(ctx, reclaimed); err != nil {
		t.Fatal(err)
	}
	done := f.state(t, jobID)
	if done.Processed == nil || done.Locked != nil || done.Dead != nil || done.Error != nil || done.Attempts != 3 {
		t.Fatal("reclaimed job not completed exactly once")
	}
	if err := f.store.complete(ctx, reclaimed); err != nil || !reflect.DeepEqual(done, f.state(t, jobID)) {
		t.Fatal("repeat completion changed job", err)
	}
}
