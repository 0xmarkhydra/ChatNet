package main

import (
	"context"
	"errors"
	"fmt"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5/pgxpool"
)

func expiryMediaLockDB(t testing.TB, trace *conversationQueryTrace) *pgxpool.Pool {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable database required")
	}
	if trace != nil {
		cfg.ConnConfig.Tracer = trace
	}
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	return db
}

func expiryMediaAttachments(refs ...string) []mediax.Attachment {
	a := make([]mediax.Attachment, len(refs))
	for i, ref := range refs {
		a[i].StorageRef = ref
	}
	return a
}

func TestExpiryMediaLockOrderIntegration(t *testing.T) {
	db := expiryMediaLockDB(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	prefix := fmt.Sprintf("expiry-lock-fixture-%d-", time.Now().UnixNano())
	a, b, c := prefix+"a", prefix+"b", prefix+"c"
	t.Cleanup(func() {
		if _, e := db.Exec(context.Background(), "DELETE FROM expired_message_media WHERE storage_ref=ANY($1::text[])", []string{a, b, c}); e != nil {
			t.Error(e)
		}
	})
	// Hold the middle lock while the checker receives reverse-sorted input with duplicates.
	held, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer held.Rollback(ctx)
	if e = lockExpiryMedia(ctx, held, b); e != nil {
		t.Fatal(e)
	}
	checker, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer checker.Rollback(ctx)
	var pid int
	if e = checker.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&pid); e != nil {
		t.Fatal(e)
	}
	done := make(chan error, 1)
	go func() { done <- checkExpiryMedia(ctx, checker, expiryMediaAttachments(c, b, a, a)) }()
	// Observe the actual advisory-lock wait, not an arbitrary sleep.
	deadline := time.Now().Add(3 * time.Second)
	for {
		var waiting bool
		if e = db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM pg_locks WHERE pid=$1 AND locktype='advisory' AND NOT granted)", pid).Scan(&waiting); e != nil {
			t.Fatal(e)
		}
		if waiting {
			break
		}
		select {
		case e := <-done:
			t.Fatalf("checker did not wait: %v", e)
		default:
		}
		if time.Now().After(deadline) {
			t.Fatal("no advisory lock wait")
		}
		time.Sleep(5 * time.Millisecond)
	}
	probe, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer probe.Rollback(ctx)
	try := func(ref string, want bool) {
		t.Helper()
		var got bool
		if e := probe.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock(hashtextextended('chatnet:expiry-media:' || $1::text,0))", ref).Scan(&got); e != nil || got != want {
			t.Fatalf("try %s got %v wanted %v: %v", ref, got, want, e)
		}
	}
	try(a, false) // acquired before waiting
	try(c, true)  // never acquired a later lock out of order
	if e = probe.Rollback(ctx); e != nil {
		t.Fatal(e)
	}
	// The waiting checker must see the state committed by the holder after lock acquisition.
	if _, e = held.Exec(ctx, "INSERT INTO expired_message_media(storage_ref,owner_id,state) VALUES($1,1,'pending')", b); e != nil {
		t.Fatal(e)
	}
	if e = held.Commit(ctx); e != nil {
		t.Fatal(e)
	}
	select {
	case e = <-done:
		if !errors.Is(e, errExpiredMedia) {
			t.Fatalf("reused newly pending ref: %v", e)
		}
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
	if e = checker.Rollback(ctx); e != nil {
		t.Fatal(e)
	}
	// Rollback releases every held prefix lock.
	probe, e = db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer probe.Rollback(ctx)
	try(a, true)
	try(b, true)
	try(c, true)
	if e = probe.Rollback(ctx); e != nil {
		t.Fatal(e)
	}
	// The reverse order also remains deadlock-free with concurrent checkers.
	if _, e = db.Exec(ctx, "UPDATE expired_message_media SET state='shared' WHERE storage_ref=$1", b); e != nil {
		t.Fatal(e)
	}
	start := make(chan struct{})
	results := make(chan error, 2)
	for _, refs := range [][]string{{a, b, c}, {c, b, a}} {
		go func(refs []string) {
			<-start
			tx, e := db.Begin(ctx)
			if e == nil {
				e = checkExpiryMedia(ctx, tx, expiryMediaAttachments(refs...))
				if e == nil {
					e = tx.Commit(ctx)
				} else {
					_ = tx.Rollback(ctx)
				}
			}
			results <- e
		}(refs)
	}
	close(start)
	for range 2 {
		if e = <-results; e != nil {
			t.Fatal(e)
		}
	}
	// The uncontended bulk path must hold all unique advisory locks until commit.
	checker, e = db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer checker.Rollback(ctx)
	if e = checkExpiryMedia(ctx, checker, expiryMediaAttachments(c, b, a, b)); e != nil {
		t.Fatal(e)
	}
	probe, e = db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer probe.Rollback(ctx)
	try(a, false)
	try(b, false)
	try(c, false)
	if e = probe.Rollback(ctx); e != nil {
		t.Fatal(e)
	}
	if e = checker.Commit(ctx); e != nil {
		t.Fatal(e)
	}
	probe, e = db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer probe.Rollback(ctx)
	try(a, true)
	try(b, true)
	try(c, true)

}

