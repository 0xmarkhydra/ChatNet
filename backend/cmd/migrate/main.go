package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/url"
	"os"
	"os/signal"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

var testDatabasePath = regexp.MustCompile(`^/test_[A-Za-z0-9_]+$`)

const disposableMarker = "chatnet-disposable-migration-fixture"

// The first independent command is intentionally fixture-only. Explicit
// loopback, test database, user and port are required; no option may override
// host or database. Real deployment and baseline adoption are separate work.
func validateFixtureURL(dsn string) error {
	u, err := url.Parse(dsn)
	if err != nil || u == nil || !(u.Scheme == "postgres" || u.Scheme == "postgresql") || u.Hostname() != "127.0.0.1" || u.User == nil || u.User.Username() == "" || u.Fragment != "" || !testDatabasePath.MatchString(u.Path) || u.RawPath != "" {
		return errors.New("explicit disposable loopback test database URL required")
	}
	port, err := strconv.Atoi(u.Port())
	if err != nil || port < 1 || port > 65535 {
		return errors.New("explicit valid fixture port required")
	}
	params, err := url.ParseQuery(u.RawQuery)
	if err != nil {
		return errors.New("invalid fixture URL query")
	}
	for k, v := range params {
		if k != "sslmode" || len(v) != 1 {
			return errors.New("only one sslmode option is permitted")
		}
	}
	return nil
}

func fixtureConfig(dsn string) (*pgxpool.Config, error) {
	if err := validateFixtureURL(dsn); err != nil {
		return nil, err
	}
	// Service files and inherited options must not select a different database
	// or change search_path for this deliberately limited command.
	for _, name := range []string{"PGSERVICE", "PGSERVICEFILE", "PGOPTIONS"} {
		if os.Getenv(name) != "" {
			return nil, errors.New("inherited PostgreSQL service/options are not permitted")
		}
	}
	u, _ := url.Parse(dsn)
	port, _ := strconv.Atoi(u.Port())
	databaseName := strings.TrimPrefix(u.Path, "/")
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, errors.New("invalid disposable fixture configuration")
	}
	conn := cfg.ConnConfig
	if conn.Host != "127.0.0.1" || conn.Database != databaseName || conn.User != u.User.Username() || int(conn.Port) != port || len(conn.RuntimeParams) != 0 {
		return nil, errors.New("resolved configuration differs from explicit fixture URL")
	}
	for _, fallback := range conn.Fallbacks {
		if fallback.Host != "127.0.0.1" || int(fallback.Port) != port {
			return nil, errors.New("different fallback destination is not permitted")
		}
	}
	cfg.MaxConns = 2
	return cfg, nil
}

func applyFixture(ctx context.Context, dsn string) error {
	cfg, err := fixtureConfig(dsn)
	if err != nil {
		return err
	}
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		return errors.New("cannot initialize disposable fixture connection")
	}
	defer pool.Close()
	if err = pool.Ping(ctx); err != nil {
		return errors.New("cannot connect to disposable fixture")
	}
	var name, marker string
	if err = pool.QueryRow(ctx, "SELECT current_database(), COALESCE(shobj_description(oid,'pg_database'),'') FROM pg_database WHERE datname=current_database()").Scan(&name, &marker); err != nil || name != cfg.ConnConfig.Database || marker != disposableMarker {
		return errors.New("database lacks explicit disposable migration fixture marker")
	}
	if err = database.Migrate(ctx, pool); err != nil {
		return fmt.Errorf("shared fixture migration: %w", err)
	}
	if err = database.MigrateScheduledMessages(ctx, pool); err != nil {
		return fmt.Errorf("scheduled fixture migration: %w", err)
	}
	return nil
}

func run(ctx context.Context, args []string) error {
	if len(args) != 1 {
		return errors.New("usage: migrate manifest | apply-fixture | apply-versioned-fixture | verify-versioned-fixture")
	}
	switch args[0] {
	case "manifest":
		encoder := json.NewEncoder(os.Stdout)
		encoder.SetIndent("", "  ")
		return encoder.Encode(database.MigrationManifest())
	case "apply-versioned-fixture", "verify-versioned-fixture":
		start := time.Now()
		cfg, err := fixtureConfig(os.Getenv("CHATNET_TEST_DATABASE_URL"))
		if err != nil {
			return err
		}
		pool, err := pgxpool.NewWithConfig(ctx, cfg)
		if err != nil {
			return errors.New("cannot initialize disposable fixture connection")
		}
		defer pool.Close()
		mode := "versioned-fixture-only"
		action := database.MigrateVersionedFixture
		if args[0] == "verify-versioned-fixture" {
			mode = "verify-versioned-fixture-only"
			action = database.VerifyVersionedFixture
		}
		result, err := action(ctx, pool)
		if err != nil {
			return err
		}
		return json.NewEncoder(os.Stdout).Encode(struct {
			Mode           string `json:"mode"`
			HistoryTracked bool   `json:"historyTracked"`
			database.FixtureMigrationResult
			DurationMS int64 `json:"durationMs"`
		}{mode, true, result, time.Since(start).Milliseconds()})
	case "apply-fixture":
		start := time.Now()
		if err := applyFixture(ctx, os.Getenv("CHATNET_TEST_DATABASE_URL")); err != nil {
			return err
		}
		return json.NewEncoder(os.Stdout).Encode(struct {
			Status         string `json:"status"`
			Mode           string `json:"mode"`
			HistoryTracked bool   `json:"historyTracked"`
			DurationMS     int64  `json:"durationMs"`
		}{"applied", "legacy-fixture-only", false, time.Since(start).Milliseconds()})
	default:
		return errors.New("usage: migrate manifest | apply-fixture | apply-versioned-fixture | verify-versioned-fixture")
	}
}

func main() {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	ctx, cancel := context.WithTimeout(ctx, 10*time.Minute)
	defer cancel()
	if err := run(ctx, os.Args[1:]); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}
