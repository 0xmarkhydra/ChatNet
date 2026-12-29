package devseed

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

func TestLoopbackOnly(t *testing.T) {
	for dsn, ok := range map[string]bool{
		"postgres://localhost/chatnet":                     false,
		"postgres://localhost/test_db?host=db.example.com": false,
		"postgres://u:p@127.0.0.1:5432/test_db":            true,
		"postgres://u:p@localhost/test_db":                 true,
		"postgres://u:p@[::1]:5432/test_db":                true,
		"postgres://u:p@db.example.com:5432/test_db":       false,
		"postgres://u:p@10.0.0.5/db":                       false,
		"postgres://u:p@postgres:5432/test_db":             false,
	} {
		if err := LoopbackOnly(dsn); (err == nil) != ok {
			t.Errorf("%s: err=%v, want ok=%v", dsn, err, ok)
		}
	}
}

func TestSeedRejectsShortPassword(t *testing.T) {
	if _, err := Seed(context.Background(), nil, "short"); err == nil {
		t.Fatal("short password accepted")
	}
}

func TestSeedIsIdempotentIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("disposable test database required")
	}
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer admin.Close()
	if cfg.ConnConfig.Database == "chatnet_it" {
		// The shared CI database is not a seed target. Own a separate test database.
		cfg = cfg.Copy()
		cfg.ConnConfig.Database = "test_seed_" + strings.ReplaceAll(uuid.NewString(), "-", "")
		name := pgx.Identifier{cfg.ConnConfig.Database}.Sanitize()
		if _, err := admin.Exec(ctx, "CREATE DATABASE "+name); err != nil {
			t.Fatal(err)
		}
		defer func() {
			cleanup, stop := context.WithTimeout(context.Background(), time.Minute)
			defer stop()
			if _, err := admin.Exec(cleanup, "DROP DATABASE "+name); err != nil {
				t.Error(err)
			}
		}()
	}
	// Seed has fixed usernames: isolate them instead of deleting accounts
	// matching a pattern in the shared test schema.
	schema := "devseed_" + strings.ReplaceAll(uuid.NewString(), "-", "")
	ident := pgx.Identifier{schema}.Sanitize()
	schemaDB, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer schemaDB.Close()
	if _, err = schemaDB.Exec(ctx, "CREATE SCHEMA "+ident); err != nil {
		t.Fatal(err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		if _, err := schemaDB.Exec(cleanup, "DROP SCHEMA "+ident+" CASCADE"); err != nil {
			t.Error("drop owned seed fixture schema", err)
		}
	}()
	cfg = cfg.Copy()
	cfg.ConnConfig.RuntimeParams["search_path"] = schema
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var actual string
	if err = db.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
		t.Fatal("seed fixture must use its owned schema")
	}
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	first, err := Seed(ctx, db, "local-seed-password")
	if err != nil {
		t.Fatal(err)
	}
	if first.AlreadySeeded || len(first.UserIDs) != len(Users) || first.Messages != 6 || first.Posts != 3 || first.DirectID == 0 || first.GroupID == 0 {
		t.Fatalf("first run: %+v", first)
	}
	second, err := Seed(ctx, db, "local-seed-password")
	if err != nil {
		t.Fatal(err)
	}
	if !second.AlreadySeeded || second.DirectID != first.DirectID || second.GroupID != first.GroupID || second.Messages != 6 || second.Posts != 3 {
		t.Fatalf("second run: %+v, first %+v", second, first)
	}
	var friends int
	if err := db.QueryRow(ctx, `SELECT count(*) FROM friend_connections WHERE status='accepted' AND user_low = ANY($1) AND user_high = ANY($1)`,
		[]int64{first.UserIDs["seed_an"], first.UserIDs["seed_binh"], first.UserIDs["seed_chi"], first.UserIDs["seed_dung"]}).Scan(&friends); err != nil || friends != 6 {
		t.Fatalf("friend connections = %d, err %v", friends, err)
	}

	if _, err := db.Exec(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES('other@example.invalid','seed_other','unused','Other')"); err != nil {
		t.Fatal(err)
	}
	for _, table := range []string{"group_channels", "group_activities", "stories", "travel_trips", "travel_trip_members", "travel_expenses", "market_products", "market_orders", "market_order_items", "social_events"} {
		var count int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM "+table).Scan(&count); err != nil || count != 1 {
			t.Fatalf("%s: %d %v", table, count, err)
		}
	}
	if err := Clean(ctx, db); err != nil {
		t.Fatal(err)
	}
	var name string
	if err := db.QueryRow(ctx, "SELECT string_agg(username,',') FROM users").Scan(&name); err != nil || name != "seed_other" {
		t.Fatalf("cleanup: %s %v", name, err)
	}
}
