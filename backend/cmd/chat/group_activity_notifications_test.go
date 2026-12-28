package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestGroupActivityNotificationsIntegration(t *testing.T) {
	dsn, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || redisAddr == "" {
		t.Skip("disposable PostgreSQL and local Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	// Owner, eligible member, blocked member, outsider, muted member,
	// group-disabled member, account-disabled member.
	ids := make([]int64, 7)
	tokens := make([]string, len(ids))
	for i := range ids {
		name := fmt.Sprintf("group_notice_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.com", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), `DELETE FROM users WHERE id=$1`, ids[i])
		tokens[i], err = authx.Sign("test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var groupID int64
	if err = db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','Notification test',$1) RETURNING id`, ids[0]).Scan(&groupID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), `DELETE FROM conversations WHERE id=$1`, groupID)
	for _, i := range []int{0, 1, 2, 4, 5, 6} {
		role := "member"
		if i == 0 {
			role = "owner"
		}
		if _, err = db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)`, groupID, ids[i], role); err != nil {
			t.Fatal(err)
		}
	}
	if _, err = db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[2], ids[0]); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec(`INSERT INTO group_notification_preferences(conversation_id,user_id,muted_until) VALUES($1,$2,NOW()+INTERVAL '1 hour')`, groupID, ids[4])
	exec(`INSERT INTO group_notification_preferences(conversation_id,user_id,message_notifications) VALUES($1,$2,FALSE)`, groupID, ids[5])
	exec(`INSERT INTO notification_preferences(user_id,group_messages) VALUES($1,FALSE)`, ids[6])
	subscriptions := make([]string, len(ids))
	for i, id := range ids {
		subscriptions[i] = fmt.Sprintf("00000000-0000-4000-8000-%012d", id)
		exec(`INSERT INTO push_subscriptions(subscription_id,user_id) VALUES($1,$2)`, subscriptions[i], id)
	}
	type pushPayload struct {
		IDs  []string `json:"include_subscription_ids"`
		Data struct {
			Type           string `json:"type"`
			ConversationID int64  `json:"conversationId"`
			ActivityID     int64  `json:"activityId"`
		} `json:"data"`
	}
	payloads := make(chan pushPayload, len(ids)*2)
	oldTransport := http.DefaultTransport
	http.DefaultTransport = safetyMockTransport(func(r *http.Request) (*http.Response, error) {
		if r.Method != "POST" || r.URL.Host != "api.onesignal.com" || r.URL.Path != "/notifications" {
			return nil, fmt.Errorf("unexpected mock request")
		}
		var p pushPayload
		if err := json.NewDecoder(r.Body).Decode(&p); err != nil {
			return nil, err
		}
		payloads <- p
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"id":"fixture"}`)), Header: make(http.Header)}, nil
	})
	defer func() { http.DefaultTransport = oldTransport }()
	s := &server{db: db, redis: rdb, push: onesignalx.New("fixture-app", "fixture-key")}
	mux := http.NewServeMux()
	mux.Handle("POST /api/conversations/{id}/activities", authx.Middleware("test", http.HandlerFunc(s.createGroupActivity)))
	mux.Handle("PUT /api/conversations/{id}/activities/{activityId}/vote", authx.Middleware("test", http.HandlerFunc(s.voteGroupActivity)))
	call := func(user int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	sub := rdb.Subscribe(ctx, userChannel(ids[1]))
	defer sub.Close()
	if _, err = sub.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	base := fmt.Sprintf("/api/conversations/%d/activities", groupID)
	var result struct {
		ActivityID int64 `json:"activityId"`
	}
	if err = json.Unmarshal(call(0, "POST", base, `{"kind":"poll","title":"Vote","options":["A","B"]}`, 201), &result); err != nil {
		t.Fatal(err)
	}
	checkPush := func(user int) {
		t.Helper()
		select {
		case p := <-payloads:
			if !slices.Equal(p.IDs, []string{subscriptions[user]}) || p.Data.Type != "group.activity" || p.Data.ConversationID != groupID || p.Data.ActivityID != result.ActivityID {
				t.Fatalf("incorrect activity push recipient or routing: %+v", p)
			}
		case <-time.After(5 * time.Second):
			t.Fatal("missing activity push")
		}
	}
	checkPush(1)
	wait := time.After(3 * time.Second)
	received := false
	for !received {
		select {
		case msg := <-sub.Channel():
			if msg == nil {
				t.Fatal("subscription closed")
			}
			var event realtimeEvent
			if err = json.Unmarshal([]byte(msg.Payload), &event); err != nil {
				t.Fatal(err)
			}
			received = event.Type == "feed.notification.updated"
		case <-wait:
			t.Fatal("missing notification invalidation")
		}
	}
	count := func(user int, kind string) int {
		t.Helper()
		var n int
		if err = db.QueryRow(ctx, `SELECT count(*) FROM activity_notifications WHERE user_id=$1 AND activity_id=$2 AND kind=$3`, ids[user], result.ActivityID, kind).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	// Muting push must not delete or suppress in-app notification history.
	for i, want := range []int{0, 1, 0, 0, 1, 1, 1} {
		if got := count(i, "group_activity"); got != want {
			t.Fatalf("activity history user %d: got %d want %d", i, got, want)
		}
	}
	vote := fmt.Sprintf("%s/%d/vote", base, result.ActivityID)
	call(1, "PUT", vote, `{"optionIndex":0}`, 200)
	checkPush(0)
	call(1, "PUT", vote, `{"optionIndex":1}`, 200)
	if count(0, "group_vote") != 1 || count(1, "group_vote") != 0 {
		t.Fatal("vote must notify creator once")
	}
	call(3, "PUT", vote, `{"optionIndex":0}`, 403)
	select {
	case p := <-payloads:
		t.Fatalf("unexpected extra activity push: %+v", p)
	case <-time.After(200 * time.Millisecond):
	}
}
