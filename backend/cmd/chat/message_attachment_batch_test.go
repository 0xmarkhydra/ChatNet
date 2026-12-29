package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/mediax"
	"chatnet/internal/objectstore"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func attachmentBatchFixture(t testing.TB, db *pgxpool.Pool) (user, room, msg int64, token string) {
	t.Helper()
	ctx := context.Background()
	name := fmt.Sprintf("attachment_batch_%d", time.Now().UnixNano())
	if e := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&user); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=$1", user); e != nil {
			t.Error(e)
		}
	})
	if e := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','attachment fixture',$1) RETURNING id", user).Scan(&room); e != nil {
		t.Fatal(e)
	}
	t.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", room); e != nil {
			t.Error(e)
		}
	})
	if _, e := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", room, user); e != nil {
		t.Fatal(e)
	}
	if e := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'source') RETURNING id", room, user).Scan(&msg); e != nil {
		t.Fatal(e)
	}
	var e error
	token, e = authx.Sign("attachment-test", user, name, name)
	if e != nil {
		t.Fatal(e)
	}
	return
}

func attachmentBatchInputs(user int64, n int) []mediax.Attachment {
	a := make([]mediax.Attachment, n)
	kinds := []string{"file", "image", "audio", "video"}
	mimes := []string{"application/pdf", "image/png", "audio/mpeg", "video/mp4"}
	exts := []string{".pdf", ".png", ".mp3", ".mp4"}
	for i := range a {
		k := i % 4
		a[i] = mediax.Attachment{StorageRef: fmt.Sprintf("s3://fixture/chatnet/chat/%d/fixture-%03d%s", user, i, exts[k]), Name: fmt.Sprintf("Tệp được gửi %03d%s", i, exts[k]), ContentType: mimes[k], Kind: kinds[k], SizeBytes: int64(i + 7)}
	}
	return a
}

func insertMessageAttachmentsScalar(ctx context.Context, tx pgx.Tx, msg int64, a []mediax.Attachment) error {
	for i, item := range a {
		var id int64
		if e := tx.QueryRow(ctx, `INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`, msg, item.StorageRef, item.Name, item.ContentType, item.SizeBytes, item.Kind, i).Scan(&id); e != nil {
			return e
		}
		a[i].ID = id
	}
	return nil
}

func assertAttachmentBatch(t *testing.T, db *pgxpool.Pool, msg int64, want []mediax.Attachment, actual []mediax.Attachment) {
	t.Helper()
	rows, e := db.Query(context.Background(), "SELECT id,storage_ref,original_name,content_type,size_bytes,kind,position FROM message_attachments WHERE message_id=$1 ORDER BY position,id", msg)
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	if len(want) != len(actual) {
		t.Fatalf("response length %d want %d", len(actual), len(want))
	}
	seen := map[int64]bool{}
	i := 0
	for rows.Next() {
		var a mediax.Attachment
		var p int
		if e = rows.Scan(&a.ID, &a.StorageRef, &a.Name, &a.ContentType, &a.SizeBytes, &a.Kind, &p); e != nil {
			t.Fatal(e)
		}
		if i >= len(want) || p != i || a.ID <= 0 || seen[a.ID] {
			t.Fatalf("invalid row at %d: %+v pos=%d", i, a, p)
		}
		seen[a.ID] = true
		expected := want[i]
		expected.ID = a.ID
		expected.URL = ""
		response := actual[i]
		response.URL = ""
		if a != expected || response != a {
			t.Fatalf("position %d got %+v response %+v want %+v", i, a, response, expected)
		}
		i++
	}
	if e = rows.Err(); e != nil || i != len(want) {
		t.Fatalf("rows %d want %d: %v", i, len(want), e)
	}
}

