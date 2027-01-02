package database

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"strings"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

const fixtureLedger = "public.chatnet_fixture_migration_ledger"
const fixtureMarker = "chatnet-disposable-migration-fixture"

var fixtureDatabaseName = regexp.MustCompile(`^test_[A-Za-z0-9_]+$`)

type FixtureMigrationResult struct {
	Applied  int `json:"applied"`
	Recorded int `json:"recorded"`
}

// MigrateVersionedFixture tracks the fixed historical plan in a fresh,
// explicitly marked disposable database. It is NOT a deployment runner.
func MigrateVersionedFixture(ctx context.Context, pool *pgxpool.Pool) (FixtureMigrationResult, error) {
	return runVersionedFixture(ctx, pool, false)
}

// VerifyVersionedFixture only inspects an existing, explicitly marked,
// disposable versioned fixture. It can never create or apply a migration.
func VerifyVersionedFixture(ctx context.Context, pool *pgxpool.Pool) (FixtureMigrationResult, error) {
	return runVersionedFixture(ctx, pool, true)
}

func runVersionedFixture(ctx context.Context, pool *pgxpool.Pool, verifyOnly bool) (FixtureMigrationResult, error) {
	if pool == nil {
		return FixtureMigrationResult{}, errors.New("fixture pool is nil")
	}
	cfg := pool.Config().ConnConfig
	if cfg.Host != "127.0.0.1" || !fixtureDatabaseName.MatchString(cfg.Database) || len(cfg.RuntimeParams) != 0 {
		return FixtureMigrationResult{}, errors.New("disposable loopback fixture configuration required")
	}
	for _, fallback := range cfg.Fallbacks {
		if fallback.Host != cfg.Host || fallback.Port != cfg.Port {
			return FixtureMigrationResult{}, errors.New("different fixture fallback destination")
		}
	}
	var result FixtureMigrationResult
	err := retryMigration(ctx, func() error {
		var err error
		result, err = migrateVersionedFixture(ctx, pool, cfg.Database, verifyOnly)
		return err
	})
	return result, err
}

func migrateVersionedFixture(ctx context.Context, pool *pgxpool.Pool, name string, verifyOnly bool) (FixtureMigrationResult, error) {
	manifest := MigrationManifest()
	options := pgx.TxOptions{}
	if verifyOnly {
		options.AccessMode = pgx.ReadOnly
	}
	tx, err := pool.BeginTx(ctx, options)
	if err != nil {
		return FixtureMigrationResult{}, err
	}
	defer tx.Rollback(ctx)
	var actual, marker string
	if err := tx.QueryRow(ctx, "SELECT pg_catalog.current_database(), COALESCE(pg_catalog.shobj_description(oid,'pg_database'),'') FROM pg_catalog.pg_database WHERE datname=pg_catalog.current_database()").Scan(&actual, &marker); err != nil || actual != name || marker != fixtureMarker {
		return FixtureMigrationResult{}, errors.New("database lacks explicit disposable migration fixture marker")
	}
	if _, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", "chatnet:schema-migrations"); err != nil {
		return FixtureMigrationResult{}, err
	}
	if _, err := tx.Exec(ctx, "SET LOCAL search_path = public"); err != nil {
		return FixtureMigrationResult{}, err
	}
	if _, err := tx.Exec(ctx, migrationLockTimeoutSQL); err != nil {
		return FixtureMigrationResult{}, err
	}
	var exists bool
	if err := tx.QueryRow(ctx, "SELECT to_regclass($1) IS NOT NULL", fixtureLedger).Scan(&exists); err != nil {
		return FixtureMigrationResult{}, err
	}
	if exists {
		if err := verifyFixtureHistory(ctx, tx, manifest); err != nil {
			return FixtureMigrationResult{}, err
		}
		if err := verifyFixtureContactFunction(ctx, tx); err != nil {
			return FixtureMigrationResult{}, err
		}
		if err := tx.Commit(ctx); err != nil {
			return FixtureMigrationResult{}, err
		}
		return FixtureMigrationResult{Recorded: len(manifest)}, nil
	}
	if verifyOnly {
		return FixtureMigrationResult{}, errors.New("versioned fixture ledger missing")
	}
	// Never infer that pre-existing objects represent this historical plan.
	var nonempty bool
	if err := tx.QueryRow(ctx, `SELECT
		EXISTS (SELECT 1 FROM pg_namespace WHERE nspname NOT IN ('public','information_schema') AND left(nspname,3) <> 'pg_')
		OR EXISTS (SELECT 1 FROM pg_class WHERE relnamespace='public'::regnamespace)
		OR EXISTS (SELECT 1 FROM pg_proc WHERE pronamespace='public'::regnamespace)
		OR EXISTS (SELECT 1 FROM pg_type WHERE typnamespace='public'::regnamespace)`).Scan(&nonempty); err != nil {
		return FixtureMigrationResult{}, err
	}
	if nonempty {
		return FixtureMigrationResult{}, errors.New("nonempty fixture without ledger: baseline adoption is not supported")
	}
	if _, err := tx.Exec(ctx, `CREATE TABLE public.chatnet_fixture_migration_ledger (
		lane text NOT NULL CHECK(lane IN ('shared','scheduled')),
		ordinal integer NOT NULL CHECK(ordinal > 0),
		path text NOT NULL,
		checksum text NOT NULL CHECK(length(checksum)=64),
		applied_at timestamptz NOT NULL DEFAULT now(),
		PRIMARY KEY(lane,ordinal), UNIQUE(lane,path)
	)`); err != nil {
		return FixtureMigrationResult{}, err
	}
	// Execute both historical lanes in order in a single fixture transaction.
	// A failed SQL statement cannot leave either partial schema or ledger.
	i := 0
	for _, lane := range [][]migrationSource{sharedMigrationRegistry, scheduledMigrationRegistry} {
		for _, step := range lane {
			entry := manifest[i]
			i++
			if _, err := tx.Exec(ctx, step.sql); err != nil {
				return FixtureMigrationResult{}, fmt.Errorf("migration %s/%d: %w", entry.Lane, entry.Ordinal, err)
			}
			if _, err := tx.Exec(ctx, "INSERT INTO public.chatnet_fixture_migration_ledger(lane,ordinal,path,checksum) VALUES($1,$2,$3,$4)", entry.Lane, entry.Ordinal, entry.Path, entry.SHA256); err != nil {
				return FixtureMigrationResult{}, err
			}
		}
	}
	if err := verifyFixtureContactFunction(ctx, tx); err != nil {
		return FixtureMigrationResult{}, err
	}
	if err := tx.Commit(ctx); err != nil {
		return FixtureMigrationResult{}, err
	}
	return FixtureMigrationResult{Applied: len(manifest), Recorded: len(manifest)}, nil
}

