package main

import (
	"bytes"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"context"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"io"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestTravelDocumentsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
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
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	const secret = "document-fixture"
	var ids [3]int64
	var names, tokens [3]string
	for i := range ids {
		names[i] = fmt.Sprintf("docs_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+"-fixture", ids[i], sid)
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'documents fixture','fixture','2026-12-24','2026-12-25')", ids[0], trip)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE)", ids[0], trip, ids[1])
	var mu sync.Mutex
	objects := map[string][]byte{}
	puts := 0
	failDelete := false
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		mu.Lock()
		defer mu.Unlock()
		if !strings.Contains(r.URL.Path, "/travel-document/") {
			t.Error("bad storage scope")
			w.WriteHeader(400)
			return
		}
		switch r.Method {
		case "PUT":
			b, e := io.ReadAll(io.LimitReader(r.Body, maxTravelDocumentBytes+1))
			if e != nil || len(b) > maxTravelDocumentBytes {
				t.Error("bad fixture upload")
				w.WriteHeader(400)
				return
			}
			objects[r.URL.Path] = b
			puts++
			w.WriteHeader(200)
		case "GET":
			b, ok := objects[r.URL.Path]
			if !ok {
				w.WriteHeader(404)
				return
			}
			w.Header().Set("Content-Type", "application/pdf")
			w.Header().Set("Content-Length", fmt.Sprint(len(b)))
			w.Write(b)
		case "DELETE":
			if failDelete {
				w.WriteHeader(503)
				return
			}
			delete(objects, r.URL.Path)
			w.WriteHeader(204)
		default:
			t.Error("unexpected storage method")
			w.WriteHeader(405)
		}
	}))
	defer provider.Close()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret, storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	s.mountTravelDocuments(mux)
	request := func(actor int, method, path, contentType string, body io.Reader, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, body).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		if contentType != "" {
			r.Header.Set("Content-Type", contentType)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s actor %d: %d want %d: %s", method, path, actor, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	jsonCall := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		return request(actor, method, path, "application/json", strings.NewReader(body), status)
	}
	upload := func(actor int, method, path, meta string, file []byte, status int) []byte {
		t.Helper()
		var b bytes.Buffer
		writer := multipart.NewWriter(&b)
		if e := writer.WriteField("metadata", meta); e != nil {
			t.Fatal(e)
		}
		part, e := writer.CreateFormFile("file", "fixture.pdf")
		if e != nil {
			t.Fatal(e)
		}
		if _, e = part.Write(file); e != nil {
			t.Fatal(e)
		}
		writer.Close()
		return request(actor, method, path, writer.FormDataContentType(), &b, status)
	}
	decode := func(raw []byte) travelDocument {
		t.Helper()
		var d travelDocument
		if e := json.Unmarshal(raw, &d); e != nil {
			t.Fatal(e)
		}
		if strings.Contains(string(raw), "s3://") || strings.Contains(string(raw), "X-Amz-") {
			t.Fatal("raw storage capability exposed")
		}
		return d
	}
	owner := "/api/feed/travel/me/trips/" + trip + "/documents"
	member := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/documents"
	pdf := []byte("%PDF-1.7\nsynthetic document\n")
	meta := `{"kind":"ticket","name":"Fixture ticket","bookingCode":"SYNTHETIC-BOOKING","eventAt":"2026-12-24T09:00:00Z"}`
	d := decode(upload(0, "POST", owner, meta, pdf, 201))
	if d.Shared || d.Attachment == nil || d.Attachment.SizeBytes != int64(len(pdf)) || d.Attachment.DownloadURL == "" {
		t.Fatal("private document/file not returned")
	}
	if raw := request(0, "GET", d.Attachment.DownloadURL, "", nil, 200); !bytes.Equal(raw, pdf) {
		t.Fatal("wrong attachment bytes")
	}
	var storedRef string
	if err = db.QueryRow(ctx, "SELECT storage_ref FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", ids[0], trip, d.ID).Scan(&storedRef); err != nil {
		t.Fatal(err)
	}
	expired := time.Now().Add(-time.Second).Unix()
	request(0, "GET", owner+"/"+d.ID+"/file?expires="+fmt.Sprint(expired)+"&sig="+hex.EncodeToString(s.documentSignature(ids[0], ids[0], trip, d.ID, storedRef, expired)), "", nil, 403)
	jsonCall(1, "GET", member+"/"+d.ID, "", 404)
	jsonCall(2, "GET", member, "", 404)
	raw := jsonCall(1, "GET", member, "", 200)
	if strings.Contains(string(raw), "SYNTHETIC-BOOKING") || strings.Contains(string(raw), d.ID) {
		t.Fatal("private document leaked")
	}
	jsonCall(0, "POST", owner, `{"kind":"passport","name":"not permitted"}`, 400)
	jsonCall(0, "POST", owner, `{"kind":"visa","name":"not permitted"}`, 400)
	upload(0, "POST", owner, meta, make([]byte, maxTravelDocumentBytes+1), 413)
	mu.Lock()
	if puts != 1 {
		t.Errorf("rejected upload wrote storage: %d", puts)
	}
	mu.Unlock()
	oversizedBody, oversizedType := documentTestMultipart(t,
		documentTestPart{"metadata", "", []byte(meta)},
		documentTestPart{"file", "fixture.pdf", pdf})
	excess := maxTravelDocumentBytes + 32*1024 + 1 - len(oversizedBody)
	request(1, "POST", member, oversizedType, io.MultiReader(bytes.NewReader(oversizedBody), strings.NewReader(strings.Repeat(" ", excess))), 400)
	mu.Lock()
	if puts != 1 || len(objects) != 1 {
		t.Errorf("rejected aggregate body touched storage: puts=%d objects=%d", puts, len(objects))
	}
	mu.Unlock()
	var rejectedRows int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid", ids[0], trip).Scan(&rejectedRows); err != nil || rejectedRows != 1 {
		t.Fatalf("rejected aggregate body changed documents: count=%d err=%v", rejectedRows, err)
	}
	sharedMeta := `{"kind":"ticket","name":"Fixture ticket","bookingCode":"SYNTHETIC-BOOKING","shared":true}`
	decode(jsonCall(0, "PUT", owner+"/"+d.ID, sharedMeta, 200))
	m := decode(jsonCall(1, "GET", member+"/"+d.ID, "", 200))
	if m.BookingCode != "SYNTHETIC-BOOKING" || m.Attachment == nil {
		t.Fatal("shared document missing")
	}
	request(1, "GET", m.Attachment.DownloadURL, "", nil, 200)
	request(1, "GET", member+"/"+d.ID+"/file?"+strings.SplitN(d.Attachment.DownloadURL, "?", 2)[1], "", nil, 403)
	request(1, "GET", m.Attachment.DownloadURL+"0", "", nil, 403)
	jsonCall(1, "PUT", member+"/"+d.ID, meta, 404)
	decode(jsonCall(0, "PUT", owner+"/"+d.ID, `{"kind":"ticket","name":"Fixture ticket","shared":false}`, 200))
	request(1, "GET", m.Attachment.DownloadURL, "", nil, 404)
	decode(jsonCall(0, "PUT", owner+"/"+d.ID, sharedMeta, 200))
	m = decode(jsonCall(1, "GET", member+"/"+d.ID, "", 200))
	exec("DELETE FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[0], trip, ids[1])
	request(1, "GET", m.Attachment.DownloadURL, "", nil, 404)
	jsonCall(0, "DELETE", owner+"/"+d.ID, "", 200)
	mu.Lock()
	if len(objects) != 0 {
		t.Errorf("deleted attachment still stored: %d", len(objects))
	}
	mu.Unlock()
	d = decode(upload(0, "POST", owner, meta, pdf, 201))
	mu.Lock()
	failDelete = true
	mu.Unlock()
	jsonCall(0, "DELETE", owner+"/"+d.ID, "", 202)
	jsonCall(0, "GET", owner+"/"+d.ID, "", 404)
	exec("UPDATE travel_document_file_cleanup SET next_attempt_at=NOW()-INTERVAL '1 second' WHERE creator_id=$1", ids[0])
	mu.Lock()
	failDelete = false
	mu.Unlock()
	if ok, e := s.cleanupTravelDocument(ctx, ""); e != nil || !ok {
		t.Fatalf("cleanup retry %v %v", ok, e)
	}
	mu.Lock()
	if len(objects) != 0 {
		t.Errorf("retry left object: %d", len(objects))
	}
	mu.Unlock()
	// Replacing an attachment revokes its old link and queues the old bytes.
	d = decode(upload(0, "POST", owner, meta, pdf, 201))
	oldLink := d.Attachment.DownloadURL
	newPDF := []byte("%PDF-1.7\nreplacement fixture\n")
	d = decode(upload(0, "PUT", owner+"/"+d.ID, meta, newPDF, 200))
	request(0, "GET", oldLink, "", nil, 403)
	if content := request(0, "GET", d.Attachment.DownloadURL, "", nil, 200); !bytes.Equal(content, newPDF) {
		t.Fatal("wrong replacement")
	}
	if ok, e := s.cleanupTravelDocument(ctx, ""); e != nil || !ok {
		t.Fatalf("replacement cleanup %v %v", ok, e)
	}
	mu.Lock()
	if len(objects) != 1 {
		t.Errorf("old object remains: %d", len(objects))
	}
	mu.Unlock()
	// Deleting a trip cascades metadata and still queues its private file.
	exec("DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	if ok, e := s.cleanupTravelDocument(ctx, ""); e != nil || !ok {
		t.Fatalf("cascade cleanup %v %v", ok, e)
	}
	mu.Lock()
	if len(objects) != 0 {
		t.Errorf("cascade object remains: %d", len(objects))
	}
	mu.Unlock()
	var count int
	if err = db.QueryRow(ctx, "SELECT COUNT(*) FROM travel_document_file_cleanup WHERE creator_id=$1", ids[0]).Scan(&count); err != nil || count != 0 {
		t.Fatalf("cleanup queue remains %d %v", count, err)
	}
}
