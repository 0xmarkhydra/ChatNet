package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMessageReportsIntegration(t *testing.T) {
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
	var ids [3]int64
	var tokens [3]string
	for i := range ids {
		name := fmt.Sprintf("mr_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("report-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id", directKey(ids[0], ids[1]), ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member'),($1,$3,'member')", room, ids[0], ids[1])
	message := func(sender int, body string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,$3) RETURNING id", room, ids[sender], body).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	target := message(1, "original report text")
	message(1, "adjacent private fixture")
	own := message(0, "own")
	exec("INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES($1,'chat/private-fixture.pdf','example.pdf','application/pdf',10,'file',0)", target)
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.Handle("POST /api/messages/{id}/report", authx.Middleware("report-test", http.HandlerFunc(s.reportMessage)))
	call := func(actor int, id int64, body string, status int) {
		t.Helper()
		r := httptest.NewRequest("POST", fmt.Sprintf("/api/messages/%d/report", id), strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("report %d got %d want %d: %s", id, w.Code, status, w.Body.String())
		}
	}
	reason := `{"reason":"harassment"}`
	call(2, target, reason, 404)
	call(0, own, reason, 400)
	call(0, target, `{"reason":"x","content":"fabricated"}`, 400)
	call(0, target, reason, 201)
	exec("UPDATE messages SET text='changed' WHERE id=$1", target)
	call(0, target, `{"reason":"retry"}`, 200)
	exec("UPDATE messages SET text='',deleted_at=NOW() WHERE id=$1", target)
	call(0, target, reason, 200)
	call(1, target, reason, 404)
	var text, storedReason string
	var attachments []byte
	var count int
	if err = db.QueryRow(ctx, "SELECT snapshot,reason,snapshot_attachments FROM message_reports WHERE reporter_id=$1 AND target_id=$2 AND encrypted=FALSE", ids[0], target).Scan(&text, &storedReason, &attachments); err != nil || text != "original report text" || storedReason != "harassment" {
		t.Fatalf("snapshot %q reason %q err %v", text, storedReason, err)
	}
	var files []map[string]any
	if err = json.Unmarshal(attachments, &files); err != nil || len(files) != 1 || files[0]["name"] != "example.pdf" || files[0]["storage_ref"] != nil || strings.Contains(string(attachments), "private-fixture") {
		t.Fatalf("snapshot attachment %s %v", attachments, err)
	}
	if err = db.QueryRow(ctx, "SELECT count(*) FROM message_reports WHERE reporter_id=$1", ids[0]).Scan(&count); err != nil || count != 1 {
		t.Fatalf("duplicate count %d %v", count, err)
	}
	// MLS reports only capture consenting reporter-supplied plaintext.
	devices := []string{testMLSUUID(t), testMLSUUID(t)}
	for i, d := range devices {
		exec("INSERT INTO e2ee_devices(id,user_id,identity_key,label) VALUES($1::uuid,$2,$3,'report fixture')", d, ids[i], make([]byte, 32))
	}
	exec("INSERT INTO e2ee_mls_groups(conversation_id,epoch) VALUES($1,1)", room)
	event := func(kind string) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO e2ee_mls_events(conversation_id,sender_user_id,sender_device_id,client_id,event_type,epoch,payload,signature,request_hash)
 VALUES($1,$2,$3::uuid,$4::uuid,$5,1,$6,$7,$8) RETURNING id`, room, ids[1], devices[1], testMLSUUID(t), kind, make([]byte, 32), make([]byte, 64), make([]byte, 32)).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	e1, e2, commit := event("application"), event("application"), event("commit")
	encrypted := func(device string, extra string) string {
		return fmt.Sprintf(`{"reason":"report","encrypted":true,"deviceId":%q%s}`, device, extra)
	}
	call(0, e1, encrypted(devices[0], `,"content":"decrypted fixture"`), 400)
	call(0, e1, encrypted(devices[1], `,"consent":true,"content":"decrypted fixture"`), 404)
	call(2, e1, encrypted(devices[0], ""), 404)
	call(0, commit, encrypted(devices[0], ""), 404)
	call(0, e1, encrypted(devices[0], `,"consent":true,"content":"decrypted fixture"`), 201)
	call(0, e2, encrypted(devices[0], ""), 201)
	var consent bool
	if err = db.QueryRow(ctx, "SELECT snapshot,consent FROM message_reports WHERE reporter_id=$1 AND encrypted AND target_id=$2", ids[0], e1).Scan(&text, &consent); err != nil || text != "decrypted fixture" || !consent {
		t.Fatalf("encrypted snapshot %q %v %v", text, consent, err)
	}
	if err = db.QueryRow(ctx, "SELECT snapshot,consent FROM message_reports WHERE reporter_id=$1 AND encrypted AND target_id=$2", ids[0], e2).Scan(&text, &consent); err != nil || text != "" || consent {
		t.Fatalf("metadata-only %q %v %v", text, consent, err)
	}
	for i := 3; i < maxDailyMessageReports; i++ {
		call(0, message(1, "quota fixture"), reason, 201)
	}
	call(0, message(1, "rate limit"), reason, 429)
	call(0, target, reason, 200)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
}