func verifyFixtureHistory(ctx context.Context, tx pgx.Tx, expected []MigrationEntry) error {
	rows, err := tx.Query(ctx, "SELECT lane,ordinal,path,checksum FROM public.chatnet_fixture_migration_ledger ORDER BY CASE lane WHEN 'shared' THEN 0 ELSE 1 END, ordinal")
	if err != nil {
		return err
	}
	defer rows.Close()
	var actual []MigrationEntry
	for rows.Next() {
		var entry MigrationEntry
		if err := rows.Scan(&entry.Lane, &entry.Ordinal, &entry.Path, &entry.SHA256); err != nil {
			return err
		}
		actual = append(actual, entry)
	}
	if err := rows.Err(); err != nil {
		return err
	}
	return compareFixtureHistory(actual, expected)
}

func compareFixtureHistory(actual, expected []MigrationEntry) error {
	if len(actual) != len(expected) {
		return errors.New("fixture ledger incomplete or unknown: baseline reconciliation required")
	}
	for i, entry := range expected {
		if actual[i] != entry {
			return fmt.Errorf("fixture ledger mismatch at %s/%d", entry.Lane, entry.Ordinal)
		}
	}
	return nil
}

// A known old startup migration replaces the body installed by migration 112.
// Check this specific postcondition; it is not a general schema drift audit.
func verifyFixtureContactFunction(ctx context.Context, tx pgx.Tx) error {
	_, body, found := strings.Cut(contactSyncBatchSQL, "$candidate$")
	expected, _, closed := strings.Cut(body, "$candidate$")
	if !found || !closed {
		return errors.New("invalid pinned contact migration body")
	}
	var actual string
	if err := tx.QueryRow(ctx, "SELECT prosrc FROM pg_proc WHERE oid=to_regprocedure('public.enqueue_contact_changes(bigint[],bigint[],boolean)')").Scan(&actual); err != nil ||
		strings.ReplaceAll(actual, "\r\n", "\n") != strings.ReplaceAll(expected, "\r\n", "\n") {
		return errors.New("fixture contact migration postcondition mismatch")
	}
	return nil
}
