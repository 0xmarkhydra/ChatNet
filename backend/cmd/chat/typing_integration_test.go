package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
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

func TestTypingActivityIntegration(t *testing.T) {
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
	var ids [3]int64
	var tokens [3]string
	for i := range ids {
		name := fmt.Sprintf("activity_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("activity-fixture", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	makeRoom := func(kind string, members []int64) int64 {
		t.Helper()
		var room int64
		if e := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,'activity fixture',$2) RETURNING id", kind, ids[0]).Scan(&room); e != nil {
			t.Fatal(e)
		}
		for _, id := range members {
			exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, id)
		}
		return room
	}
	direct := makeRoom("direct", ids[:2])
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	group := makeRoom("group", ids[:])
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	s := &server{db: db, redis: rdb}
	mux := http.NewServeMux()
	mux.Handle("POST /api/conversations/{id}/typing", authx.Middleware("activity-fixture", http.HandlerFunc(s.sendTyping)))
	call := func(actor int, room int64, body string, status int) {
		t.Helper()
		r := httptest.NewRequest("POST", fmt.Sprintf("/api/conversations/%d/typing", room), strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("activity %q: %d want %d: %s", body, w.Code, status, w.Body.String())
		}
	}
	subs := make([]*redis.PubSub, 3)
	channels := make([]<-chan *redis.Message, 3)
	for i := range subs {
		subs[i] = rdb.Subscribe(ctx, userChannel(ids[i]))
		defer subs[i].Close()
		if _, err = subs[i].Receive(ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = subs[i].Channel()
	}
	expect := func(actor, recipient int, room int64, activity string) {
		t.Helper()
		select {
		case m := <-channels[recipient]:
			var event realtimeEvent
			if e := json.Unmarshal([]byte(m.Payload), &event); e != nil || event.Type != "conversation.typing" || event.Activity != activity || event.ConversationID != room || event.SenderID != ids[actor] || event.DisplayName == "" {
				t.Fatalf("wrong event: %+v %v", event, e)
			}
		case <-time.After(2 * time.Second):
			t.Fatal("missing activity")
		}
	}
	none := func(recipient int) {
		t.Helper()
		select {
		case m := <-channels[recipient]:
			t.Fatalf("unexpected event %s", m.Payload)
		case <-time.After(150 * time.Millisecond):
		}
	}
	call(2, direct, "", 403)
	for _, bad := range []string{`{"activity":"walking"}`, `{"activity":""}`, `{"activity":4}`, `{"activity":null}`, `{"activity":`, `{} {}`} {
		call(0, direct, bad, 400)
	}
	call(0, direct, "", 204)
	expect(0, 1, direct, "typing")
	call(0, direct, `{"activity":"recording"}`, 204)
	none(1)
	none(0)
	time.Sleep(typingRateWindow)
	call(0, direct, `{"activity":"recording"}`, 204)
	expect(0, 1, direct, "recording")
	time.Sleep(typingRateWindow)
	call(0, direct, `{"activity":"uploading"}`, 204)
	expect(0, 1, direct, "uploading")
	time.Sleep(typingRateWindow)
	call(0, direct, `{"activity":"typing"}`, 204)
	expect(0, 1, direct, "typing")
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	call(0, direct, "", 403)
	call(1, direct, `{"activity":"recording"}`, 403)
	none(0)
	none(1)
	call(0, group, `{"activity":"uploading"}`, 204)
	expect(0, 2, group, "uploading")
	none(1)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	time.Sleep(typingRateWindow)
	call(0, direct, `{}`, 204)
	expect(0, 1, direct, "typing")
}
