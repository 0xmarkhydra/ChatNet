package main

import (
	"archive/zip"
	"bytes"
	"context"
	"crypto/rand"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/mailer"
	"chatnet/internal/objectstore"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestAccountDataExportIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const pw = "fixture-export-password"
	hash, err := bcrypt.GenerateFromPassword([]byte(pw), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	var tokens [2]string
	exec := func(q string, a ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, a...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("export_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio) VALUES($1,$2,$3,$2,$4) RETURNING id", name+"@example.invalid", name, string(hash), fmt.Sprintf("profile-fixture-%d", i)).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		var sid string
		if err = db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour') RETURNING session_id::text", name+"-private-session", ids[i]).Scan(&sid); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign("export-test", ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "export-test", totpKey: bytes.Repeat([]byte{7}, 32)}
	plain, _, err := newTwoFactorSecret()
	if err != nil {
		t.Fatal(err)
	}
	encrypted, err := encryptTwoFactorSecret(s.totpKey, plain, ids[0])
	if err != nil {
		t.Fatal(err)
	}
	exec("INSERT INTO user_two_factor(user_id,secret_encrypted,enabled) VALUES($1,$2,TRUE)", ids[0], encrypted)
	var conv int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type) VALUES('direct') RETURNING id").Scan(&conv); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", conv)
	exec("INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'own-message-fixture'),($1,$3,'other-private-message')", conv, ids[0], ids[1])
	exec("INSERT INTO messages(conversation_id,user_id,text,saved_kind) VALUES($1,$2,'copied-private-note','note')", conv, ids[0])
	exec("INSERT INTO posts(user_id,content,visibility) VALUES($1,'own-post-fixture','private'),($2,'other-private-post','private')", ids[0], ids[1])
	ref := fmt.Sprintf("s3://fixture/chatnet/profile/%d/test.bin", ids[0])
	otherRef := fmt.Sprintf("s3://fixture/chatnet/profile/%d/foreign.bin", ids[1])
	exec("UPDATE users SET avatar_ref=$2,cover_ref=$3 WHERE id=$1", ids[0], ref, otherRef)
	file := make([]byte, 150000)
	if _, err = rand.Read(file); err != nil {
		t.Fatal(err)
	}
	var fileCalls int
	object := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != "GET" || !strings.HasSuffix(r.URL.Path, fmt.Sprintf("/profile/%d/test.bin", ids[0])) {
			t.Error("foreign or unexpected storage read")
			w.WriteHeader(404)
			return
		}
		fileCalls++
		w.Write(file)
	}))
	defer object.Close()
	t.Setenv("S3_ENDPOINT", object.URL)
	t.Setenv("S3_BUCKET", "fixture")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	store := objectstore.NewFromEnv()
	mux := http.NewServeMux()
	s.registerDataExports(mux)
	call := func(actor int, method, path, body string, code int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, code, w.Body.String())
		}
		return w
	}
	base := "/api/auth/data-exports"
	call(0, "POST", base, `{"password":"wrong"}`, 401)
	call(0, "POST", base, fmt.Sprintf(`{"password":%q}`, pw), 401)
	code := totpCode(plain, time.Now().Unix()/30, 6)
	req := fmt.Sprintf(`{"password":%q,"twoFactorCode":%q}`, pw, code)
	var created struct {
		ID     int64
		Status string
	}
	if err = json.Unmarshal(call(0, "POST", base, req, 202).Body.Bytes(), &created); err != nil || created.ID < 1 || created.Status != "queued" {
		t.Fatal(created, err)
	}
	path := fmt.Sprintf("%s/%d", base, created.ID)
	call(0, "POST", base, req, 429)
	call(1, "GET", path, "", 404)
	call(1, "GET", path+"/download", "", 404)
	// Aborted archive must roll back all chunks; the original queue item remains.
	if worked, e := s.processOneDataExport(ctx, nil); e == nil || worked {
		t.Fatal("expected storage failure")
	}
	var n int
	var status string
	if err = db.QueryRow(ctx, "SELECT e.status,(SELECT count(*) FROM account_data_export_chunks WHERE export_id=e.id) FROM account_data_exports e WHERE id=$1", created.ID).Scan(&status, &n); err != nil || status != "queued" || n != 0 {
		t.Fatal(status, n, err)
	}
	if worked, e := s.processOneDataExport(ctx, store); e != nil || !worked {
		t.Fatal("restart", worked, e)
	}
	if fileCalls != 1 {
		t.Fatal("foreign or duplicate object read", fileCalls)
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM account_data_export_chunks WHERE export_id=$1", created.ID).Scan(&n); err != nil || n < 3 {
		t.Fatal("archive not chunked", n, err)
	}
	call(0, "GET", path+"/download", "", 404)
	if !strings.Contains(call(0, "GET", path, "", 200).Body.String(), "downloadUntil") {
		t.Fatal("download lease not provided")
	}
	raw := call(0, "GET", path+"/download", "", 200).Body.Bytes()
	zr, err := zip.NewReader(bytes.NewReader(raw), int64(len(raw)))
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]bool{}
	for _, f := range zr.File {
		if seen[f.Name] {
			t.Fatal("duplicate archive entry", f.Name)
		}
		seen[f.Name] = true
		r, e := f.Open()
		if e != nil {
			t.Fatal(e)
		}
		b, e := io.ReadAll(r)
		r.Close()
		if e != nil {
			t.Fatal(e)
		}
		if strings.HasPrefix(f.Name, "files/") {
			if !bytes.Equal(b, file) {
				t.Fatal("file differs")
			}
			continue
		}
		if !json.Valid(b) {
			t.Fatal("invalid json", f.Name)
		}
		for _, bad := range []string{"password_hash", "secret_encrypted", "token_hash", "recovery_hashes", "other-private-message", "other-private-post", "copied-private-note", "profile-fixture-1", "private-session", pw, string(hash), "s3://"} {
			if bytes.Contains(b, []byte(bad)) {
				t.Fatalf("private field in %s", f.Name)
			}
		}
		if f.Name == "messages.json" && !bytes.Contains(b, []byte("own-message-fixture")) {
			t.Fatal("own message missing")
		}
	}
	for _, q := range exportJSONQueries {
		if !seen[q.name+".json"] {
			t.Fatal("missing exported schema section", q.name)
		}
	}
	if !seen["files.json"] || !seen["files/00000001"] {
		t.Fatal("files missing")
	}
	var sent int
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		sent++
		raw, _ := io.ReadAll(r.Body)
		if bytes.Contains(raw, []byte("attachments")) || bytes.Contains(raw, []byte("private-session")) || r.Header.Get("Idempotency-Key") == "" {
			t.Error("unsafe export email")
		}
		w.WriteHeader(200)
	}))
	defer mail.Close()
	client, err := mailer.New("fixture", "fixture@example.invalid", mail.URL)
	if err != nil {
		t.Fatal(err)
	}
	for range 2 {
		if err = s.notifyDataExport(ctx, client); err != nil {
			t.Fatal(err)
		}
	}
	if sent != 1 {
		t.Fatal("duplicate notice", sent)
	}
	exec("UPDATE account_data_exports SET download_until=NOW()-INTERVAL '1 second' WHERE id=$1", created.ID)
	call(0, "GET", path+"/download", "", 404)
	call(0, "GET", path, "", 200)
	call(0, "GET", path+"/download", "", 200)
	exec("UPDATE account_data_exports SET expires_at=NOW()-INTERVAL '1 second' WHERE id=$1", created.ID)
	call(0, "GET", path+"/download", "", 404)
	if !strings.Contains(call(0, "GET", path, "", 200).Body.String(), "expired") {
		t.Fatal("expired status")
	}
	if err = s.expireDataExports(ctx); err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM account_data_export_chunks WHERE export_id=$1", created.ID).Scan(&n); err != nil || n != 0 {
		t.Fatal("expired archive retained", n, err)
	}
}
