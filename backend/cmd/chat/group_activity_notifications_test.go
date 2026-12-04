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
	ids := make([]int64, 4)
	tokens := make([]string, 4)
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
	for i, role := range []string{"owner", "member", "member"} {
		if _, err = db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)`, groupID, ids[i], role); err != nil {
			t.Fatal(err)
		}
	}
	if _, err = db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[2], ids[0]); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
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
	if count(1, "group_activity") != 1 || count(0, "group_activity") != 0 || count(2, "group_activity") != 0 || count(3, "group_activity") != 0 {
		t.Fatal("incorrect activity recipients")
	}
	vote := fmt.Sprintf("%s/%d/vote", base, result.ActivityID)
	call(1, "PUT", vote, `{"optionIndex":0}`, 200)
	call(1, "PUT", vote, `{"optionIndex":1}`, 200)
	if count(0, "group_vote") != 1 || count(1, "group_vote") != 0 {
		t.Fatal("vote must notify creator once")
	}
	call(3, "PUT", vote, `{"optionIndex":0}`, 403)
}
