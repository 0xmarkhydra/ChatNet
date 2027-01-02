package database

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func TestPoolObservationReportsChangesAndStops(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ticks := make(chan time.Time)
	samples := []poolObservation{{max: 20}, {max: 20}, {max: 20, acquireCount: 3, emptyCount: 1, canceledCount: 1, acquireMicros: 25}, {max: 20, acquireCount: 4}}
	sampled := make(chan struct{}, 4)
	var got []poolObservation
	done := make(chan struct{})
	go func() {
		defer close(done)
		i := 0
		reportPoolObservations(ctx, ticks, func() poolObservation { v := samples[i]; i++; sampled <- struct{}{}; return v }, func(s poolObservation) { got = append(got, s) })
	}()
	for i := 0; i < 3; i++ {
		select {
		case ticks <- time.Now():
		case <-time.After(time.Second):
			t.Fatal("worker stopped early")
		}
		select {
		case <-sampled:
		case <-time.After(time.Second):
			t.Fatal("not sampled")
		}
	}
	cancel()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("worker did not stop")
	}
	if len(got) != 3 || got[0] != samples[0] || got[1] != samples[2] || got[2] != samples[3] {
		t.Fatalf("unexpected sample reports: %+v", got)
	}
}

func TestPoolObservationFixture(t *testing.T) {
	dsn := os.Getenv("CHATNET_VERSIONED_MIGRATION_FIXTURE_URL")
	if dsn == "" {
		t.Skip("dedicated marked PostgreSQL fixture not configured")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || !fixtureDatabaseName.MatchString(cfg.ConnConfig.Database) || len(cfg.ConnConfig.RuntimeParams) != 0 {
		t.Fatal("explicit local fixture required")
	}
	for _, fallback := range cfg.ConnConfig.Fallbacks {
		if fallback.Host != cfg.ConnConfig.Host || fallback.Port != cfg.ConnConfig.Port {
			t.Fatal("wrong fixture fallback")
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	cfg.MaxConns = 1
	cfg.MinConns = 0
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	var actual, marker string
	if err := pool.QueryRow(ctx, "SELECT pg_catalog.current_database(), COALESCE(pg_catalog.shobj_description(oid,'pg_database'),'') FROM pg_catalog.pg_database WHERE datname=pg_catalog.current_database()").Scan(&actual, &marker); err != nil || actual != cfg.ConnConfig.Database || marker != fixtureMarker {
		t.Fatal("explicit fixture marker required")
	}
	conn, err := pool.Acquire(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() {
		if conn != nil {
			conn.Release()
		}
	}()
	before := observePool(pool)
	if before.acquired != 1 || before.idle != 0 || before.max != 1 {
		t.Fatalf("unexpected held pool: %+v", before)
	}
	short, stop := context.WithTimeout(ctx, 50*time.Millisecond)
	extra, err := pool.Acquire(short)
	stop()
	if err == nil {
		extra.Release()
		t.Fatal("contended acquire unexpectedly succeeded")
	}
	blocked := observePool(pool)
	if blocked.acquired != 1 || blocked.canceledCount != before.canceledCount+1 || blocked.acquireCount != before.acquireCount {
		t.Fatalf("canceled acquisition accounting: before=%+v after=%+v", before, blocked)
	}
	conn.Release()
	conn = nil
	conn, err = pool.Acquire(ctx)
	if err != nil {
		t.Fatal(err)
	}
	conn.Release()
	conn = nil
	after := observePool(pool)
	if after.acquired != 0 || after.idle != 1 || after.acquireCount != blocked.acquireCount+1 || after.canceledCount != blocked.canceledCount || after.acquireMicros < blocked.acquireMicros {
		t.Fatalf("pool recovery accounting: blocked=%+v after=%+v", blocked, after)
	}
	t.Logf("pool sample before=%+v blocked=%+v after=%+v", before, blocked, after)
}