func TestMessageAttachmentBatchIntegration(t *testing.T) {
	db := expiryMediaLockDB(t, nil)
	ctx := context.Background()
	user, room, _, _ := attachmentBatchFixture(t, db)
	for _, n := range []int{0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 100} {
		t.Run(fmt.Sprint(n), func(t *testing.T) {
			var mid int64
			if e := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'fixture') RETURNING id", room, user).Scan(&mid); e != nil {
				t.Fatal(e)
			}
			want := attachmentBatchInputs(user, n)
			// Legacy attachments may repeat references. Preserve original positions and metadata.
			if n > 3 {
				want[2].StorageRef = want[0].StorageRef
			}
			a := slices.Clone(want)
			tx, e := db.Begin(ctx)
			if e != nil {
				t.Fatal(e)
			}
			defer tx.Rollback(ctx)
			if e = insertMessageAttachments(ctx, tx, mid, a); e != nil {
				t.Fatal(e)
			}
			if e = tx.Commit(ctx); e != nil {
				t.Fatal(e)
			}
			assertAttachmentBatch(t, db, mid, want, a)
		})
	}
}

func TestMessageAttachmentBatchSendIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	db := expiryMediaLockDB(t, nil)
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	user, room, source, token := attachmentBatchFixture(t, db)
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	mock := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodHead {
			t.Errorf("unexpected storage method %s", r.Method)
			w.WriteHeader(405)
			return
		}
		w.Header().Set("Content-Type", "application/pdf")
		w.Header().Set("Content-Length", "7")
	}))
	defer mock.Close()
	t.Setenv("S3_ENDPOINT", mock.URL)
	t.Setenv("S3_BUCKET", "fixture")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	s := &server{db: db, redis: rdb, jwtSecret: "attachment-test", storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	mux.Handle("POST /api/conversations/{id}/messages", authx.Middleware("attachment-test", http.HandlerFunc(s.createMessage)))
	channel := authx.UserChannel(user)
	sub := rdb.Subscribe(ctx, channel)
	defer sub.Close()
	if _, e := sub.Receive(ctx); e != nil {
		t.Fatal(e)
	}
	send := func(body string, status int, wantError ...string) message {
		t.Helper()
		req := httptest.NewRequest("POST", fmt.Sprintf("/api/conversations/%d/messages", room), strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("status %d want %d: %s", w.Code, status, w.Body.String())
		}
		if len(wantError) > 0 && !strings.Contains(w.Body.String(), wantError[0]) {
			t.Fatal("unexpected failure phase")
		}
		var m message
		if status < 300 {
			if e := json.Unmarshal(w.Body.Bytes(), &m); e != nil {
				t.Fatal(e)
			}
		}
		return m
	}
	// The send handler publishes synchronously before returning. A marker
	// on the same channel checks both missing and extra messages without
	// sleeping, including rejected requests and idempotent retries.
	checkEvents := func(mid int64, want []mediax.Attachment) {
		t.Helper()
		wait, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		marker := "attachment-fixture-" + uuid.NewString()
		if n, err := rdb.Publish(wait, channel, marker).Result(); err != nil || n != 1 {
			t.Fatalf("marker subscribers=%d err=%v", n, err)
		}
		seen := false
		for {
			v, err := sub.ReceiveMessage(wait)
			if err != nil {
				t.Fatal(err)
			}
			if v.Channel == channel && v.Payload == marker {
				break
			}
			var ev realtimeEvent
			if mid == 0 || seen || v.Channel != channel || json.Unmarshal([]byte(v.Payload), &ev) != nil || ev.Type != "message" || ev.ConversationID != room || ev.Message == nil || ev.Message.ID != mid || ev.Message.ConversationID != room || ev.Message.SenderID != user {
				t.Fatal("unexpected or duplicate committed attachment event")
			}
			assertAttachmentBatch(t, db, mid, want, ev.Message.Attachments)
			seen = true
		}
		if seen != (mid != 0) {
			t.Fatal("missing committed attachment event")
		}
	}
	want := attachmentBatchInputs(user, 10)
	inputs := make([]mediax.AttachmentInput, len(want))
	for i := range want {
		want[i].Name = fmt.Sprintf("Tep-%d.pdf", i)
		want[i].ContentType = "application/pdf"
		want[i].Kind = "file"
		want[i].SizeBytes = 7
		inputs[i] = mediax.AttachmentInput{StorageRef: want[i].StorageRef, Name: want[i].Name}
	}
	raw, e := json.Marshal(inputs)
	if e != nil {
		t.Fatal(e)
	}
	body := fmt.Sprintf(`{"clientId":"batch-send","attachments":%s}`, raw)
	// A fixture-only injected failure on the middle attachment must roll back the entire send.
	if _, e = db.Exec(ctx, `CREATE FUNCTION attachment_batch_reject() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.original_name='Tep-5.pdf' THEN RAISE EXCEPTION 'fixture failure'; END IF; RETURN NEW; END $$; CREATE TRIGGER attachment_batch_reject BEFORE INSERT ON message_attachments FOR EACH ROW EXECUTE FUNCTION attachment_batch_reject()`); e != nil {
		t.Fatal(e)
	}
	drop := func() {
		t.Helper()
		if _, e := db.Exec(context.Background(), "DROP TRIGGER IF EXISTS attachment_batch_reject ON message_attachments; DROP FUNCTION IF EXISTS attachment_batch_reject()"); e != nil {
			t.Fatal(e)
		}
	}
	t.Cleanup(drop)
	refs := make([]string, len(want))
	for i := range want {
		refs[i] = want[i].StorageRef
	}
	checkRejected := func() {
		t.Helper()
		checkEvents(0, nil)
		var count int
		if e = db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE user_id=$1 AND client_id='batch-send'", user).Scan(&count); e != nil || count != 0 {
			t.Fatalf("partial message %d %v", count, e)
		}
		if e = db.QueryRow(ctx, "SELECT count(*) FROM message_attachments WHERE storage_ref=ANY($1::text[])", refs).Scan(&count); e != nil || count != 0 {
			t.Fatalf("partial attachments %d %v", count, e)
		}
	}
	for i, action := range []string{"RAISE EXCEPTION 'fixture failure';", "RETURN NULL;", "NEW.position := 6;"} {
		if i > 0 {
			if _, e = db.Exec(ctx, "CREATE OR REPLACE FUNCTION attachment_batch_reject() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF NEW.original_name='Tep-5.pdf' THEN "+action+" END IF; RETURN NEW; END $$"); e != nil {
				t.Fatal(e)
			}
		}
		send(body, 500)
		checkRejected()
	}
	drop()
	// All attachment inserts succeed, but a deferred trigger rejects COMMIT.
	// The retry must reuse the same client ID without any prior partial rows.
	func() {
		name := fmt.Sprintf("attachment_batch_commit_%d", user)
		if _, err := db.Exec(ctx, "CREATE FUNCTION "+name+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture attachment commit failure'; END $$"); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DROP FUNCTION "+name+"()")
		if _, err := db.Exec(ctx, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON message_attachments DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.original_name='Tep-5.pdf' AND NEW.storage_ref LIKE 's3://fixture/chatnet/chat/%d/%%') EXECUTE FUNCTION %s()", name, user, name)); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DROP TRIGGER "+name+" ON message_attachments")
		send(body, 500, "cannot save message")
		checkRejected()
	}()
	m := send(body, 201)
	assertAttachmentBatch(t, db, m.ID, want, m.Attachments)
	checkEvents(m.ID, want)
	retry := send(body, 200)
	if retry.ID != m.ID {
		t.Fatal("retry duplicated message")
	}
	assertAttachmentBatch(t, db, m.ID, want, retry.Attachments)
	checkEvents(0, nil)
	// Forward a source whose stored metadata and order must be preserved, including legacy >10.
	for _, n := range []int{5, 11} {
		a := attachmentBatchInputs(user, n)
		if _, e = db.Exec(ctx, "DELETE FROM message_attachments WHERE message_id=$1", source); e != nil {
			t.Fatal(e)
		}
		tx, e := db.Begin(ctx)
		if e != nil {
			t.Fatal(e)
		}
		if e = insertMessageAttachmentsScalar(ctx, tx, source, a); e != nil {
			_ = tx.Rollback(ctx)
			t.Fatal(e)
		}
		if e = tx.Commit(ctx); e != nil {
			t.Fatal(e)
		}
		fbody := fmt.Sprintf(`{"clientId":"batch-forward-%d","forwarded":true,"forwardSourceMessageId":%d}`, n, source)
		fm := send(fbody, 201)
		assertAttachmentBatch(t, db, fm.ID, a, fm.Attachments)
		checkEvents(fm.ID, a)
		for i := range a {
			if a[i].ID == fm.Attachments[i].ID {
				t.Fatal("reused source attachment ID")
			}
		}
		fr := send(fbody, 200)
		if fr.ID != fm.ID {
			t.Fatal("duplicate forward")
		}
		checkEvents(0, nil)
	}
}

