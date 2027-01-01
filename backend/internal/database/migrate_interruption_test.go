package database

import (
	"context"
	"os"
	"sync/atomic"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type interruptedMigrationTrace struct {
	cancel context.CancelFunc
	hit    atomic.Bool
}

func (trace *interruptedMigrationTrace) TraceQueryStart(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryStartData) context.Context {
	// Interrupt deterministically near the end of the migration transaction,
	// rather than relying on a sleep or cancelling an arbitrary active query.
	if data.SQL == contactSyncBatchSQL && trace.hit.CompareAndSwap(false, true) {
		trace.cancel()
	}
	return ctx
}

func (*interruptedMigrationTrace) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

func TestMigrateInterruptedTransactionRecovers(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || (cfg.ConnConfig.Database != "test_d" && cfg.ConnConfig.Database != "chatnet_it") {
		t.Fatal("migration interruption fixture requires local test_d or chatnet_it")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close()
	schema := "migration_interrupt_" + uuid.NewString()[:8]
	identifier := pgx.Identifier{schema}.Sanitize()
	if _, err := admin.Exec(ctx, "CREATE SCHEMA "+identifier); err != nil {
		t.Fatal(err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		if _, err := admin.Exec(cleanup, "DROP SCHEMA "+identifier+" CASCADE"); err != nil {
			t.Errorf("drop owned fixture schema: %v", err)
		}
	}()

	interrupted, stop := context.WithCancel(ctx)
	defer stop()
	trace := &interruptedMigrationTrace{cancel: stop}
	isolated := cfg.Copy()
	isolated.ConnConfig.RuntimeParams["search_path"] = schema
	isolated.ConnConfig.Tracer = trace
	pool, err := pgxpool.NewWithConfig(ctx, isolated)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	var actual string
	if err := pool.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
		t.Fatal("migration pool is not scoped to its owned schema")
	}

	if err := Migrate(interrupted, pool); err == nil || !trace.hit.Load() {
		t.Fatalf("expected interruption at migration 112: hit=%v err=%v", trace.hit.Load(), err)
	}
	var objects int
	if err := admin.QueryRow(ctx, `SELECT
		(SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname=$1)
		+ (SELECT count(*) FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace WHERE n.nspname=$1)
		+ (SELECT count(*) FROM pg_type t JOIN pg_namespace n ON n.oid=t.typnamespace WHERE n.nspname=$1)`, schema).Scan(&objects); err != nil || objects != 0 {
		t.Fatalf("interrupted migration left schema objects: %d, %v", objects, err)
	}

	// Retry after the cancellation. The shared lock must be released and the
	// recovered schema must support both shared and chat-only migrations.
	if err := Migrate(ctx, pool); err != nil {
		t.Fatal(err)
	}
	if err := MigrateScheduledMessages(ctx, pool); err != nil {
		t.Fatal(err)
	}
	var exists bool
	if err := pool.QueryRow(ctx, `SELECT to_regclass('users') IS NOT NULL
		AND to_regclass('realtime_outbox') IS NOT NULL
		AND to_regclass('contact_sync_changes') IS NOT NULL
		AND to_regclass('scheduled_messages') IS NOT NULL
		AND to_regprocedure('enqueue_contact_changes(bigint[],bigint[],boolean)') IS NOT NULL`).Scan(&exists); err != nil || !exists {
		t.Fatalf("recovered migration schema incomplete: %v, %v", exists, err)
	}
	var userID int64
	if err := pool.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
		VALUES('migration-interruption@example.invalid','migration_interruption','!','Synthetic') RETURNING id`).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	var before []byte
	if err := pool.QueryRow(ctx, "SELECT to_jsonb(u) FROM users u WHERE id=$1", userID).Scan(&before); err != nil {
		t.Fatal(err)
	}
	if err := Migrate(ctx, pool); err != nil {
		t.Fatal(err)
	}
	if err := MigrateScheduledMessages(ctx, pool); err != nil {
		t.Fatal(err)
	}
	var unchanged bool
	if err := pool.QueryRow(ctx, "SELECT to_jsonb(u)=$2::jsonb FROM users u WHERE id=$1", userID, before).Scan(&unchanged); err != nil || !unchanged {
		t.Fatalf("repeat migration changed recovered fixture: %v, %v", unchanged, err)
	}
}
