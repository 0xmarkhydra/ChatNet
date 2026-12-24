package main

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"chatnet/internal/mailer"
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5/pgxpool"
)

func dataExportFixture(t *testing.T, ctx context.Context) (*pgxpool.Pool, [2]int64) {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	for i := range ids {
		name := fmt.Sprintf("export_limit_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i]) })
	}
	return db, ids
}

func TestDataExportSizeLimitIntegration(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, ids := dataExportFixture(t, ctx)
	ref := func(name string) string { return fmt.Sprintf("s3://fixture/chatnet/profile/%d/%s", ids[0], name) }
	if _, err := db.Exec(ctx, "UPDATE users SET avatar_ref=$2,cover_ref=$3 WHERE id=$1", ids[0], ref("a-large.bin"), ref("b-small.bin")); err != nil {
		t.Fatal(err)
	}
	object := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		size := 10
		if strings.HasSuffix(r.URL.Path, "/a-large.bin") {
			size = 300000
		}
		w.Header().Set("Content-Length", fmt.Sprint(size))
		w.Write(make([]byte, size))
	}))
	defer object.Close()
	for key, val := range map[string]string{"S3_ENDPOINT": object.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(key, val)
	}
	previous := dataExportMaxBytes
	dataExportMaxBytes = 200000
	defer func() { dataExportMaxBytes = previous }()

	s := &server{db: db}
	store := objectstore.NewFromEnv()
	var exports [2]int64
	for i := range exports {
		if err := db.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", ids[0]).Scan(&exports[i]); err != nil {
			t.Fatal(err)
		}
		if worked, err := s.processOneDataExport(ctx, store); err != nil || !worked {
			t.Fatal(worked, err)
		}
	}
	// The second archive replaces the first one.
	var status string
	var chunks int
	if err := db.QueryRow(ctx, "SELECT status,(SELECT count(*) FROM account_data_export_chunks WHERE export_id=e.id) FROM account_data_exports e WHERE id=$1", exports[0]).Scan(&status, &chunks); err != nil || status != "expired" || chunks != 0 {
		t.Fatal("older archive kept", status, chunks, err)
	}
	var raw []byte
	if err := db.QueryRow(ctx, "SELECT string_agg(content,''::bytea ORDER BY part) FROM account_data_export_chunks WHERE export_id=$1", exports[1]).Scan(&raw); err != nil {
		t.Fatal(err)
	}
	z, err := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
	if err != nil {
		t.Fatal(err)
	}
	files := map[string][]byte{}
	for _, f := range z.File {
		r, e := f.Open()
		if e != nil {
			t.Fatal(e)
		}
		if files[f.Name], e = io.ReadAll(r); e != nil {
			t.Fatal(e)
		}
		r.Close()
	}
	var manifest []map[string]string
	if err = json.Unmarshal(files["files.json"], &manifest); err != nil || len(manifest) != 2 {
		t.Fatal(manifest, err)
	}
	if manifest[0]["name"] != "avatar" || manifest[0]["status"] != "too_large" || manifest[0]["path"] != "" {
		t.Fatal("large file not reported", manifest)
	}
	if manifest[1]["name"] != "cover" || manifest[1]["path"] != "files/00000001" || len(files["files/00000001"]) != 10 || files["files/00000002"] != nil {
		t.Fatal("wrong packed files", manifest)
	}
}

func TestDataExportFailedEmailDoesNotBlockOthersIntegration(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, ids := dataExportFixture(t, ctx)
	var exports [2]int64
	for i := range exports {
		if err := db.QueryRow(ctx, "INSERT INTO account_data_exports(user_id,status,expires_at) VALUES($1,'ready',NOW()+INTERVAL '7 days') RETURNING id", ids[i]).Scan(&exports[i]); err != nil {
			t.Fatal(err)
		}
	}
	reject := true
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if reject && r.Header.Get("Idempotency-Key") == fmt.Sprintf("account-export-%d", exports[0]) {
			w.WriteHeader(422)
			return
		}
		w.WriteHeader(200)
	}))
	defer mail.Close()
	client, err := mailer.New("fixture", "fixture@example.invalid", mail.URL)
	if err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	notified := func() (sent [2]bool) {
		t.Helper()
		for i := range exports {
			if err := db.QueryRow(ctx, "SELECT notified_at IS NOT NULL FROM account_data_exports WHERE id=$1", exports[i]).Scan(&sent[i]); err != nil {
				t.Fatal(err)
			}
		}
		return sent
	}
	if err = s.notifyDataExport(ctx, client); err == nil {
		t.Fatal("expected a rejected email")
	}
	if err = s.notifyDataExport(ctx, client); err != nil {
		t.Fatal(err)
	}
	if got := notified(); got != [2]bool{false, true} {
		t.Fatal("rejected email blocks the next account", got)
	}
	// The rejected email is sent once the provider accepts it and its backoff ends.
	reject = false
	if err = s.notifyDataExport(ctx, client); err != nil || notified()[0] {
		t.Fatal("backoff ignored", err)
	}
	if _, err = db.Exec(ctx, "UPDATE account_data_exports SET available_at=NOW() WHERE id=$1", exports[0]); err != nil {
		t.Fatal(err)
	}
	if err = s.notifyDataExport(ctx, client); err != nil || !notified()[0] {
		t.Fatal("email not retried", err)
	}
}