func BenchmarkMessageAttachmentBatch(b *testing.B) {
	trace := &conversationQueryTrace{}
	db := expiryMediaLockDB(b, trace)
	ctx := context.Background()
	user, _, msg, _ := attachmentBatchFixture(b, db)
	for _, n := range []int{0, 1, 2, 4, 5, 6, 9, 10, 11, 100} {
		for _, variant := range []struct {
			name string
			fn   func(context.Context, pgx.Tx, int64, []mediax.Attachment) error
		}{{"scalar", insertMessageAttachmentsScalar}, {"candidate", insertMessageAttachments}} {
			b.Run(fmt.Sprintf("%d/%s", n, variant.name), func(b *testing.B) {
				a := attachmentBatchInputs(user, n)
				lat := make([]int64, b.N)
				var queries int64
				b.ReportAllocs()
				b.ResetTimer()
				for i := range lat {
					b.StopTimer()
					tx, e := db.Begin(ctx)
					if e != nil {
						b.Fatal(e)
					}
					trace.queries.Store(0)
					b.StartTimer()
					start := time.Now()
					e = variant.fn(ctx, tx, msg, a)
					lat[i] = time.Since(start).Nanoseconds()
					b.StopTimer()
					queries += trace.queries.Load()
					if e != nil {
						_ = tx.Rollback(ctx)
						b.Fatal(e)
					}
					if e = tx.Rollback(ctx); e != nil {
						b.Fatal(e)
					}
					b.StartTimer()
				}
				b.StopTimer()
				slices.Sort(lat)
				b.ReportMetric(float64(queries)/float64(b.N), "sql-queries/op")
				for _, q := range []int{50, 95, 99} {
					b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
				}
			})
		}
	}
}

