package database

import (
	"context"
	"os"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// This intentionally requires a separately provisioned, empty, marked
// disposable fixture. Never use the shared application integration database.
func TestVersionedMigrationFixtureAtomicConcurrent(t *testing.T) {
	dsn := os.Getenv("CHATNET_VERSIONED_MIGRATION_FIXTURE_URL")
	if dsn == "" {
		t.Skip("dedicated versioned migration fixture not configured")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid dedicated fixture configuration")
	}
	conn := cfg.ConnConfig
	if conn.Host != "127.0.0.1" || !fixtureDatabaseName.MatchString(conn.Database) || len(conn.RuntimeParams) != 0 {
		t.Fatal("dedicated loopback test database required")
	}
	for _, fallback := range conn.Fallbacks {
		if fallback.Host != conn.Host || fallback.Port != conn.Port {
			t.Fatal("unexpected fallback destination")
		}
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	cfg.MaxConns = 2
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal("cannot initialize isolated fixture")
	}
	defer pool.Close()
	var actual, marker string
	if err := pool.QueryRow(ctx, "SELECT pg_catalog.current_database(), COALESCE(pg_catalog.shobj_description(oid,'pg_database'),'') FROM pg_catalog.pg_database WHERE datname=pg_catalog.current_database()").Scan(&actual, &marker); err != nil || actual != conn.Database || marker != fixtureMarker {
		t.Fatal("explicit fixture marker required")
	}
	assertEmpty := func() {
		t.Helper()
		var objects int
		var ledger bool
		if err := pool.QueryRow(ctx, "SELECT (SELECT count(*) FROM pg_catalog.pg_class WHERE relnamespace='public'::regnamespace), to_regclass('public.chatnet_fixture_migration_ledger') IS NOT NULL").Scan(&objects, &ledger); err != nil {
			t.Fatal(err)
		}
		if objects != 0 || ledger {
			t.Fatalf("expected empty public schema, objects=%d ledger=%t", objects, ledger)
		}
	}
	assertEmpty()
	if got, err := VerifyVersionedFixture(ctx, pool); err == nil || !strings.Contains(err.Error(), "versioned fixture ledger missing") || got != (FixtureMigrationResult{}) {
		t.Fatalf("fresh verify must fail without applying: result=%+v err=%v", got, err)
	}
	assertEmpty()
	// Inject a failing statement into a copy of the registry in this test binary
	// only. No runtime switch or production migration is modified.
	func() {
		original := sharedMigrationRegistry
		defer func() { sharedMigrationRegistry = original }()
		sharedMigrationRegistry = append([]migrationSource(nil), original...)
		sharedMigrationRegistry[40].sql = "SELECT CAST('intentional fixture failure' AS integer)"
		result, err := MigrateVersionedFixture(ctx, pool)
		if err == nil || !strings.Contains(err.Error(), "migration shared/41:") || result != (FixtureMigrationResult{}) {
			t.Fatalf("expected migration failure at shared/41, result=%+v err=%v", result, err)
		}
	}()
	assertEmpty()

	// Both invocations start on the same empty DB. The advisory lock must
	// serialize them and the second must observe the committed full history.
	type outcome struct {
		result FixtureMigrationResult
		err    error
	}
	start := make(chan struct{})
	results := make(chan outcome, 2)
	for i := 0; i < 2; i++ {
		go func() {
			<-start
			result, err := MigrateVersionedFixture(ctx, pool)
			results <- outcome{result, err}
		}()
	}
	close(start)
	applied := make([]int, 0, 2)
	for i := 0; i < 2; i++ {
		got := <-results
		if got.err != nil || got.result.Recorded != len(MigrationManifest()) {
			t.Errorf("runner result=%+v err=%v", got.result, got.err)
		}
		applied = append(applied, got.result.Applied)
	}
	if t.Failed() {
		t.FailNow()
	}
	sort.Ints(applied)
	if applied[0] != 0 || applied[1] != len(MigrationManifest()) {
		t.Fatalf("unexpected concurrent application counts: %v", applied)
	}
	var rows, distinct int
	if err := pool.QueryRow(ctx, "SELECT count(*), count(DISTINCT (lane,ordinal)) FROM public.chatnet_fixture_migration_ledger").Scan(&rows, &distinct); err != nil || rows != len(MigrationManifest()) || distinct != rows {
		t.Fatalf("ledger rows=%d distinct=%d err=%v", rows, distinct, err)
	}
	var id int64
	if err := pool.QueryRow(ctx, "INSERT INTO public.users(email,username,password_hash,display_name) VALUES('migration-c03-fixture@example.invalid','migration_c03_fixture','!','Synthetic migration marker') RETURNING id").Scan(&id); err != nil {
		t.Fatal(err)
	}
	verified, err := VerifyVersionedFixture(ctx, pool)
	if err != nil || verified.Applied != 0 || verified.Recorded != rows {
		t.Fatalf("read-only verification: result=%+v err=%v", verified, err)
	}
	got, err := MigrateVersionedFixture(ctx, pool)
	if err != nil || got.Applied != 0 || got.Recorded != rows {
		t.Fatalf("repeat result=%+v err=%v", got, err)
	}
	var preserved bool
	if err := pool.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM public.users WHERE id=$1 AND username='migration_c03_fixture' AND display_name='Synthetic migration marker')", id).Scan(&preserved); err != nil || !preserved {
		t.Fatalf("synthetic row not preserved: %v, %v", preserved, err)
	}
	var originalChecksum string
	if err := pool.QueryRow(ctx, "SELECT checksum FROM public.chatnet_fixture_migration_ledger WHERE lane='shared' AND ordinal=1").Scan(&originalChecksum); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, "UPDATE public.chatnet_fixture_migration_ledger SET checksum=repeat('0',64) WHERE lane='shared' AND ordinal=1"); err != nil {
		t.Fatal(err)
	}
	if got, err := VerifyVersionedFixture(ctx, pool); err == nil || !strings.Contains(err.Error(), "fixture ledger mismatch") || got != (FixtureMigrationResult{}) {
		t.Fatalf("mismatched read-only verification result=%+v err=%v", got, err)
	}
	var checksum string
	if err := pool.QueryRow(ctx, "SELECT checksum FROM public.chatnet_fixture_migration_ledger WHERE lane='shared' AND ordinal=1").Scan(&checksum); err != nil || checksum != strings.Repeat("0", 64) {
		t.Fatalf("verification changed synthetic ledger: %v", err)
	}
	if _, err := pool.Exec(ctx, "UPDATE public.chatnet_fixture_migration_ledger SET checksum=$1 WHERE lane='shared' AND ordinal=1", originalChecksum); err != nil {
		t.Fatal(err)
	}
	if got, err := VerifyVersionedFixture(ctx, pool); err != nil || got.Applied != 0 || got.Recorded != rows {
		t.Fatalf("verification after fixture repair result=%+v err=%v", got, err)
	}
	t.Logf("rollback left no objects; concurrent applied=%v; %d unique entries; repeat=0; marker preserved; read-only verify rejects missing/mismatch", applied, rows)
}
