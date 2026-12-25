package main

import (
	"context"
	"fmt"
	"os"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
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
