package database

import (
	"context"
	"errors"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

func TestPoolConfigBudget(t *testing.T) {
	for _, dsn := range []string{"postgres://u@localhost/db", "postgres://u@localhost/db?pool_max_conns=80&pool_min_conns=10&pool_max_conn_lifetime=1h&pool_max_conn_idle_time=20m"} {
		cfg, err := poolConfig(dsn)
		if err != nil {
			t.Fatal(err)
		}
		if cfg.MaxConns != 20 || cfg.MinConns != 2 || cfg.MaxConnLifetime != 30*time.Minute || cfg.MaxConnIdleTime != 5*time.Minute {
			t.Fatal("unexpected connection budget or lifetime")
		}
	}
}

func openPoolFixture(t *testing.T) (context.Context, *pgxpool.Pool) {
	t.Helper()
	// Keep pool lifecycle tests off the shared integration database.
	dsn := os.Getenv("CHATNET_TEST_POOL_DATABASE_URL")
	if dsn == "" {
		t.Skip("dedicated PostgreSQL pool fixture required")
	}
	cfg, err := parseMigrationFixtureConfig(dsn, "test_pool_budget")
	if err != nil || len(cfg.ConnConfig.Fallbacks) != 0 {
		t.Fatal("requires dedicated local fixture")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	t.Cleanup(cancel)
	pool, err := Open(ctx, dsn)
	if err != nil {
		t.Fatal("fixture open failed")
	}
	t.Cleanup(pool.Close)
	var databaseName string
	if err := pool.QueryRow(ctx, "SELECT current_database()").Scan(&databaseName); err != nil || databaseName != "test_pool_budget" {
		t.Fatal("unexpected fixture database")
	}
	return ctx, pool
}

func TestPoolBudgetAndCancellationIntegration(t *testing.T) {
	ctx, pool := openPoolFixture(t)
	if pool.Config().MaxConns != 20 || pool.Config().MinConns != 2 {
		t.Fatal("unexpected configured budget")
	}
	for round := 0; round < 3; round++ {
		held := make([]func(), 0, 20)
		func() {
			defer func() {
				for _, release := range held {
					release()
				}
			}()
			for i := 0; i < 20; i++ {
				conn, err := pool.Acquire(ctx)
				if err != nil {
					t.Fatal(err)
				}
				held = append(held, conn.Release)
			}
			if pool.Stat().AcquiredConns() != 20 || pool.Stat().TotalConns() != 20 {
				t.Fatal("pool budget not reached")
			}
			before := pool.Stat().CanceledAcquireCount()
			timeout, stop := context.WithTimeout(ctx, 100*time.Millisecond)
			started := time.Now()
			extra, err := pool.Acquire(timeout)
			acquireElapsed := time.Since(started)
			stop()
			if extra != nil {
				extra.Release()
				t.Fatal("acquired beyond budget")
			}
			if !errors.Is(err, context.DeadlineExceeded) {
				t.Fatal("expected bounded acquisition timeout", err)
			}
			if pool.Stat().CanceledAcquireCount() != before+1 {
				t.Fatal("canceled acquire not counted")
			}
			recoveryStarted := time.Now()
			held[19]()
			held = held[:19]
			var value int
			if err := pool.QueryRow(ctx, "SELECT 1").Scan(&value); err != nil || value != 1 {
				t.Fatal("released slot did not recover", err)
			}
			t.Logf("round=%d acquire_timeout=%s recovery=%s max=%d canceled=%d", round, acquireElapsed, time.Since(recoveryStarted), pool.Stat().MaxConns(), pool.Stat().CanceledAcquireCount())
		}()
		if pool.Stat().AcquiredConns() != 0 || pool.Stat().TotalConns() > 20 {
			t.Fatal("pool not returned to idle")
		}
	}
}

func TestPoolConfigTurnsOffJITUnlessTheURLSetsIt(t *testing.T) {
	for url, want := range map[string]string{
		"postgres://u@localhost/db":        "off",
		"postgres://u@localhost/db?jit=on": "on",
	} {
		cfg, err := poolConfig(url)
		if err != nil {
			t.Fatal(err)
		}
		if got := cfg.ConnConfig.RuntimeParams["jit"]; got != want {
			t.Fatalf("%s: jit=%q want %q", url, got, want)
		}
	}
}

func TestPoolQueryCancellationIntegration(t *testing.T) {
	ctx, pool := openPoolFixture(t)
	for i := 0; i < 3; i++ {
		before := pool.Stat().CanceledAcquireCount()
		work, stop := context.WithTimeout(ctx, 50*time.Millisecond)
		started := time.Now()
		_, err := pool.Exec(work, "SELECT pg_sleep(0.5)")
		elapsed := time.Since(started)
		stop()
		if !errors.Is(err, context.DeadlineExceeded) {
			t.Fatal("active query did not respect deadline", err)
		}
		if pool.Stat().CanceledAcquireCount() != before {
			t.Fatal("unexpected acquisition cancellation")
		}
		var value int
		if err := pool.QueryRow(ctx, "SELECT 1").Scan(&value); err != nil || value != 1 {
			t.Fatal("query after cancellation failed", err)
		}
		// pgx destroys canceled connections asynchronously, including their
		// underlying socket cleanup. Require bounded convergence, not an
		// instantaneous snapshot of a resource still being destroyed.
		initial := pool.Stat()
		if initial.TotalConns() > 20 {
			t.Fatalf("pool exceeded budget: total=%d", initial.TotalConns())
		}
		settleStarted := time.Now()
		settle, stopSettle := context.WithTimeout(ctx, 5*time.Second)
		ticker := time.NewTicker(10 * time.Millisecond)
		for {
			stat := pool.Stat()
			if stat.TotalConns() > 20 {
				ticker.Stop()
				stopSettle()
				t.Fatalf("pool exceeded budget: total=%d", stat.TotalConns())
			}
			if stat.AcquiredConns() == 0 {
				break
			}
			select {
			case <-settle.Done():
				ticker.Stop()
				stopSettle()
				t.Fatalf("pool did not settle: acquired=%d constructing=%d total=%d", stat.AcquiredConns(), stat.ConstructingConns(), stat.TotalConns())
			case <-ticker.C:
			}
		}
		ticker.Stop()
		stopSettle()
		t.Logf("round=%d active-query deadline=%s immediate_acquired=%d constructing=%d total=%d settle=%s", i, elapsed, initial.AcquiredConns(), initial.ConstructingConns(), initial.TotalConns(), time.Since(settleStarted))
	}
}
