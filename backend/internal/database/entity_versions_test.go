package database

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestEntityVersionsMigration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || (cfg.ConnConfig.Database != "test_d" && cfg.ConnConfig.Database != "chatnet_it") {
		t.Fatal("version migration test requires a local test_d or chatnet_it database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer tx.Rollback(context.Background())
	exec := func(sql string) {
		t.Helper()
		if _, err := tx.Exec(ctx, sql); err != nil {
			t.Fatal(err)
		}
	}
	schema := pgx.Identifier{"versions_" + uuid.NewString()}.Sanitize()
	exec("CREATE SCHEMA " + schema)
	exec("SET LOCAL search_path TO " + schema)
	tables := []string{"users", "posts", "comments", "conversations", "messages", "friend_connections"}
	for _, table := range tables {
		exec("CREATE TABLE " + table + " (id BIGINT PRIMARY KEY, value TEXT, updated_at TIMESTAMPTZ)")
		exec("INSERT INTO " + table + " VALUES (1, 'before', NULL)")
	}
	exec(entityVersionsSQL)
	exec(entityVersionsSQL)
	for _, table := range tables {
		check := func(want int64) {
			t.Helper()
			var version int64
			if err := tx.QueryRow(ctx, "SELECT version FROM "+table+" WHERE id=1").Scan(&version); err != nil || version != want {
				t.Fatalf("%s version=%d want %d: %v", table, version, want, err)
			}
		}
		check(1)
		exec("UPDATE " + table + " SET value='before', updated_at=now(), version=999")
		check(1)
		exec("UPDATE " + table + " SET value='after'")
		check(2)
	}
	rollback, err := os.ReadFile("rollback/108_entity_versions.sql")
	if err != nil {
		t.Fatal(err)
	}
	exec(string(rollback))
	var count int
	if err := tx.QueryRow(ctx, `SELECT count(*) FROM information_schema.columns WHERE table_schema=current_schema() AND column_name='version'`).Scan(&count); err != nil || count != 0 {
		t.Fatalf("rollback left %d version columns: %v", count, err)
	}
}
