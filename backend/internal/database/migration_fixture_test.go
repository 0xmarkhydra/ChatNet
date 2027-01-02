package database

import (
	"errors"
	"os"
	"slices"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Validate the complete connection configuration before creating a pool. The
// CI fixture uses test_d, and local isolated fixtures may use test_*.
func parseMigrationFixtureConfig(dsn string, allowedDatabases ...string) (*pgxpool.Config, error) {
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, errors.New("invalid disposable database configuration")
	}
	conn := cfg.ConnConfig
	if conn.Host != "127.0.0.1" ||
		(conn.Database != "chatnet_it" && (!strings.HasPrefix(conn.Database, "test_") || len(conn.Database) == len("test_"))) {
		return nil, errors.New("migration fixture requires loopback and a disposable database")
	}
	if len(allowedDatabases) > 0 && !slices.Contains(allowedDatabases, conn.Database) {
		return nil, errors.New("migration fixture database is outside the test allowlist")
	}
	for _, fallback := range conn.Fallbacks {
		if fallback.Host != "127.0.0.1" {
			return nil, errors.New("migration fixture fallback must remain loopback")
		}
	}
	return cfg, nil
}

func migrationFixtureConfig(t *testing.T, allowedDatabases ...string) *pgxpool.Config {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := parseMigrationFixtureConfig(dsn, allowedDatabases...)
	if err != nil {
		t.Fatal(err)
	}
	return cfg
}

func TestMigrationFixtureConfig(t *testing.T) {
	for _, tc := range []struct {
		name string
		dsn  string
		ok   bool
	}{
		{"ci", "postgres://fixture@127.0.0.1/test_d?sslmode=disable", true},
		{"legacy CI", "postgres://fixture@127.0.0.1/chatnet_it?sslmode=disable", true},
		{"local named fixture", "postgres://fixture@127.0.0.1/test_migration_lab?sslmode=disable", true},
		{"local TLS fallback", "postgres://fixture@127.0.0.1/test_d?sslmode=prefer", true},
		{"default database", "postgres://fixture@127.0.0.1/postgres?sslmode=disable", false},
		{"nonfixture database", "postgres://fixture@127.0.0.1/chatnet?sslmode=disable", false},
		{"empty fixture suffix", "postgres://fixture@127.0.0.1/test_?sslmode=disable", false},
		{"nonloopback host", "postgres://fixture@db.example.invalid/test_d?sslmode=disable", false},
		{"nonloopback fallback", "postgres://fixture@127.0.0.1,db.example.invalid/test_d?sslmode=disable", false},
		{"invalid URL", "postgres://fixture@127.0.0.1:invalid/test_d", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cfg, err := parseMigrationFixtureConfig(tc.dsn)
			if (err == nil) != tc.ok || (cfg != nil) != tc.ok {
				t.Fatalf("unexpected fixture acceptance: ok=%t", err == nil)
			}
		})
	}
}

func TestMigrationFixtureConfigExplicitAllowlist(t *testing.T) {
	for _, tc := range []struct {
		name string
		dsn  string
		ok   bool
	}{
		{"test_d", "postgres://fixture@127.0.0.1/test_d?sslmode=disable", true},
		{"chatnet_it", "postgres://fixture@127.0.0.1/chatnet_it?sslmode=disable", true},
		{"other fixture", "postgres://fixture@127.0.0.1/test_other?sslmode=disable", false},
		{"remote fallback", "postgres://fixture@127.0.0.1,db.example.invalid/test_d?sslmode=disable", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cfg, err := parseMigrationFixtureConfig(tc.dsn, "test_d", "chatnet_it")
			if (err == nil) != tc.ok || (cfg != nil) != tc.ok {
				t.Fatalf("unexpected allowlist acceptance: ok=%t", err == nil)
			}
		})
	}
}
