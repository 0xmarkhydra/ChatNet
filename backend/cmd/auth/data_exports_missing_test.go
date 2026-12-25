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
	"chatnet/internal/objectstore"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestDataExportMissingFileDoesNotBlockQueue(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var ids, exports [2]int64
	for i := range ids {
		name := fmt.Sprintf("missing_export_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		ref := fmt.Sprintf("s3://fixture/chatnet/profile/%d/valid.bin", ids[i])
		if _, err = db.Exec(ctx, "UPDATE users SET cover_ref=$2 WHERE id=$1", ids[i], ref); err != nil {
			t.Fatal(err)
		}
		if err = db.QueryRow(ctx, "INSERT INTO account_data_exports(user_id) VALUES($1) RETURNING id", ids[i]).Scan(&exports[i]); err != nil {
			t.Fatal(err)
		}
	}
	if _, err = db.Exec(ctx, "UPDATE users SET avatar_ref=$2 WHERE id=$1", ids[0], fmt.Sprintf("s3://fixture/chatnet/profile/%d/missing.bin", ids[0])); err != nil {
		t.Fatal(err)
	}
	object := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if strings.HasSuffix(r.URL.Path, "/missing.bin") {
			w.WriteHeader(404)
			return
		}
		for i, id := range ids {
			if strings.HasSuffix(r.URL.Path, fmt.Sprintf("/%d/valid.bin", id)) {
				fmt.Fprintf(w, "own-fixture-%d", i)
				return
			}
		}
		t.Error("unexpected object request")
		w.WriteHeader(500)
	}))
	defer object.Close()
	for key, val := range map[string]string{"S3_ENDPOINT": object.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(key, val)
	}
	s := &server{db: db}
	store := objectstore.NewFromEnv()
	for i, id := range exports {
		if ok, e := s.processOneDataExport(ctx, store); e != nil || !ok {
			t.Fatal("queue blocked", i, ok, e)
		}
		var status string
		var raw []byte
		if err = db.QueryRow(ctx, "SELECT status,(SELECT string_agg(content,''::bytea ORDER BY part) FROM account_data_export_chunks WHERE export_id=e.id) FROM account_data_exports e WHERE id=$1", id).Scan(&status, &raw); err != nil || status != "ready" {
			t.Fatal(status, err)
		}
		z, e := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
		if e != nil {
			t.Fatal(e)
		}
		var manifest []map[string]string
		files := 0
		for _, f := range z.File {
			r, e := f.Open()
			if e != nil {
				t.Fatal(e)
			}
			b, e := io.ReadAll(r)
			r.Close()
			if e != nil {
				t.Fatal(e)
			}
			if f.Name == "files.json" {
				if e = json.Unmarshal(b, &manifest); e != nil {
					t.Fatal(e)
				}
			}
			if strings.HasPrefix(f.Name, "files/") {
				files++
				if f.Name != "files/00000001" || string(b) != fmt.Sprintf("own-fixture-%d", i) {
					t.Fatal("wrong packed file", f.Name)
				}
			}
		}
		if files != 1 || len(manifest) != 2-i {
			t.Fatal(files, manifest)
		}
		if i == 0 && (manifest[0]["status"] != "missing" || manifest[0]["path"] != "" || manifest[0]["name"] != "avatar") {
			t.Fatal("missing object not documented", manifest)
		}
		if manifest[len(manifest)-1]["path"] != "files/00000001" || manifest[len(manifest)-1]["status"] != "" {
			t.Fatal("wrong manifest path", manifest)
		}
	}
}
