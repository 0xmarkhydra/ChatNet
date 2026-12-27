package database

import (
	"context"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestRetryMigrationOnlyRepeatsLockFailures(t *testing.T) {
	for _, tc := range []struct {
		code string
		want int
	}{{"40P01", 2}, {"55P03", 2}, {"42601", 1}} {
		calls := 0
		err := retryMigration(context.Background(), func() error {
			if calls++; calls == 1 {
				return &pgconn.PgError{Code: tc.code}
			}
			return nil
		})
		if calls != tc.want || (err == nil) != (tc.want == 2) {
			t.Errorf("%s: calls=%d err=%v", tc.code, calls, err)
		}
	}

	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	calls := 0
	err := retryMigration(ctx, func() error { calls++; return &pgconn.PgError{Code: "55P03"} })
	var pgErr *pgconn.PgError
	if calls != 1 || !errors.As(err, &pgErr) {
		t.Fatalf("cancelled context: calls=%d err=%v", calls, err)
	}
}

type migrationTimeoutTrace struct{ failures chan struct{} }

func (m migrationTimeoutTrace) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	return ctx
}

func (m migrationTimeoutTrace) TraceQueryEnd(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryEndData) {
	var err *pgconn.PgError
	if errors.As(data.Err, &err) && err.Code == "55P03" {
		select {
		case m.failures <- struct{}{}:
		case <-ctx.Done():
		}
	}
}

func TestMigrateWaitsOutLockedTables(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(url)
	if err != nil {
		t.Fatal(err)
	}
	trace := migrationTimeoutTrace{failures: make(chan struct{}, 8)}
	cfg.ConnConfig.Tracer = trace
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()

	run := func() error {
		if err := Migrate(ctx, pool); err != nil {
			return err
		}
		return MigrateScheduledMessages(ctx, pool)
	}
	if err = run(); err != nil {
		t.Fatal(err)
	}
	for _, table := range []string{"users", "scheduled_messages"} {
		select {
		case <-trace.failures:
			t.Fatal("unexpected lock timeout before fixture lock")
		default:
		}
		tx, err := pool.Begin(ctx)
		if err != nil {
			t.Fatal(err)
		}
		defer tx.Rollback(context.Background())
		if _, err = tx.Exec(ctx, "LOCK TABLE "+table+" IN ACCESS EXCLUSIVE MODE"); err != nil {
			t.Fatal(err)
		}
		done := make(chan error, 1)
		go func() { done <- run() }()
		// Observe two actual failed lock acquisitions, rather than assuming a
		// fixed pause was long enough for the worker to reach the locked table.
		for retry := 0; retry < 2; retry++ {
			select {
			case err = <-done:
				t.Fatalf("%s: migration finished while table locked, after %d timeouts: %v", table, retry, err)
			case <-trace.failures:
			case <-ctx.Done():
				t.Fatalf("%s: missing lock timeout: %v", table, ctx.Err())
			}
		}
		if err = tx.Rollback(ctx); err != nil {
			t.Fatal(err)
		}
		if err = <-done; err != nil {
			t.Fatalf("%s: %v", table, err)
		}
	}
}
