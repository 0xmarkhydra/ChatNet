package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"context"
	"encoding/json"
	"fmt"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"
)

func TestDeclineReplyIntegration(t *testing.T) {
	dsn, addr, chatURL := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR"), os.Getenv("CHATNET_TEST_CHAT_URL")
	if dsn == "" || addr == "" || chatURL == "" {
		t.Skip("isolated PostgreSQL, Redis and chat service required")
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
	const secret = "decline-reply-fixture"
	var ids [2]int64
	var tokens [2]string
	for i := range ids {
		name := fmt.Sprintf("decline_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		var sid string
		if err = db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour') RETURNING session_id::text", name+"-session", ids[i]).Scan(&sid); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign(secret, ids[i], name, name, sid)
		if err != nil {
			t.Fatal(err)
		}
	}
	var direct, group int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id", fmt.Sprintf("%d:%d", ids[0], ids[1]), ids[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','decline fixture',$1) RETURNING id", ids[0]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$3,'member'),($1,$4,'member'),($2,$3,'owner'),($2,$4,'member')", direct, group, ids[0], ids[1])
	exec("UPDATE users SET who_can_message='everyone' WHERE id=ANY($1::bigint[])", ids[:])
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, chatURL: chatURL}
	mux := http.NewServeMux()
	mux.Handle("POST /api/calls/{id}/decline", authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.declineCall)))
	makeCall := func(room int64) string {
		t.Helper()
		id, e := secureID("call_", 16)
		if e != nil {
			t.Fatal(e)
		}
		rn, e := secureID("cn_", 16)
		if e != nil {
			t.Fatal(e)
		}
		exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room) VALUES($1,$2,$3,'audio','ringing',$4)", id, room, ids[0], rn)
		exec("INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'participant',NULL)", id, ids[0], ids[1])
		return id
	}
	type reply struct {
		Status        string `json:"status"`
		MessageSent   *bool  `json:"messageSent"`
		MessageStatus string `json:"messageStatus"`
	}
	call := func(id, body string, status int) reply {
		t.Helper()
		r := httptest.NewRequest("POST", "/api/calls/"+id+"/decline", strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[1])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("decline status %d want %d: %s", w.Code, status, w.Body.String())
		}
		var out reply
		if status == 200 {
			if err = json.Unmarshal(w.Body.Bytes(), &out); err != nil {
				t.Fatal(err)
			}
		}
		return out
	}
	assertMessage := func(id string, want int) {
		t.Helper()
		var n int
		if e := db.QueryRow(ctx, "SELECT COUNT(*) FROM messages WHERE user_id=$1 AND client_id=$2", ids[1], declineReplyClientID(id, ids[1])).Scan(&n); e != nil || n != want {
			t.Fatalf("message count %d want %d: %v", n, want, e)
		}
	}
	assertDeclined := func(id string) {
		t.Helper()
		var d bool
		if e := db.QueryRow(ctx, "SELECT declined_at IS NOT NULL AND left_at IS NOT NULL FROM call_participants WHERE call_id=$1 AND user_id=$2", id, ids[1]).Scan(&d); e != nil || !d {
			t.Fatalf("not declined: %v", e)
		}
	}
	assertReply := func(out reply, sent bool, status string) {
		t.Helper()
		if out.MessageSent == nil || *out.MessageSent != sent || out.MessageStatus != status {
			t.Fatalf("bad reply: %+v", out)
		}
	}
	id := makeCall(direct)
	call(id, fmt.Sprintf(`{"message":%q}`, strings.Repeat("á", 201)), 400)
	quick := `{"message":"Gọi lại sau nhé"}`
	out := call(id, quick, 200)
	assertReply(out, true, "sent")
	if out.Status != "cancelled" {
		t.Fatal("direct call not cancelled")
	}
	assertDeclined(id)
	assertMessage(id, 1)
	assertReply(call(id, quick, 200), true, "sent")
	assertMessage(id, 1)
	assertReply(call(id, `{"message":"Changed text"}`, 200), false, "not_sent")
	assertMessage(id, 1)
	blocked := makeCall(direct)
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[0], ids[1])
	assertReply(call(blocked, quick, 200), false, "not_sent")
	assertDeclined(blocked)
	assertMessage(blocked, 0)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[0], ids[1])
	restricted := makeCall(group)
	exec("INSERT INTO group_settings(conversation_id,who_can_send) VALUES($1,'admins') ON CONFLICT(conversation_id) DO UPDATE SET who_can_send='admins'", group)
	assertReply(call(restricted, quick, 200), false, "not_sent")
	assertDeclined(restricted)
	assertMessage(restricted, 0)
	legacy := makeCall(direct)
	out = call(legacy, "", 200)
	if out.Status != "cancelled" || out.MessageSent != nil {
		t.Fatalf("legacy response changed: %+v", out)
	}
	assertDeclined(legacy)
	assertMessage(legacy, 0)
	failure := makeCall(direct)
	unavailable := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(503) }))
	defer unavailable.Close()
	s.chatURL = unavailable.URL
	assertReply(call(failure, quick, 200), false, "unconfirmed")
	assertDeclined(failure)
	assertMessage(failure, 0)
	s.chatURL = chatURL
	assertReply(call(failure, quick, 200), true, "sent")
	assertMessage(failure, 1)
}
