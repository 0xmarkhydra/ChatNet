package database

import (
	"context"
	"os"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

// Every service reruns all migrations at startup, so channel rows that the
// application accepts must never make the name index impossible to rebuild.
func TestMigrateAcceptsReusedChannelNames(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	pool, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	if err = Migrate(ctx, pool); err != nil {
		t.Fatal(err)
	}

	var room int64
	if err = pool.QueryRow(ctx, `INSERT INTO conversations(type,name) VALUES('group','channel names') RETURNING id`).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer pool.Exec(context.Background(), `DELETE FROM conversations WHERE id=$1`, room)

	if _, err = pool.Exec(ctx, `INSERT INTO group_channels(conversation_id,name,deleted_at) VALUES($1,'general',NOW()),($1,'General',NULL)`, room); err != nil {
		t.Fatalf("cannot reuse the name of a deleted channel: %v", err)
	}
	if err = Migrate(ctx, pool); err != nil {
		t.Fatalf("restart after reusing a deleted channel name: %v", err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO group_channels(conversation_id,name,private) VALUES($1,'general',TRUE),($1,'general',TRUE)`, room); err != nil {
		t.Fatalf("private channels must not reveal a taken name: %v", err)
	}
	if err = Migrate(ctx, pool); err != nil {
		t.Fatalf("restart with a private channel sharing a name: %v", err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO group_channels(conversation_id,name) VALUES($1,'GENERAL')`, room); err == nil {
		t.Fatal("two live public channels share a name")
	}
}