func TestExpiryMediaStateAndCancellationIntegration(t *testing.T) {
	db := expiryMediaLockDB(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	prefix := fmt.Sprintf("expiry-state-fixture-%d-", time.Now().UnixNano())
	refs := []string{prefix + "a", prefix + "b", prefix + "c", prefix + "d", prefix + "e"}
	t.Cleanup(func() {
		if _, e := db.Exec(context.Background(), "DELETE FROM expired_message_media WHERE storage_ref=ANY($1::text[])", refs); e != nil {
			t.Error(e)
		}
	})
	if _, e := db.Exec(ctx, `INSERT INTO expired_message_media(storage_ref,owner_id,state)
 VALUES($1,1,'shared'),($2,1,'unowned'),($3,1,'pending'),($4,1,'deleted')`, refs[0], refs[1], refs[2], refs[3]); e != nil {
		t.Fatal(e)
	}
	for _, tc := range []struct {
		name    string
		refs    []string
		expired bool
	}{
		{"empty", nil, false}, {"single absent", refs[4:], false}, {"allowed with duplicate", []string{refs[4], refs[1], refs[0], refs[0]}, false},
		{"pending", []string{refs[4], refs[2], refs[0]}, true}, {"deleted", []string{refs[3], refs[1], refs[4], refs[3]}, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			tx, e := db.Begin(ctx)
			if e != nil {
				t.Fatal(e)
			}
			defer tx.Rollback(ctx)
			e = checkExpiryMedia(ctx, tx, expiryMediaAttachments(tc.refs...))
			if tc.expired && !errors.Is(e, errExpiredMedia) || !tc.expired && e != nil {
				t.Fatalf("state error %v", e)
			}
		})
	}
	// A pending earlier ref must reject without waiting on a later contested lock.
	held, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer held.Rollback(ctx)
	if e = lockExpiryMedia(ctx, held, refs[4]); e != nil {
		t.Fatal(e)
	}
	checker, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer checker.Rollback(ctx)
	short, stop := context.WithTimeout(ctx, 500*time.Millisecond)
	e = checkExpiryMedia(short, checker, expiryMediaAttachments(refs[4], refs[2], refs[0]))
	stop()
	if !errors.Is(e, errExpiredMedia) {
		t.Fatalf("earlier pending ref masked by later lock: %v", e)
	}
	if e = checker.Rollback(ctx); e != nil {
		t.Fatal(e)
	}
	// A genuinely blocked allowed ref honours cancellation, then rollback releases prefix locks.
	checker, e = db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer checker.Rollback(ctx)
	short, stop = context.WithTimeout(ctx, 100*time.Millisecond)
	e = checkExpiryMedia(short, checker, expiryMediaAttachments(refs[4], refs[1], refs[0]))
	stop()
	if e == nil {
		t.Fatal("cancelled checker accepted")
	}
	_ = checker.Rollback(ctx)
	if e = held.Rollback(ctx); e != nil {
		t.Fatal(e)
	}
	tx, e := db.Begin(ctx)
	if e != nil {
		t.Fatal(e)
	}
	defer tx.Rollback(ctx)
	if e = checkExpiryMedia(ctx, tx, expiryMediaAttachments(refs[4], refs[1], refs[0])); e != nil {
		t.Fatalf("rollback leaked locks: %v", e)
	}
}

func BenchmarkCheckExpiryMedia(b *testing.B) {
	trace := &conversationQueryTrace{}
	db := expiryMediaLockDB(b, trace)
	ctx := context.Background()
	prefix := fmt.Sprintf("expiry-lock-bench-%d-", time.Now().UnixNano())
	for _, n := range []int{0, 1, 2, 5, 10} {
		for _, duplicates := range []bool{false, true} {
			if n < 2 && duplicates {
				continue
			}
			b.Run(fmt.Sprintf("%d/duplicates=%v", n, duplicates), func(b *testing.B) {
				refs := make([]string, n)
				for i := range refs {
					index := i
					if duplicates {
						index = i / 2
					}
					refs[i] = fmt.Sprintf("%s%03d", prefix, index)
				}
				slices.Reverse(refs)
				attachments := expiryMediaAttachments(refs...)
				lat := make([]int64, b.N)
				var queries int64
				b.ReportAllocs()
				b.ResetTimer()
				for i := range lat {
					b.StopTimer()
					tx, e := db.Begin(ctx)
					if e != nil {
						b.Fatal(e)
					}
					trace.queries.Store(0)
					b.StartTimer()
					start := time.Now()
					e = checkExpiryMedia(ctx, tx, attachments)
					lat[i] = time.Since(start).Nanoseconds()
					b.StopTimer()
					queries += trace.queries.Load()
					if e != nil {
						_ = tx.Rollback(ctx)
						b.Fatal(e)
					}
					if e = tx.Rollback(ctx); e != nil {
						b.Fatal(e)
					}
					b.StartTimer()
				}
				b.StopTimer()
				slices.Sort(lat)
				b.ReportMetric(float64(queries)/float64(b.N), "sql-queries/op")
				for _, q := range []int{50, 95, 99} {
					b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
				}
			})
		}
	}
}
