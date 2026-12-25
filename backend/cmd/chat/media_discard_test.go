package main

import (
	"context"
	"encoding/json"

	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"

	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"

	"chatnet/internal/objectstore"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestMediaDiscardIntegration(t *testing.T) {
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
		if err = database.MigrateScheduledMessages(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	var ids [2]int64
	var tokens [2]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("ttl_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("ttl-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','expiry fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, ids[0], ids[1])
	var gets, deletes atomic.Int32
	var fail atomic.Bool
	fail.Store(true)
	storageMock := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method == "HEAD" {
			w.Header().Set("Content-Type", "application/pdf")
			w.Header().Set("Content-Length", "7")
			w.WriteHeader(200)
			return
		}
		if r.Method == "GET" {
			gets.Add(1)
			w.Header().Set("Content-Type", "application/pdf")
			w.Write([]byte("fixture"))
			return
		}
		if r.Method == "DELETE" && (strings.HasSuffix(r.URL.Path, "/expired.pdf") || strings.Contains(r.URL.Path, "/race-")) {
			deletes.Add(1)
			if fail.Load() {
				w.WriteHeader(500)
				return
			}
			w.WriteHeader(204)
			return
		}
		t.Errorf("unexpected storage operation %s", r.Method)
		w.WriteHeader(404)
	}))
	defer storageMock.Close()
	t.Setenv("S3_ENDPOINT", storageMock.URL)
	t.Setenv("S3_BUCKET", "fixture")
	t.Setenv("S3_REGION", "us-east-1")
	t.Setenv("S3_ACCESS_KEY_ID", "fixture")
	t.Setenv("S3_SECRET_ACCESS_KEY", "fixture")
	t.Setenv("S3_FORCE_PATH_STYLE", "true")
	s := &server{db: db, redis: rdb, jwtSecret: "ttl-test", storage: objectstore.NewFromEnv()}
	mux := http.NewServeMux()
	mount := func(path string, h http.HandlerFunc) { mux.Handle(path, authx.Middleware("ttl-test", h)) }
	mount("POST /api/conversations/{id}/messages", s.createMessage)
	mount("GET /api/conversations/{id}/messages", s.listMessages)
	mount("GET /api/conversations", s.listConversations)
	mount("GET /api/chat/search", s.quickChatSearch)
	mount("GET /api/conversations/{id}/shared", s.listSharedContent)
	mount("GET /api/conversations/{id}/pins", s.listPinnedMessages)
	mount("GET /api/conversations/unread", s.unreadSummary)
	mount("POST /api/conversations/saved/source/{sourceId}", s.saveSourceMessage)
	mount("POST /api/messages/{id}/report", s.reportMessage)
	mount("PUT /api/messages/{id}", s.editMessage)
	mount("POST /api/conversations/{id}/scheduled-messages", s.scheduleMessage)
	mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	base := fmt.Sprintf("/api/conversations/%d/messages", room)
	ref := func(name string) string { return fmt.Sprintf("s3://fixture/chatnet/chat/%d/%s.pdf", ids[0], name) }
	discard := func(refs ...string) string {
		b, _ := json.Marshal(map[string]any{"storageRefs": refs})
		return string(b)
	}
	send := func(r string) string {
		return fmt.Sprintf(`{"text":"fixture","attachments":[{"storageRef":%q,"name":"fixture.pdf"}]}`, r)
	}
	state := func(r string) string {
		var v string
		if e := db.QueryRow(ctx, "SELECT COALESCE((SELECT state FROM expired_message_media WHERE storage_ref=$1),'')", r).Scan(&v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	mount("POST /api/media/discard", s.discardMedia)
	unused := ref("expired")
	defer db.Exec(context.Background(), "DELETE FROM expired_message_media WHERE owner_id=$1", ids[0])
	call(0, "POST", "/api/media/discard", discard(unused, "bad"), 400)
	if state(unused) != "" {
		t.Fatal("partial discard")
	}
	call(1, "POST", "/api/media/discard", discard(unused), 400)
	call(0, "POST", "/api/media/discard", discard(unused), 204)
	call(0, "POST", "/api/media/discard", discard(unused), 204)
	if state(unused) != "pending" {
		t.Fatal("not pending")
	}
	call(0, "POST", base, send(unused), 409)
	exec("UPDATE expired_message_media SET created_at=to_timestamp(0) WHERE storage_ref=$1", unused)
	if _, e := s.deleteOneExpiredMedia(ctx); e == nil {
		t.Fatal("expected storage failure")
	}
	fail.Store(false)
	exec("UPDATE expired_message_media SET created_at=to_timestamp(0) WHERE storage_ref=$1", unused)
	if _, e := s.deleteOneExpiredMedia(ctx); e != nil {
		t.Fatal(e)
	}
	if state(unused) != "deleted" || deletes.Load() != 2 {
		t.Fatal(state(unused), deletes.Load())
	}
	call(0, "POST", "/api/media/discard", discard(unused), 204)
	if state(unused) != "deleted" {
		t.Fatal("tombstone reset")
	}
	used := ref("used")
	var msg int64
	if e := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'fixture') RETURNING id", room, ids[0]).Scan(&msg); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'used.pdf','application/pdf',7,'file')", msg, used)
	call(0, "POST", "/api/media/discard", discard(used), 204)
	if state(used) != "" {
		t.Fatal("referenced file marked")
	}
	exec("INSERT INTO expired_message_media(storage_ref,owner_id) VALUES($1,$2)", used, ids[0])
	call(0, "POST", fmt.Sprintf("/api/conversations/saved/source/%d", msg), "{}", 409)

	// Another spelling of a stored path still counts as a use and cannot be sent.
	aliased := ref("aliased")
	exec("INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'a.pdf','application/pdf',7,'file')", msg, strings.Replace(aliased, "/aliased", "//aliased", 1))
	call(0, "POST", "/api/media/discard", discard(aliased), 204)
	if state(aliased) != "" {
		t.Fatal("aliased file marked")
	}
	call(0, "POST", base, send(strings.Replace(ref("other"), "/other", "/./other", 1)), 400)

	postRef, storyRef, groupRef, commentRef := ref("post"), ref("story"), ref("group"), ref("comment")
	var post int64
	if e := db.QueryRow(ctx, "INSERT INTO posts(user_id,content) VALUES($1,'fixture') RETURNING id", ids[0]).Scan(&post); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'fixture.png','image/png',7,'image')", post, postRef)
	exec("INSERT INTO stories(user_id,storage_ref,original_name,content_type,size_bytes,kind) VALUES($1,$2,'fixture.png','image/png',7,'image')", ids[0], storyRef)
	exec("UPDATE conversations SET group_avatar_ref=$2 WHERE id=$1", room, groupRef)
	exec("INSERT INTO comments(post_id,user_id,content,attachments) VALUES($1,$2,'fixture',jsonb_build_array(jsonb_build_object('storageRef',$3::text)))", post, ids[0], commentRef)
	free := ref("race-mixed")
	call(0, "POST", "/api/media/discard", discard(postRef, storyRef, free, groupRef, commentRef), 204)
	if state(free) != "pending" {
		t.Fatal("unused file in a mixed list kept")
	}
	exec("DELETE FROM expired_message_media WHERE storage_ref=$1", free)
	for _, r := range []string{postRef, storyRef, groupRef, commentRef} {
		if state(r) != "" {
			t.Fatal("referenced file marked", r)
		}
	}
	for i := 0; i < 20; i++ {
		r := ref(fmt.Sprintf("race-%d", i))
		result := make(chan int, 1)
		go func() {
			req := httptest.NewRequest("POST", base, strings.NewReader(send(r))).WithContext(ctx)
			req.Header.Set("Authorization", "Bearer "+tokens[0])
			w := httptest.NewRecorder()
			mux.ServeHTTP(w, req)
			result <- w.Code
		}()
		call(0, "POST", "/api/media/discard", discard(r), 204)
		code := <-result
		var count int
		if e := db.QueryRow(ctx, "SELECT count(*) FROM message_attachments WHERE storage_ref=$1", r).Scan(&count); e != nil {
			t.Fatal(e)
		}
		if code == 201 && count == 1 && state(r) == "" {
			continue
		}
		if code != 409 || count != 0 || state(r) != "pending" {
			t.Fatal("race", i, code, count, state(r))
		}
		exec("UPDATE expired_message_media SET created_at=to_timestamp(0) WHERE storage_ref=$1", r)
		if _, e := s.deleteOneExpiredMedia(ctx); e != nil {
			t.Fatal(e)
		}
		if state(r) != "deleted" {
			t.Fatal("not deleted", r)
		}
	}
}
