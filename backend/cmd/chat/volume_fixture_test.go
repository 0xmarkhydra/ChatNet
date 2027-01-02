package main

import (
	"context"
	"errors"
	"net/netip"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func parseChatVolumeFixtureConfig(dsn string) (*pgxpool.Config, error) {
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, errors.New("invalid disposable database configuration")
	}
	loopback := func(host string) bool {
		addr, err := netip.ParseAddr(host)
		return err == nil && addr.IsLoopback()
	}
	conn := cfg.ConnConfig
	if !loopback(conn.Host) || (conn.Database != "chatnet_it" &&
		(!strings.HasPrefix(conn.Database, "test_") || len(conn.Database) == len("test_"))) {
		return nil, errors.New("volume fixture requires loopback and a disposable database")
	}
	for _, fallback := range conn.Fallbacks {
		if !loopback(fallback.Host) {
			return nil, errors.New("volume fixture fallback must remain loopback")
		}
	}
	return cfg, nil
}

// These volume tests exercise PostgreSQL only. Isolate the rows in a unique
// schema so teardown does not run tens of thousands of foreign-key cascades.
// Never use this helper for Redis-keyed fixtures without separate key isolation.
func newChatVolumeFixturePool(t testing.TB, tracer pgx.QueryTracer) *pgxpool.Pool {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	cfg, err := parseChatVolumeFixtureConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	var actualDB string
	if err = admin.QueryRow(ctx, "SELECT current_database()").Scan(&actualDB); err != nil || actualDB != cfg.ConnConfig.Database {
		admin.Close()
		t.Fatal("volume fixture database mismatch")
	}
	schema := "chat_volume_" + strings.ReplaceAll(uuid.NewString(), "-", "")
	ident := pgx.Identifier{schema}.Sanitize()
	if _, err = admin.Exec(ctx, "CREATE SCHEMA "+ident); err != nil {
		admin.Close()
		t.Fatal(err)
	}
	var db *pgxpool.Pool
	t.Cleanup(func() {
		if db != nil {
			db.Close()
		}
		defer admin.Close()
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		if _, err := admin.Exec(cleanup, "DROP SCHEMA "+ident+" CASCADE"); err != nil {
			t.Errorf("drop owned chat volume fixture schema: %v", err)
		}
	})
	local := cfg.Copy()
	local.ConnConfig.RuntimeParams["search_path"] = schema
	local.ConnConfig.Tracer = tracer
	db, err = pgxpool.NewWithConfig(ctx, local)
	if err != nil {
		t.Fatal(err)
	}
	var actual string
	if err = db.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
		t.Fatal("chat volume fixture must use its owned schema")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	return db
}

func TestChatVolumeFixtureSchemaIsolation(t *testing.T) {
	first := newChatVolumeFixturePool(t, nil)
	// Start assertion budgets after fixture setup and teardown.
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	const insert = "INSERT INTO users(email,username,password_hash,display_name) VALUES('chat-volume-isolation@example.invalid','chat_volume_isolation','!',$1) RETURNING id"
	var firstID int64
	var firstSchema, secondSchema string
	if err := first.QueryRow(ctx, "SELECT current_schema()").Scan(&firstSchema); err != nil {
		t.Fatal(err)
	}
	if err := first.QueryRow(ctx, insert, "first").Scan(&firstID); err != nil {
		t.Fatal(err)
	}
	read := func(t *testing.T, ctx context.Context, db *pgxpool.Pool, want string) {
		t.Helper()
		var display string
		if err := db.QueryRow(ctx, "SELECT display_name FROM users WHERE id=$1", firstID).Scan(&display); err != nil || display != want {
			t.Fatal("fixture row crossed schema boundaries")
		}
	}
	t.Run("same logical identity", func(t *testing.T) {
		second := newChatVolumeFixturePool(t, nil)
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		if err := second.QueryRow(ctx, "SELECT current_schema()").Scan(&secondSchema); err != nil || secondSchema == firstSchema {
			t.Fatal("fixtures share schema")
		}
		var count int
		if err := second.QueryRow(ctx, "SELECT count(*) FROM users WHERE username='chat_volume_isolation'").Scan(&count); err != nil || count != 0 {
			t.Fatal("first fixture leaked into second")
		}
		var secondID int64
		if err := second.QueryRow(ctx, insert, "second").Scan(&secondID); err != nil || secondID != firstID {
			t.Fatal("independent fixture IDs not comparable")
		}
		read(t, ctx, first, "first")
		read(t, ctx, second, "second")
	})
	cleanupCtx, cleanupCancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cleanupCancel()
	var remaining int
	if err := first.QueryRow(cleanupCtx, "SELECT count(*) FROM pg_namespace WHERE nspname=$1", secondSchema).Scan(&remaining); err != nil || remaining != 0 {
		t.Fatal("second fixture schema not removed")
	}
	read(t, cleanupCtx, first, "first")
}

func TestChatVolumeFixtureConfig(t *testing.T) {
	for _, tc := range []struct {
		name string
		dsn  string
		ok   bool
	}{
		{"ci", "postgres://fixture@127.0.0.1/test_d?sslmode=disable", true},
		{"legacy CI", "postgres://fixture@127.0.0.1/chatnet_it?sslmode=disable", true},
		{"isolated named", "postgres://fixture@127.0.0.1/test_volume?sslmode=disable", true},
		{"ipv6 loopback", "postgres://fixture@[::1]/test_d?sslmode=disable", true},
		{"local TLS fallback", "postgres://fixture@127.0.0.1/test_d?sslmode=prefer", true},
		{"default database", "postgres://fixture@127.0.0.1/postgres?sslmode=disable", false},
		{"empty suffix", "postgres://fixture@127.0.0.1/test_?sslmode=disable", false},
		{"nonloopback", "postgres://fixture@db.example.invalid/test_d?sslmode=disable", false},
		{"nonloopback fallback", "postgres://fixture@127.0.0.1,db.example.invalid/test_d?sslmode=disable", false},
		{"invalid URL", "postgres://fixture@127.0.0.1:invalid/test_d", false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			cfg, err := parseChatVolumeFixtureConfig(tc.dsn)
			if (err == nil) != tc.ok || (cfg != nil) != tc.ok {
				t.Fatalf("unexpected fixture acceptance: ok=%t", err == nil)
			}
		})
	}
}
