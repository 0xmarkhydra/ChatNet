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

	// A recorded fixture can be verified without waiting for normal application
	// row writes. Keep one transaction open while the second pool connection
	// verifies/repeats the migration; check both commit and rollback outcomes.
	t.Run("recorded_history_with_live_writes", func(t *testing.T) {
		var before, after string
		const ledgerSnapshot = "SELECT jsonb_agg(to_jsonb(l) ORDER BY lane,ordinal)::text FROM public.chatnet_fixture_migration_ledger l"
		if err := pool.QueryRow(ctx, ledgerSnapshot).Scan(&before); err != nil {
			t.Fatal(err)
		}
		for _, commit := range []bool{true, false} {
			func() {
				tx, err := pool.Begin(ctx)
				if err != nil {
					t.Fatal(err)
				}
				defer tx.Rollback(ctx)
				label := "committed synthetic write"
				if !commit {
					label = "rolled back synthetic write"
				}
				if _, err := tx.Exec(ctx, "UPDATE public.users SET display_name=$1 WHERE id=$2", label, id); err != nil {
					t.Fatal(err)
				}
				eventKey := "00000000-0000-4000-8000-000000000021"
				if !commit {
					eventKey = "00000000-0000-4000-8000-000000000022"
				}
				if _, err := tx.Exec(ctx, "INSERT INTO public.realtime_outbox(event_key,event_type,recipients) VALUES($1,'fixture.d02',ARRAY[$2]::bigint[])", eventKey, id); err != nil {
					t.Fatal(err)
				}
				for _, operation := range []struct {
					name string
					run  func(context.Context, *pgxpool.Pool) (FixtureMigrationResult, error)
				}{{"verify", VerifyVersionedFixture}, {"repeat", MigrateVersionedFixture}} {
					checkCtx, stop := context.WithTimeout(ctx, 10*time.Second)
					started := time.Now()
					got, err := operation.run(checkCtx, pool)
					stop()
					if err != nil || got.Applied != 0 || got.Recorded != rows {
						t.Fatalf("%s with pending writer: result=%+v err=%v", operation.name, got, err)
					}
					t.Logf("%s while writer open, duration=%s", operation.name, time.Since(started))
				}
				var visible int
				if err := pool.QueryRow(ctx, "SELECT count(*) FROM public.realtime_outbox WHERE event_key=$1", eventKey).Scan(&visible); err != nil || visible != 0 {
					t.Fatalf("pending event visible to separate transaction: count=%d err=%v", visible, err)
				}
				if commit {
					err = tx.Commit(ctx)
				} else {
					err = tx.Rollback(ctx)
				}
				if err != nil {
					t.Fatal(err)
				}
			}()
		}
		var display string
		var events, linked int
		if err := pool.QueryRow(ctx, "SELECT display_name FROM public.users WHERE id=$1", id).Scan(&display); err != nil || display != "committed synthetic write" {
			t.Fatalf("committed user changed or rollback escaped: %q, %v", display, err)
		}
		if err := pool.QueryRow(ctx, "SELECT count(*), count(*) FILTER (WHERE event_key='00000000-0000-4000-8000-000000000021' AND recipients=ARRAY[$1]::bigint[]) FROM public.realtime_outbox WHERE event_type='fixture.d02'", id).Scan(&events, &linked); err != nil || events != 1 || linked != 1 {
			t.Fatalf("expected exact committed outbox event: events=%d linked=%d err=%v", events, linked, err)
		}
		if err := pool.QueryRow(ctx, ledgerSnapshot).Scan(&after); err != nil || before != after {
			t.Fatalf("recorded migration history changed during live writes: %v", err)
		}
		t.Log("live writer commit and rollback preserved exact user/outbox/ledger")
	})
	// In this dedicated disposable fixture, simulate an older/incomplete ledger,
	// an unknown newer ledger entry, and path drift. Neither runner may infer,
	// repair, replay, or mutate any recorded history on these inputs.
	t.Run("incompatible_history_is_never_repaired", func(t *testing.T) {
		const snapshotSQL = `SELECT jsonb_build_object(
   'ledger',(SELECT jsonb_agg(to_jsonb(l) ORDER BY lane,ordinal) FROM public.chatnet_fixture_migration_ledger l),
   'user',(SELECT to_jsonb(u) FROM public.users u WHERE id=$1),
   'outbox',(SELECT jsonb_agg(to_jsonb(o) ORDER BY id) FROM public.realtime_outbox o WHERE event_type='fixture.d02'),
   'relations',(SELECT jsonb_agg(jsonb_build_array(relname,relkind) ORDER BY relname,relkind) FROM pg_catalog.pg_class WHERE relnamespace='public'::regnamespace),
   'sequences',(SELECT jsonb_agg(to_jsonb(s) ORDER BY sequencename) FROM pg_catalog.pg_sequences s WHERE schemaname='public'))::text`
		snapshot := func(t *testing.T) string {
			t.Helper()
			var value string
			if err := pool.QueryRow(ctx, snapshotSQL, id).Scan(&value); err != nil {
				t.Fatal(err)
			}
			return value
		}
		exec := func(t *testing.T, q string, args ...any) {
			t.Helper()
			tag, err := pool.Exec(ctx, q, args...)
			if err != nil || tag.RowsAffected() != 1 {
				t.Fatalf("fixture ledger mutation: rows=%d err=%v", tag.RowsAffected(), err)
			}
		}
		manifest := MigrationManifest()
		last := manifest[len(manifest)-1]
		var appliedAt time.Time
		if err := pool.QueryRow(ctx, "SELECT applied_at FROM public.chatnet_fixture_migration_ledger WHERE lane=$1 AND ordinal=$2", last.Lane, last.Ordinal).Scan(&appliedAt); err != nil {
			t.Fatal(err)
		}
		good := snapshot(t)
		for _, tc := range []struct {
			name, reason    string
			mutate, restore func(*testing.T)
		}{
			{"missing_tail", "fixture ledger incomplete or unknown", func(t *testing.T) {
				exec(t, "DELETE FROM public.chatnet_fixture_migration_ledger WHERE lane=$1 AND ordinal=$2", last.Lane, last.Ordinal)
			}, func(t *testing.T) {
				exec(t, "INSERT INTO public.chatnet_fixture_migration_ledger(lane,ordinal,path,checksum,applied_at) VALUES($1,$2,$3,$4,$5)", last.Lane, last.Ordinal, last.Path, last.SHA256, appliedAt)
			}},
			{"unknown_future_tail", "fixture ledger incomplete or unknown", func(t *testing.T) {
				exec(t, "INSERT INTO public.chatnet_fixture_migration_ledger(lane,ordinal,path,checksum) VALUES($1,$2,'fixture-only-unknown.sql',repeat('0',64))", last.Lane, last.Ordinal+1)
			}, func(t *testing.T) {
				exec(t, "DELETE FROM public.chatnet_fixture_migration_ledger WHERE lane=$1 AND ordinal=$2 AND path='fixture-only-unknown.sql'", last.Lane, last.Ordinal+1)
			}},
			{"changed_path", "fixture ledger mismatch", func(t *testing.T) {
				exec(t, "UPDATE public.chatnet_fixture_migration_ledger SET path='fixture-only-different.sql' WHERE lane=$1 AND ordinal=$2", last.Lane, last.Ordinal)
			}, func(t *testing.T) {
				exec(t, "UPDATE public.chatnet_fixture_migration_ledger SET path=$3 WHERE lane=$1 AND ordinal=$2", last.Lane, last.Ordinal, last.Path)
			}},
		} {
			t.Run(tc.name, func(t *testing.T) {
				tc.mutate(t)
				bad := snapshot(t)
				if bad == good {
					t.Fatal("fixture mutation not observed")
				}
				for _, op := range []struct {
					name string
					run  func(context.Context, *pgxpool.Pool) (FixtureMigrationResult, error)
				}{{"verify", VerifyVersionedFixture}, {"apply", MigrateVersionedFixture}} {
					got, err := op.run(ctx, pool)
					if err == nil || !strings.Contains(err.Error(), tc.reason) || got != (FixtureMigrationResult{}) {
						t.Fatalf("%s accepted mismatched history result=%+v err=%v", op.name, got, err)
					}
					if after := snapshot(t); after != bad {
						t.Fatalf("%s changed fixture history or sampled data/schema metadata", op.name)
					}
				}
				tc.restore(t)
				if restored := snapshot(t); restored != good {
					t.Fatal("fixture-only restoration did not match original snapshot")
				}
				got, err := VerifyVersionedFixture(ctx, pool)
				if err != nil || got.Applied != 0 || got.Recorded != len(manifest) {
					t.Fatalf("restored fixture result=%+v err=%v", got, err)
				}
			})
			if t.Failed() {
				return
			}
		}
		t.Log("incompatible history: 6 denials, exact fixture snapshot unchanged; explicit fixture restoration verified")
	})
	t.Logf("rollback left no objects; concurrent applied=%v; %d unique entries; repeat=0; marker preserved; read-only verify rejects missing/mismatch", applied, rows)
}
