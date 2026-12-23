package devseed

import (
	"context"
	"os"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestLoopbackOnly(t *testing.T) {
	for dsn, ok := range map[string]bool{
		"postgres://u:p@127.0.0.1:5432/db":      true,
		"postgres://u:p@localhost/db":           true,
		"postgres://u:p@[::1]:5432/db":          true,
		"postgres://u:p@db.example.com:5432/db": false,
		"postgres://u:p@10.0.0.5/db":            false,
		"postgres://u:p@postgres:5432/db":       false,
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
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	// Start from a clean slate so the test is repeatable on a reused database.
	if _, err := db.Exec(ctx, `DELETE FROM users WHERE username LIKE 'seed\_%' AND email LIKE '%@example.invalid'`); err != nil {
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
}
