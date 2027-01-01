package database

import (
	"bytes"
	"context"
	"os"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestContactSyncBatchMigrationParity(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || (cfg.ConnConfig.Database != "test_d" && cfg.ConnConfig.Database != "chatnet_it") {
		t.Fatal("contact sync migration fixture requires local test_d or chatnet_it")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal("open disposable database")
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
	schema := "contact_batch_" + uuid.NewString()[:8]
	identifier := pgx.Identifier{schema}.Sanitize()
	exec("CREATE SCHEMA " + identifier)
	exec("SET LOCAL search_path TO " + identifier)
	var actual string
	if err := tx.QueryRow(ctx, "SELECT current_schema()").Scan(&actual); err != nil || actual != schema {
		t.Fatal("fixture schema mismatch")
	}

	exec(schemaSQL)
	exec(realtimeOutboxSQL)
	exec(contactSyncSQL)
	rollback, err := os.ReadFile("rollback/112_contact_sync_batch.sql")
	if err != nil {
		t.Fatal(err)
	}
	snapshot := func() []byte {
		t.Helper()
		var b []byte
		err := tx.QueryRow(ctx, `SELECT jsonb_build_object(
          'heads',(SELECT jsonb_agg(to_jsonb(h) ORDER BY owner_id) FROM contact_sync_heads h),
          'journal',(SELECT jsonb_agg(to_jsonb(c) ORDER BY owner_id,revision) FROM contact_sync_changes c),
          'outbox',(SELECT jsonb_agg(jsonb_build_object('type',event_type,'recipients',recipients,'changes',contact_changes) ORDER BY id) FROM realtime_outbox))`).Scan(&b)
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	exercise := func() {
		t.Helper()
		exec(`INSERT INTO users(id,email,username,password_hash,display_name)
          SELECT i,'fixture-'||i||'@example.invalid','fixture_'||i,'!','Fixture' FROM generate_series(1,4) i;
          INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(1,2,1,'pending'),(1,3,1,'accepted');
          UPDATE friend_connections SET status='accepted' WHERE user_low=1 AND user_high=2;
          INSERT INTO friend_contact_metadata(owner_id,contact_id,nickname) VALUES(1,2,'Fixture Alias');
          UPDATE friend_contact_metadata SET favorite=true WHERE owner_id=1 AND contact_id=2;
          UPDATE users SET display_name='Fixture changed' WHERE id=1;
          UPDATE users SET display_name=display_name WHERE id=1;
          INSERT INTO user_blocks(blocker_id,blocked_id) VALUES(2,1);
          DELETE FROM user_blocks WHERE blocker_id=2 AND blocked_id=1;
          DELETE FROM friend_contact_metadata WHERE owner_id=1 AND contact_id=2;
          DELETE FROM friend_connections WHERE user_low=1 AND user_high=3;
          SELECT enqueue_contact_changes(NULL,NULL,false);
          SELECT enqueue_contact_changes(ARRAY[2,1,2,99]::bigint[],ARRAY[3,2,3,1]::bigint[],false);
          INSERT INTO contact_sync_heads VALUES(4,10000);
          INSERT INTO contact_sync_changes SELECT 4,i,1,true FROM generate_series(1,10000)i;
          SELECT enqueue_contact_changes(ARRAY[4,4,4]::bigint[],ARRAY[3,1,1]::bigint[],false);`)
		var count, min, max int64
		if err := tx.QueryRow(ctx, "SELECT count(*),min(revision),max(revision) FROM contact_sync_changes WHERE owner_id=4").Scan(&count, &min, &max); err != nil || count != 10000 || min != 4 || max != 10003 {
			t.Fatalf("journal retention mismatch: count=%d first=%d last=%d err=%v", count, min, max, err)
		}
	}

	exec("SAVEPOINT baseline_case")
	exercise()
	baseline := snapshot()
	exec("ROLLBACK TO SAVEPOINT baseline_case")
	exec(contactSyncBatchSQL)
	exec(contactSyncBatchSQL)
	exercise()
	candidate := snapshot()
	if !bytes.Equal(baseline, candidate) {
		t.Fatal("batched contact sync differs from migration 111")
	}
	exec(string(rollback))
	if !bytes.Equal(candidate, snapshot()) {
		t.Fatal("function rollback changed committed-equivalent contact data")
	}
}
