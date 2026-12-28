package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestTravelDocumentUploadRevocationIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() {
		if e := rdb.Close(); e != nil {
			t.Error(e)
		}
	})
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(query string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, query, args...); e != nil {
			t.Fatal(e)
		}
	}
	cleanupSQL := func(query string, args ...any) {
		t.Cleanup(func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, e := db.Exec(c, query, args...); e != nil {
				t.Error(e)
			}
		})
	}
	const secret = "document-revocation-fixture"
	var users [2]int64
	var names, tokens [2]string
	for i := range users {
		names[i] = fmt.Sprintf("doc_revoke_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL("DELETE FROM users WHERE id=$1", users[i])
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", "doc-revoke-fixture-"+sid, users[i], sid)
		tokens[i], err = authx.Sign(secret, users[i], names[i], names[i], sid)
		if err != nil {
			t.Fatal(err)
		}
		active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", users[i], sid)
		revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", users[i], sid)
		pattern := fmt.Sprintf("chatnet:rate:feed:travel-documents-*:*:%d", users[i])
		initial := rdb.Scan(ctx, 0, pattern, 100).Iterator()
		if n, e := rdb.Exists(ctx, active, revoked).Result(); e != nil || n != 0 || initial.Next(ctx) || initial.Err() != nil {
			t.Fatal("fixture Redis keys occupied or inaccessible", e, initial.Err())
		}
		t.Cleanup(func() {
			c, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			keys := []string{active, revoked}
			it := rdb.Scan(c, 0, pattern, 100).Iterator()
			for it.Next(c) {
				keys = append(keys, it.Val())
			}
			if e := it.Err(); e != nil {
				t.Error(e)
				return
			}
			if e := rdb.Del(c, keys...).Err(); e != nil {
				t.Error(e)
			}
		})
	}
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'revocation fixture','fixture','2026-12-24','2026-12-25')", users[0], trip)
	cleanupSQL("DELETE FROM travel_document_file_cleanup WHERE creator_id=ANY($1::bigint[])", users[:])
	cleanupSQL("DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", users[0], trip)
	addMember := func() {
		exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,true)", users[0], trip, users[1])
	}
	addMember()

	ownerPDF := []byte("%PDF-1.7\nowner fixture\n")
	memberPDF := []byte("%PDF-1.7\nmember fixture\n")
	entered, release := make(chan struct{}), make(chan struct{})
	var once, releaseOnce sync.Once
	unblock := func() { releaseOnce.Do(func() { close(release) }) }
	var mu sync.Mutex
	objects := map[string][]byte{}
	puts, deletes := 0, 0
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !strings.Contains(r.URL.Path, "/travel-document/") {
			w.WriteHeader(400)
			t.Error("wrong fixture storage scope")
			return
		}
		if r.Method == http.MethodPut {
			b, e := io.ReadAll(io.LimitReader(r.Body, maxTravelDocumentBytes+1))
			if e != nil || !(bytes.Equal(b, ownerPDF) || bytes.Equal(b, memberPDF)) {
				w.WriteHeader(400)
				t.Error("unexpected synthetic attachment")
				return
			}
			mu.Lock()
			objects[r.URL.Path] = b
			puts++
			mu.Unlock()
			if bytes.Equal(b, memberPDF) {
				once.Do(func() { close(entered) })
				select {
				case <-release:
				case <-r.Context().Done():
					return
				}
			}
			w.WriteHeader(200)
			return
		}
		mu.Lock()
		defer mu.Unlock()
		switch r.Method {
		case http.MethodGet:
			b, ok := objects[r.URL.Path]
			if !ok {
				w.WriteHeader(404)
				return
			}
			w.Header().Set("Content-Type", "application/pdf")
			w.Header().Set("Content-Length", fmt.Sprint(len(b)))
			w.Write(b)
		case http.MethodDelete:
			delete(objects, r.URL.Path)
			deletes++
			w.WriteHeader(204)
		default:
			t.Error("unexpected storage method")
			w.WriteHeader(405)
		}
	}))
	defer provider.Close()
	defer unblock()
	for k, v := range map[string]string{"S3_ENDPOINT": provider.URL, "S3_BUCKET": "document-revocation-fixture", "S3_REGION": "us-east-1", "S3_ACCESS_KEY_ID": "fixture", "S3_SECRET_ACCESS_KEY": "fixture", "S3_FORCE_PATH_STYLE": "true"} {
		t.Setenv(k, v)
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret, storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	s.mountTravelDocuments(mux)
	owner := "/api/feed/travel/me/trips/" + trip + "/documents"
	member := "/api/feed/travel/shared/" + names[0] + "/" + trip + "/documents"
	makeUpload := func(actor int, path string, pdf []byte) *http.Request {
		t.Helper()
		body, contentType := documentTestMultipart(t, documentTestPart{"metadata", "", []byte(`{"kind":"ticket","name":"Synthetic ticket","shared":true}`)}, documentTestPart{"file", "fixture.pdf", pdf})
		r := httptest.NewRequest(http.MethodPost, path, bytes.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		r.Header.Set("Content-Type", contentType)
		return r
	}
	serve := func(r *http.Request) *httptest.ResponseRecorder {
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	call := func(actor int, method, path string, want int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := serve(r)
		if w.Code != want {
			t.Fatalf("actor=%d method=%s status=%d want=%d", actor, method, w.Code, want)
		}
		return w.Body.Bytes()
	}
	decode := func(w *httptest.ResponseRecorder) travelDocument {
		t.Helper()
		var d travelDocument
		if w.Code != 201 || json.Unmarshal(w.Body.Bytes(), &d) != nil || d.Attachment == nil {
			t.Fatalf("upload failed, status=%d", w.Code)
		}
		return d
	}
	ownerDoc := decode(serve(makeUpload(0, owner, ownerPDF)))
	var visible travelDocument
	if err = json.Unmarshal(call(1, http.MethodGet, member+"/"+ownerDoc.ID, 200), &visible); err != nil || visible.Attachment == nil {
		t.Fatal("initial authorized shared download missing", err)
	}
	r := makeUpload(1, member, memberPDF)
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() {
		defer close(done)
		done <- serve(r)
	}()
	defer func() {
		unblock()
		select {
		case <-done:
		case <-ctx.Done():
		}
	}()
	select {
	case <-entered:
	case <-ctx.Done():
		t.Fatal("upload did not enter storage barrier")
	}
	// Authorization before upload has finished; revoke before the write transaction.
	exec("DELETE FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", users[0], trip, users[1])
	var orphan string
	if err = db.QueryRow(ctx, "SELECT storage_ref FROM travel_document_file_cleanup WHERE creator_id=$1", users[1]).Scan(&orphan); err != nil {
		t.Fatal("no durable upload reservation", err)
	}
	unblock()
	select {
	case w := <-done:
		if w.Code != 404 {
			t.Fatalf("revoked upload status=%d want404", w.Code)
		}
	case <-ctx.Done():
		t.Fatal("revoked upload did not finish")
	}
	var count int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND creator_id=$3", users[0], trip, users[1]).Scan(&count); err != nil || count != 0 {
		t.Fatalf("revoked upload persisted %d rows: %v", count, err)
	}
	call(1, http.MethodGet, visible.Attachment.DownloadURL, 404)
	if b := call(0, http.MethodGet, ownerDoc.Attachment.DownloadURL, 200); !bytes.Equal(b, ownerPDF) {
		t.Fatal("owner attachment changed")
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM travel_document_file_cleanup WHERE storage_ref=$1 AND creator_id=$2 AND next_attempt_at>NOW()", orphan, users[1]).Scan(&count); err != nil || count != 1 {
		t.Fatalf("orphan cleanup reservation count=%d err=%v", count, err)
	}
	if ok, e := s.cleanupTravelDocument(ctx, orphan); e != nil || ok {
		t.Fatalf("premature orphan cleanup: %v %v", ok, e)
	}
	exec("UPDATE travel_document_file_cleanup SET next_attempt_at=NOW()-INTERVAL '1 second' WHERE storage_ref=$1", orphan)
	if ok, e := s.cleanupTravelDocument(ctx, orphan); e != nil || !ok {
		t.Fatalf("orphan cleanup: %v %v", ok, e)
	}
	mu.Lock()
	n, putCount, deleteCount := len(objects), puts, deletes
	mu.Unlock()
	if n != 1 || putCount != 2 || deleteCount != 1 {
		t.Fatalf("orphan cleanup objects=%d puts=%d deletes=%d", n, putCount, deleteCount)
	}
	if b := call(0, http.MethodGet, ownerDoc.Attachment.DownloadURL, 200); !bytes.Equal(b, ownerPDF) {
		t.Fatal("orphan cleanup removed owner attachment")
	}
	addMember()
	retry := decode(serve(makeUpload(1, member, memberPDF)))
	if b := call(1, http.MethodGet, retry.Attachment.DownloadURL, 200); !bytes.Equal(b, memberPDF) {
		t.Fatal("retry attachment bytes changed")
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND creator_id=$3", users[0], trip, users[1]).Scan(&count); err != nil || count != 1 {
		t.Fatalf("retry count=%d err=%v", count, err)
	}
	call(1, http.MethodDelete, member+"/"+retry.ID, 200)
	call(0, http.MethodDelete, owner+"/"+ownerDoc.ID, 200)
	if err = db.QueryRow(ctx, "SELECT count(*) FROM travel_document_file_cleanup WHERE creator_id=ANY($1::bigint[])", users[:]).Scan(&count); err != nil || count != 0 {
		t.Fatalf("cleanup queue count=%d err=%v", count, err)
	}
	mu.Lock()
	n, putCount, deleteCount = len(objects), puts, deletes
	mu.Unlock()
	if n != 0 || putCount != 3 || deleteCount != 3 {
		t.Fatalf("final objects=%d puts=%d deletes=%d", n, putCount, deleteCount)
	}
}
