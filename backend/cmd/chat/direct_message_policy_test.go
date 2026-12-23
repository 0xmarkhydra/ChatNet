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
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestDirectMessagePrivacyIntegration(t *testing.T) {
	dsn, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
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
	if err = database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	const secret = "direct-privacy-synthetic"
	var ids [4]int64
	var tokens [4]string
	var names [4]string
	for i := range ids {
		names[i] = fmt.Sprintf("dm_privacy_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/privacy": s.getPrivacy, "PUT /api/privacy": s.updatePrivacy,
		"POST /api/conversations/direct":                  s.createDirect,
		"POST /api/conversations/{id}/messages":           s.createMessage,
		"POST /api/conversations/{id}/scheduled-messages": s.scheduleMessage,
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	call := func(user int, method, path, body string, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		if status == 403 && (strings.Contains(w.Body.String(), "friends") || strings.Contains(w.Body.String(), "whoCanMessage")) {
			t.Fatal("privacy choice disclosed")
		}
		return w.Body.Bytes()
	}
	privacy := "/api/privacy"
	old := `{"searchableByUsername":true,"searchableByName":true,"searchableByEmail":false,"allowFriendRequests":true,"showOnlineStatus":true}`
	settings := func(choice string) string {
		return strings.TrimSuffix(old, "}") + fmt.Sprintf(`,"whoCanMessage":%q}`, choice)
	}
	check := func(want string) {
		t.Helper()
		var p userPrivacy
		if err := json.Unmarshal(call(1, "GET", privacy, "", 200), &p); err != nil || p.WhoCanMessage != want {
			t.Fatalf("privacy %+v want %s: %v", p, want, err)
		}
	}
	check("everyone")
	direct := func(user, other, status int) int64 {
		t.Helper()
		data := call(user, "POST", "/api/conversations/direct", fmt.Sprintf(`{"username":%q}`, names[other]), status)
		if status != 201 {
			return 0
		}
		var room conversation
		if err := json.Unmarshal(data, &room); err != nil || room.ID == 0 {
			t.Fatalf("room %+v %v", room, err)
		}
		return room.ID
	}
	room := direct(0, 1, 201)
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	messages := fmt.Sprintf("/api/conversations/%d/messages", room)
	schedPath := fmt.Sprintf("/api/conversations/%d/scheduled-messages", room)
	call(0, "POST", messages, `{"text":"unsolicited history"}`, 201)
	queued, err := s.createScheduledMessage(ctx, room, ids[0], scheduleMessageInput{Text: "queued", SendAt: time.Now().Add(time.Minute), ClientID: "dm-policy-queued"})
	if err != nil {
		t.Fatal(err)
	}
	var story int64
	if err = db.QueryRow(ctx, `INSERT INTO stories(user_id,kind,text_content,text_background) VALUES($1,'text','fixture story','berry') RETURNING id`, ids[1]).Scan(&story); err != nil {
		t.Fatal(err)
	}
	call(1, "PUT", privacy, settings("friends"), 200)
	check("friends")
	call(1, "PUT", privacy, old, 200)
	check("friends")
	call(1, "PUT", privacy, settings("unknown"), 400)
	check("friends")
	direct(2, 1, 403)
	var n int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM conversations WHERE direct_key=$1", directKey(ids[2], ids[1])).Scan(&n); err != nil || n != 0 {
		t.Fatalf("denial created room %d %v", n, err)
	}
	direct(0, 1, 403)
	call(0, "POST", messages, `{"text":"denied text"}`, 403)
	// The forward is valid in its source room; destination privacy must still deny it.
	var sourceRoom, sourceMessage int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','forward fixture',$1) RETURNING id", ids[0]).Scan(&sourceRoom); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", sourceRoom)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", sourceRoom, ids[0])
	if err = db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'denied forward') RETURNING id", sourceRoom, ids[0]).Scan(&sourceMessage); err != nil {
		t.Fatal(err)
	}
	call(0, "POST", messages, fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, sourceMessage), 403)
	call(0, "POST", messages, fmt.Sprintf(`{"text":"denied reply","clientId":"dm-policy-story-denied","replyToStoryId":%d}`, story), 403)
	when := time.Now().Add(time.Minute).Format(time.RFC3339Nano)
	call(0, "POST", schedPath, fmt.Sprintf(`{"text":"denied schedule","clientId":"dm-policy-schedule-denied","sendAt":%q}`, when), 403)
	exec("UPDATE scheduled_messages SET send_at=NOW()-interval '1 second' WHERE id=$1", queued.ID)
	if message, _, processed, err := s.dispatchScheduledMessage(ctx); err != nil || !processed || message != 0 {
		t.Fatalf("denied scheduled message %d %v %v", message, processed, err)
	}
	var state string
	if err = db.QueryRow(ctx, "SELECT state FROM scheduled_messages WHERE id=$1", queued.ID).Scan(&state); err != nil || state != "failed" {
		t.Fatalf("queue state %s %v", state, err)
	}
	// Friends can initiate. Unfriending does not give the former friend
	// continued access unless the restricted recipient has previously sent.
	exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status)
 VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')`, ids[0], ids[1])
	if direct(0, 1, 201) != room {
		t.Fatal("duplicate room")
	}
	call(0, "POST", messages, `{"text":"friend message"}`, 201)
	exec("DELETE FROM friend_connections WHERE user_low=LEAST($1::bigint,$2::bigint) AND user_high=GREATEST($1::bigint,$2::bigint)", ids[0], ids[1])
	call(0, "POST", messages, `{"text":"former friend denied"}`, 403)
	call(1, "POST", messages, `{"text":"recipient initiated"}`, 201)
	var established message
	if err = json.Unmarshal(call(0, "POST", messages, `{"text":"established message"}`, 201), &established); err != nil {
		t.Fatal(err)
	}
	call(0, "POST", messages, fmt.Sprintf(`{"forwarded":true,"forwardSourceMessageId":%d}`, established.ID), 201)
	call(0, "POST", messages, fmt.Sprintf(`{"text":"established story reply","clientId":"dm-policy-story-allowed","replyToStoryId":%d}`, story), 201)
	call(0, "POST", schedPath, fmt.Sprintf(`{"text":"established schedule","clientId":"dm-policy-schedule-allowed","sendAt":%q}`, time.Now().Add(time.Minute).Format(time.RFC3339Nano)), 201)
	if direct(0, 1, 201) != room {
		t.Fatal("established room unavailable")
	}
	// Restriction is not an additional group permission.
	var group int64
	if err = db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','privacy group',$1) RETURNING id`, ids[1]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", group, ids[1], ids[2])
	call(2, "POST", fmt.Sprintf("/api/conversations/%d/messages", group), `{"text":"group unaffected"}`, 201)
	call(1, "PUT", privacy, settings("everyone"), 200)
	check("everyone")
	newRoom := direct(2, 1, 201)
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", newRoom)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	check("everyone")
}
