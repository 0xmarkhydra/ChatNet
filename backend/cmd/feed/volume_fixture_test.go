package main

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Give each volume fixture its own schema. The fixture directly creates all
// its synthetic data, so dropping that schema avoids thousands of unrelated
// foreign-key cascade checks when cleaning a test, not application behavior.
func newVolumeFixturePool(t testing.TB, tracer pgx.QueryTracer) *pgxpool.Pool {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires test database")
	}
	ctx := context.Background()
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	schema := "volume_" + strings.ReplaceAll(uuid.NewString(), "-", "")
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
		cleanup, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		defer cancel()
		if _, err := admin.Exec(cleanup, "DROP SCHEMA "+ident+" CASCADE"); err != nil {
			t.Errorf("drop owned volume fixture schema: %v", err)
		}
	})
	cfg = cfg.Copy()
	cfg.ConnConfig.RuntimeParams["search_path"] = schema
	cfg.ConnConfig.Tracer = tracer
	db, err = pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	var actual string
	if err = db.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
		t.Fatal("volume fixture must use its owned schema")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	return db
}

// A fresh fixture may use the same logical identities as another fixture;
// closing one must neither expose nor remove the other's rows.
func TestVolumeFixtureSchemaIsolation(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	ctx := context.Background()
	var schemas [2]string
	const insert = "INSERT INTO users(email,username,password_hash,display_name) VALUES('volume-fixture@example.invalid','volume_fixture','!',$1)"
	t.Run("first", func(t *testing.T) {
		first := newVolumeFixturePool(t, nil)
		if err := first.QueryRow(ctx, "SELECT current_schema()").Scan(&schemas[0]); err != nil {
			t.Fatal(err)
		}
		if _, err := first.Exec(ctx, insert, "first"); err != nil {
			t.Fatal(err)
		}
		t.Run("second", func(t *testing.T) {
			second := newVolumeFixturePool(t, nil)
			if err := second.QueryRow(ctx, "SELECT current_schema()").Scan(&schemas[1]); err != nil || schemas[0] == schemas[1] {
				t.Fatalf("fixtures share schema: %v", err)
			}
			var count int
			if err := second.QueryRow(ctx, "SELECT count(*) FROM users WHERE username='volume_fixture'").Scan(&count); err != nil || count != 0 {
				t.Fatalf("fixture leaked identity: count=%d err=%v", count, err)
			}
			if _, err := second.Exec(ctx, insert, "second"); err != nil {
				t.Fatal(err)
			}
		})
		var name string
		if err := first.QueryRow(ctx, "SELECT display_name FROM users WHERE username='volume_fixture'").Scan(&name); err != nil || name != "first" {
			t.Fatalf("other fixture cleanup altered first identity: %v", err)
		}
		var removed bool
		if err := first.QueryRow(ctx, "SELECT to_regnamespace($1) IS NULL", schemas[1]).Scan(&removed); err != nil || !removed {
			t.Fatalf("second fixture not cleaned: %v", err)
		}
	})
	admin, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close()
	for _, schema := range schemas {
		if schema == "" {
			t.Fatal("fixture failed to record schema")
		}
		var removed bool
		if err := admin.QueryRow(ctx, "SELECT to_regnamespace($1) IS NULL", schema).Scan(&removed); err != nil || !removed {
			t.Fatalf("owned scope remains: %v", err)
		}
	}
}
