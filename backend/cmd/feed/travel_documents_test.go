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
	"maps"
	"mime/multipart"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"
)

func TestTravelDocumentTextRange(t *testing.T) {
	for _, tc := range []struct {
		text     string
		min, max int
		want     bool
	}{
		{"", 0, 120, true},
		{"", 1, 120, false},
		{strings.Repeat("\u1ec5", 120), 1, 120, true},
		{strings.Repeat("\u1ec5", 121), 1, 120, false},
		{strings.Repeat("a", 180), 1, 180, true},
		{strings.Repeat("a", 181), 1, 180, false},
		{"a\tb", 1, 180, false},
	} {
		if got := travelDocumentText(tc.text, tc.min, tc.max); got != tc.want {
			t.Fatalf("length range %d..%d: got %v want %v", tc.min, tc.max, got, tc.want)
		}
	}
}

func TestTravelDocumentsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cfg, err := disposableFeedReactionDBConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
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
	var names [3]string
	var tokens [4]string
	var keys []string
	startBucket := time.Now().Unix() / 60
	defer func() {
		c, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		for bucket := startBucket; bucket <= time.Now().Unix()/60; bucket++ {
			for _, uid := range ids {
				if uid == 0 {
					continue
				}
				for _, scope := range []string{"travel-documents-list", "travel-documents-write"} {
					keys = append(keys, fmt.Sprintf("chatnet:rate:feed:%s:%d:%d", scope, bucket, uid))
				}
			}
		}
		if len(keys) > 0 {
			if e := rdb.Del(c, keys...).Err(); e != nil {
				t.Error(e)
			}
		}
	}()
	for i := range ids {
		names[i] = fmt.Sprintf("docs_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		device := func(index int) {
			t.Helper()
			sid := uuid.NewString()
			sessionKeys := []string{fmt.Sprintf("chatnet:auth:session:active:%d:%s", ids[i], sid), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", ids[i], sid)}
			if n, e := rdb.Exists(ctx, sessionKeys...).Result(); e != nil || n != 0 {
				t.Fatalf("fixture session collision %d: %v", n, e)
			}
			keys = append(keys, sessionKeys...)
			exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+INTERVAL '1 hour',$3::uuid)", names[i]+sid, ids[i], sid)
			tokens[index], err = authx.Sign(secret, ids[i], names[i], names[i], sid)
			if err != nil {
				t.Fatal(err)
			}
		}
		device(i)
		if i == 2 {
			device(3)
		}
	}
	trip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'documents fixture','fixture','2026-12-24','2026-12-25')", ids[0], trip)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[0], trip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE)", ids[0], trip, ids[1])
	var mu sync.Mutex
	objects := map[string][]byte{}
	puts, deletes := 0, 0
	var lastDelete string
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
			deletes++
			lastDelete = r.URL.Path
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
		if method == "GET" && strings.HasSuffix(strings.SplitN(path, "?", 2)[0], "/documents") && w.Header().Get("Cache-Control") != "private, no-store" {
			t.Fatal("document list response cacheable")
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
	// Test another owner's file to keep the original 10 writes/minute contract
	// and prove a failed replacement cannot remove an unrelated trip's PDF.
	secondaryTrip := uuid.NewString()
	exec("INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date) VALUES($1,$2::uuid,'secondary fixture','fixture','2026-12-24','2026-12-25')", ids[2], secondaryTrip)
	defer db.Exec(context.Background(), "DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid", ids[2], secondaryTrip)
	exec("INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) VALUES($1,$2::uuid,$3,TRUE)", ids[2], secondaryTrip, ids[1])
	secondaryOwner := "/api/feed/travel/me/trips/" + secondaryTrip + "/documents"
	secondaryMember := "/api/feed/travel/shared/" + names[2] + "/" + secondaryTrip + "/documents"
	secondaryPDF := []byte("%PDF-1.7\nsecondary original fixture\n")
	replacementPDF := []byte("%PDF-1.7\nsecondary replacement fixture\n")
	secondDoc := decode(upload(2, "POST", secondaryOwner, sharedMeta, secondaryPDF, 201))
	secondaryPath := secondaryOwner + "/" + secondDoc.ID
	secondaryMemberPath := secondaryMember + "/" + secondDoc.ID
	originalMemberDoc := decode(jsonCall(1, "GET", secondaryMemberPath, "", 200))
	secondDeviceDoc := decode(jsonCall(3, "GET", secondaryPath, "", 200))
	if secondDoc.Attachment == nil || originalMemberDoc.Attachment == nil || secondDeviceDoc.Attachment == nil {
		t.Fatal("secondary document missing file")
	}
	jsonCall(0, "GET", secondaryMemberPath, "", 404)
	refOf := func() string {
		t.Helper()
		var ref string
		if e := db.QueryRow(ctx, "SELECT storage_ref FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid", ids[2], secondaryTrip, secondDoc.ID).Scan(&ref); e != nil {
			t.Fatal(e)
		}
		return ref
	}
	originalRef := refOf()
	objectPath := func(ref string) string { return "/" + strings.TrimPrefix(ref, "s3://") }
	storeSnapshot := func() (map[string][]byte, int, int) {
		mu.Lock()
		defer mu.Unlock()
		copy := map[string][]byte{}
		for name, b := range objects {
			copy[name] = bytes.Clone(b)
		}
		return copy, puts, deletes
	}
	docsSnapshot := func() string {
		t.Helper()
		var rows string
		if e := db.QueryRow(ctx, `SELECT jsonb_agg(to_jsonb(d) ORDER BY d.user_id,d.trip_id,d.id)::text FROM travel_documents d WHERE d.user_id=ANY($1)`, []int64{ids[0], ids[2]}).Scan(&rows); e != nil {
			t.Fatal(e)
		}
		return rows
	}
	queueSnapshot := func() string {
		t.Helper()
		var rows string
		if e := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.storage_ref),'[]'::jsonb)::text FROM travel_document_file_cleanup q WHERE creator_id=ANY($1)`, []int64{ids[0], ids[2]}).Scan(&rows); e != nil {
			t.Fatal(e)
		}
		return rows
	}
	fault := func(table, event, predicate string, attempt func()) {
		t.Helper()
		ident := fmt.Sprintf("document_commit_fixture_%d", ids[2])
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture document commit fault'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", ident, event, table, predicate, ident))
		defer exec("DROP TRIGGER " + ident + " ON " + table)
		attempt()
	}
	beforeDocs, beforeQueue := docsSnapshot(), queueSnapshot()
	if beforeQueue != "[]" {
		t.Fatal("fixture queue not empty before recovery")
	}
	beforeObjects, beforePuts, beforeDeletes := storeSnapshot()
	fault("travel_documents", "UPDATE", fmt.Sprintf("NEW.user_id=%d AND NEW.id='%s'::uuid", ids[2], secondDoc.ID), func() {
		upload(2, "PUT", secondaryPath, sharedMeta, replacementPDF, 503)
	})
	if docsSnapshot() != beforeDocs || refOf() != originalRef {
		t.Fatal("failed replacement changed document metadata")
	}
	var orphan string
	var notDue bool
	if e := db.QueryRow(ctx, "SELECT storage_ref,next_attempt_at>NOW() FROM travel_document_file_cleanup WHERE creator_id=$1", ids[2]).Scan(&orphan, &notDue); e != nil || !notDue || orphan == originalRef {
		t.Fatal("missing unique failed upload reservation", e)
	}
	var countQueue int
	if e := db.QueryRow(ctx, "SELECT count(*) FROM travel_document_file_cleanup WHERE creator_id=ANY($1)", []int64{ids[0], ids[2]}).Scan(&countQueue); e != nil || countQueue != 1 {
		t.Fatalf("unexpected reservation count %d: %v", countQueue, e)
	}
	afterObjects, afterPuts, afterDeletes := storeSnapshot()
	if !bytes.Equal(afterObjects[objectPath(orphan)], replacementPDF) || afterPuts != beforePuts+1 || afterDeletes != beforeDeletes {
		t.Fatal("replacement failure touched unexpected storage")
	}
	delete(afterObjects, objectPath(orphan))
	if !maps.EqualFunc(beforeObjects, afterObjects, bytes.Equal) {
		t.Fatal("replacement failure changed protected file bytes")
	}
	for _, v := range []struct {
		actor int
		link  string
	}{{2, secondDoc.Attachment.DownloadURL}, {3, secondDeviceDoc.Attachment.DownloadURL}, {1, originalMemberDoc.Attachment.DownloadURL}} {
		if !bytes.Equal(request(v.actor, "GET", v.link, "", nil, 200), secondaryPDF) {
			t.Fatal("old authorized file unavailable after rollback")
		}
	}
	jsonCall(0, "GET", secondaryMemberPath, "", 404)
	if ok, e := s.cleanupTravelDocument(ctx, orphan); e != nil || ok {
		t.Fatalf("premature orphan cleanup %v %v", ok, e)
	}
	// A second independently reserved upload exercises exact per-job isolation
	// while the failed replacement and both active PDFs coexist.
	independentPDF := []byte("%PDF-1.7\nindependent interrupted upload fixture\n")
	independent, e := s.uploadTravelDocument(ctx, ids[2], travelDocumentUpload{
		file: travelDocumentFile{Name: "independent.pdf", ContentType: "application/pdf", SizeBytes: int64(len(independentPDF))},
		data: independentPDF,
	})
	if e != nil || independent.storageRef == "" || independent.storageRef == orphan || independent.storageRef == originalRef {
		t.Fatal("independent reservation unavailable", e)
	}
	exec("UPDATE travel_document_file_cleanup SET next_attempt_at=NOW()-INTERVAL '1 second' WHERE storage_ref=ANY($1) AND creator_id=$2", []string{orphan, independent.storageRef}, ids[2])
	dueQueue := queueSnapshot()
	dueObjects, _, dueDeleteCalls := storeSnapshot()
	if !bytes.Equal(dueObjects[objectPath(independent.storageRef)], independentPDF) || !bytes.Equal(dueObjects[objectPath(orphan)], replacementPDF) {
		t.Fatal("missing independently queued bytes")
	}
	lastTarget := func(ref string) {
		t.Helper()
		mu.Lock()
		defer mu.Unlock()
		if lastDelete != objectPath(ref) {
			t.Fatal("cleanup called wrong storage path")
		}
	}
	// Storage fails first. A subsequent deadline UPDATE also fails at COMMIT;
	// durable retry metadata and every stored byte must remain unchanged.
	mu.Lock()
	failDelete = true
	mu.Unlock()
	fault("travel_document_file_cleanup", "UPDATE", fmt.Sprintf("NEW.storage_ref='%s'", orphan), func() {
		if ok, e := s.cleanupTravelDocument(ctx, orphan); e == nil || ok {
			t.Fatalf("cleanup retry deadline fault %v %v", ok, e)
		}
	})
	mu.Lock()
	failDelete = false
	mu.Unlock()
	afterDeadline, _, deadlineCalls := storeSnapshot()
	lastTarget(orphan)
	if queueSnapshot() != dueQueue || docsSnapshot() != beforeDocs || !maps.EqualFunc(dueObjects, afterDeadline, bytes.Equal) || deadlineCalls != dueDeleteCalls+1 {
		t.Fatal("failed retry deadline commit changed queue or protected objects")
	}
	// Now external deletion succeeds, but the queue DELETE commit fails.
	// Exactly the targeted orphan may disappear; its durable job must survive.
	fault("travel_document_file_cleanup", "DELETE", fmt.Sprintf("OLD.storage_ref='%s'", orphan), func() {
		if ok, e := s.cleanupTravelDocument(ctx, orphan); e == nil || ok {
			t.Fatalf("cleanup post-storage commit fault %v %v", ok, e)
		}
	})
	afterStorage, _, storageCalls := storeSnapshot()
	lastTarget(orphan)
	delete(dueObjects, objectPath(orphan))
	if queueSnapshot() != dueQueue || docsSnapshot() != beforeDocs || !maps.EqualFunc(dueObjects, afterStorage, bytes.Equal) || storageCalls != deadlineCalls+1 {
		t.Fatal("cleanup commit failure lost durable job or wrong bytes")
	}
	if !bytes.Equal(request(3, "GET", secondDeviceDoc.Attachment.DownloadURL, "", nil, 200), secondaryPDF) || !bytes.Equal(request(0, "GET", d.Attachment.DownloadURL, "", nil, 200), newPDF) {
		t.Fatal("cleanup commit failure harmed active PDFs")
	}
	var independentBefore string
	if e := db.QueryRow(ctx, "SELECT to_jsonb(q)::text FROM travel_document_file_cleanup q WHERE storage_ref=$1", independent.storageRef).Scan(&independentBefore); e != nil {
		t.Fatal(e)
	}
	// DELETE of the absent target is idempotent in the local storage fixture.
	// Its retry must clear the durable job without touching the other job.
	if ok, e := s.cleanupTravelDocument(ctx, orphan); e != nil || !ok {
		t.Fatalf("failed upload cleanup retry %v %v", ok, e)
	}
	lastTarget(orphan)
	retriedObjects, _, retryCalls := storeSnapshot()
	var independentAfter string
	if e := db.QueryRow(ctx, "SELECT to_jsonb(q)::text FROM travel_document_file_cleanup q WHERE storage_ref=$1", independent.storageRef).Scan(&independentAfter); e != nil || independentAfter != independentBefore {
		t.Fatal("unrelated queue job changed", e)
	}
	var remaining int
	if e := db.QueryRow(ctx, "SELECT count(*) FROM travel_document_file_cleanup WHERE creator_id=ANY($1)", []int64{ids[0], ids[2]}).Scan(&remaining); e != nil || remaining != 1 {
		t.Fatal("cleanup retry queue count", remaining, e)
	}
	if !maps.EqualFunc(afterStorage, retriedObjects, bytes.Equal) || retryCalls != storageCalls+1 || docsSnapshot() != beforeDocs {
		t.Fatal("cleanup retry touched unrelated objects")
	}
	if ok, e := s.cleanupTravelDocument(ctx, orphan); e != nil || ok {
		t.Fatalf("completed cleanup replay %v %v", ok, e)
	}
	_, _, replayCalls := storeSnapshot()
	if replayCalls != retryCalls {
		t.Fatal("completed job replay issued storage DELETE")
	}
	if ok, e := s.cleanupTravelDocument(ctx, independent.storageRef); e != nil || !ok {
		t.Fatalf("independent cleanup %v %v", ok, e)
	}
	lastTarget(independent.storageRef)
	cleaned, _, _ := storeSnapshot()
	if !maps.EqualFunc(beforeObjects, cleaned, bytes.Equal) || queueSnapshot() != beforeQueue || docsSnapshot() != beforeDocs {
		t.Fatal("orphan cleanup changed protected files or rows")
	}
	if !bytes.Equal(request(0, "GET", d.Attachment.DownloadURL, "", nil, 200), newPDF) {
		t.Fatal("foreign original document changed")
	}
	replaced := decode(upload(3, "PUT", secondaryPath, sharedMeta, replacementPDF, 200))
	if replaced.ID != secondDoc.ID || replaced.Attachment == nil || !replaced.Shared {
		t.Fatal("replacement identity or access changed")
	}
	request(2, "GET", secondDoc.Attachment.DownloadURL, "", nil, 403)
	request(1, "GET", originalMemberDoc.Attachment.DownloadURL, "", nil, 403)
	newMemberDoc := decode(jsonCall(1, "GET", secondaryMemberPath, "", 200))
	if newMemberDoc.Attachment == nil || !bytes.Equal(request(1, "GET", newMemberDoc.Attachment.DownloadURL, "", nil, 200), replacementPDF) || !bytes.Equal(request(3, "GET", replaced.Attachment.DownloadURL, "", nil, 200), replacementPDF) {
		t.Fatal("replacement bytes wrong")
	}
	replacementRef := refOf()
	if replacementRef == originalRef || replacementRef == orphan {
		t.Fatal("replacement reused a prior storage reference")
	}
	if ok, e := s.cleanupTravelDocument(ctx, originalRef); e != nil || !ok {
		t.Fatalf("old document cleanup %v %v", ok, e)
	}
	predeleteDocs, predeleteQueue := docsSnapshot(), queueSnapshot()
	if predeleteQueue != "[]" {
		t.Fatal("replacement leaves reservation")
	}
	predeleteObjects, _, predeleteCalls := storeSnapshot()
	fault("travel_documents", "DELETE", fmt.Sprintf("OLD.user_id=%d AND OLD.id='%s'::uuid", ids[2], secondDoc.ID), func() { jsonCall(2, "DELETE", secondaryPath, "", 503) })
	preserved, _, calls := storeSnapshot()
	if docsSnapshot() != predeleteDocs || queueSnapshot() != predeleteQueue || !maps.EqualFunc(predeleteObjects, preserved, bytes.Equal) || calls != predeleteCalls {
		t.Fatal("failed metadata delete changed queue or physical storage")
	}
	if !bytes.Equal(request(3, "GET", replaced.Attachment.DownloadURL, "", nil, 200), replacementPDF) || !bytes.Equal(request(1, "GET", newMemberDoc.Attachment.DownloadURL, "", nil, 200), replacementPDF) {
		t.Fatal("delete rollback changed authorized file")
	}
	_ = jsonCall(3, "DELETE", secondaryPath, "", 200)
	jsonCall(2, "GET", secondaryPath, "", 404)
	request(1, "GET", newMemberDoc.Attachment.DownloadURL, "", nil, 404)
	request(3, "GET", replaced.Attachment.DownloadURL, "", nil, 404)
	deletedObjects, _, actualCalls := storeSnapshot()
	delete(predeleteObjects, objectPath(replacementRef))
	if !maps.EqualFunc(predeleteObjects, deletedObjects, bytes.Equal) || actualCalls != predeleteCalls+1 || queueSnapshot() != "[]" {
		t.Fatal("delete retry removed wrong object or leaked reservation")
	}
	if !bytes.Equal(request(0, "GET", d.Attachment.DownloadURL, "", nil, 200), newPDF) {
		t.Fatal("delete retry harmed foreign document")
	}
	// Pagination filters visibility before applying offsets, including ties
	// and a document ID that is also present in an unrelated trip.
	pageIDs := []string{
		"00000000-0000-4000-8000-000000000001",
		"00000000-0000-4000-8000-000000000002",
		"00000000-0000-4000-8000-000000000003",
		"00000000-0000-4000-8000-000000000004",
		"00000000-0000-4000-8000-000000000005",
	}
	for i, spec := range []struct {
		creator int
		shared  bool
		day     string
	}{
		{2, true, "2026-12-24"},
		{1, true, "2026-12-24"},
		{2, false, "2026-12-25"},
		{1, false, "2026-12-25"},
		{2, true, "2026-12-23"},
	} {
		exec("INSERT INTO travel_documents(user_id,trip_id,id,creator_id,kind,name,booking_code,shared,updated_at) VALUES($1,$2::uuid,$3::uuid,$4,'ticket','pagination fixture',$5,$6,$7::timestamptz)", ids[2], secondaryTrip, pageIDs[i], ids[spec.creator], "page-"+fmt.Sprint(i), spec.shared, spec.day)
	}
	exec("INSERT INTO travel_documents(user_id,trip_id,id,creator_id,kind,name,booking_code,shared) VALUES($1,$2::uuid,$3::uuid,$1,'ticket','foreign fixture','foreign-booking',TRUE)", ids[0], trip, pageIDs[0])
	checkPage := func(actor int, path, query string, next int, want ...string) {
		t.Helper()
		raw := jsonCall(actor, "GET", path+query, "", 200)
		var v struct {
			Items      []travelDocument `json:"items"`
			NextOffset *int             `json:"nextOffset"`
		}
		if e := json.Unmarshal(raw, &v); e != nil || v.Items == nil {
			t.Fatal("invalid document page", e)
		}
		var actual []string
		for _, item := range v.Items {
			actual = append(actual, item.ID)
			i := slices.Index(pageIDs, item.ID)
			if i < 0 || item.Attachment != nil || item.BookingCode != "page-"+fmt.Sprint(i) {
				t.Fatal("foreign trip or attachment leaked")
			}
		}
		if !slices.Equal(actual, want) || (next < 0 && v.NextOffset != nil) || (next >= 0 && (v.NextOffset == nil || *v.NextOffset != next)) {
			t.Fatalf("document page IDs %v want %v, next offset %v want %d", actual, want, v.NextOffset, next)
		}
	}
	checkPage(2, secondaryOwner, "?limit=2", 2, pageIDs[2], pageIDs[0])
	checkPage(3, secondaryOwner, "?limit=2&offset=2", -1, pageIDs[1], pageIDs[4])
	checkPage(1, secondaryMember, "?limit=2", 2, pageIDs[3], pageIDs[0])
	checkPage(1, secondaryMember, "?limit=2&offset=2", -1, pageIDs[1], pageIDs[4])
	checkPage(1, secondaryMember, "?offset=4", -1)
	checkPage(2, secondaryOwner, "?limit=100&offset=100000", -1)
	for _, q := range []string{"?limit=0", "?limit=101", "?limit=bad", "?offset=-1", "?offset=100001", "?offset=bad"} {
		jsonCall(1, "GET", secondaryMember+q, "", 400)
	}
	jsonCall(0, "GET", secondaryMember, "", 404)
	// Removing the contributor must remove their shared document from the
	// owner's next list without deleting either creator's existing rows.
	pageBefore := docsSnapshot()
	exec("DELETE FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3", ids[2], secondaryTrip, ids[1])
	checkPage(2, secondaryOwner, "", -1, pageIDs[2], pageIDs[0], pageIDs[4])
	jsonCall(1, "GET", secondaryMember, "", 404)
	if docsSnapshot() != pageBefore {
		t.Fatal("list or revocation changed durable document metadata")
	}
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