// Alternate the two implementations in each iteration to reduce host-load bias
// when comparing tail latency. The independent benchmark above measures allocations.
func BenchmarkMessageAttachmentBatchPaired(b *testing.B) {
	db := expiryMediaLockDB(b, nil)
	ctx := context.Background()
	user, _, msg, _ := attachmentBatchFixture(b, db)
	methods := []func(context.Context, pgx.Tx, int64, []mediax.Attachment) error{insertMessageAttachmentsScalar, insertMessageAttachments}
	for _, n := range []int{1, 2, 4, 5, 6, 7, 8, 9, 10, 11} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			a := attachmentBatchInputs(user, n)
			lat := [2][]int64{make([]int64, b.N), make([]int64, b.N)}
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				for offset := 0; offset < 2; offset++ {
					which := (i + offset) % 2
					tx, e := db.Begin(ctx)
					if e != nil {
						b.Fatal(e)
					}
					start := time.Now()
					e = methods[which](ctx, tx, msg, a)
					lat[which][i] = time.Since(start).Nanoseconds()
					if e != nil {
						_ = tx.Rollback(ctx)
						b.Fatal(e)
					}
					if e = tx.Rollback(ctx); e != nil {
						b.Fatal(e)
					}
				}
			}
			b.StopTimer()
			for i, name := range []string{"old", "new"} {
				var total int64
				for _, v := range lat[i] {
					total += v
				}
				slices.Sort(lat[i])
				b.ReportMetric(float64(total)/float64(b.N), name+"-mean-ns")
				for _, q := range []int{50, 95, 99} {
					b.ReportMetric(float64(lat[i][(q*b.N+99)/100-1]), fmt.Sprintf("%s-p%d-ns", name, q))
				}
			}
		})
	}
}
