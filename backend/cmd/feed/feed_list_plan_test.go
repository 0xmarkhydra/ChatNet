package main

import (
	"context"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Lists other than the home timeline keep every post, so their plan must not
// sort all eligible rows to drop repeated quick reposts.
func TestPlainFeedListSkipsRepostCollapse(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("requires isolated PostgreSQL")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	plan := func(query string, timeline bool) string {
		t.Helper()
		rows, err := db.Query(ctx, "EXPLAIN "+query, int64(0), int64(1), 21, "public", "", "", int64(0), "", false, time.Now(), 0, false, timeline, int64(0), "")
		if err != nil {
			t.Fatal(err)
		}
		defer rows.Close()
		var lines []string
		for rows.Next() {
			var line string
			if err := rows.Scan(&line); err != nil {
				t.Fatal(err)
			}
			lines = append(lines, line)
		}
		return strings.Join(lines, "\n")
	}
	if got := plan(feedPlainListSQL, false); strings.Contains(got, "Unique") {
		t.Fatal("plain list still collapses reposts:\n" + got)
	}
	if got := plan(feedListSQL, true); !strings.Contains(got, "Unique") {
		t.Fatal("home timeline no longer collapses reposts:\n" + got)
	}
}
