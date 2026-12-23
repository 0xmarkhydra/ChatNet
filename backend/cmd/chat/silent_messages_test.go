package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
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

func TestSilentMessagesIntegration(t *testing.T) {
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
	for range 2 {
		if err = database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	for range 2 {
		if err = database.MigrateScheduledMessages(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	const categoryID = "00000000-0000-4000-8000-000000000092"
	t.Setenv("ONESIGNAL_SILENT_ANDROID_CHANNEL_ID", categoryID)
	var ids [2]int64
	var tokens [2]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		name := fmt.Sprintf("silent_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("silent-test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, ids[0], ids[1])
	exec("INSERT INTO push_subscriptions(subscription_id,user_id) VALUES('00000000-0000-4000-8000-000000000093',$1)", ids[1])
	payloads := make(chan map[string]any, 12)
	old := http.DefaultTransport
	http.DefaultTransport = safetyMockTransport(func(r *http.Request) (*http.Response, error) {
		if r.URL.Host != "api.onesignal.com" {
			return nil, fmt.Errorf("unexpected mock host")
		}
		var p map[string]any
		if err := json.NewDecoder(r.Body).Decode(&p); err != nil {
			return nil, err
		}
		payloads <- p
		return &http.Response{StatusCode: 200, Body: io.NopCloser(strings.NewReader(`{"id":"fixture"}`)), Header: make(http.Header)}, nil
	})
	defer func() { http.DefaultTransport = old }()
	s := &server{db: db, redis: rdb, push: onesignalx.New("fixture-app", "fixture-key")}
	m := http.NewServeMux()
	m.Handle("POST /api/conversations/{id}/messages", authx.Middleware("silent-test", http.HandlerFunc(s.createMessage)))
	m.Handle("POST /api/conversations/{id}/scheduled-messages", authx.Middleware("silent-test", http.HandlerFunc(s.scheduleMessage)))
	call := func(path, body string, code int) []byte {
		t.Helper()
		r := httptest.NewRequest("POST", path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[0])
		w := httptest.NewRecorder()
		m.ServeHTTP(w, r)
		if w.Code != code {
			t.Fatalf("%s: %d want %d %s", path, w.Code, code, w.Body.String())
		}
		return w.Body.Bytes()
	}
	checkPush := func(silent bool) {
		t.Helper()
		select {
		case p := <-payloads:
			if silent {
				if p["ios_sound"] != "nil" || p["android_sound"] != "nil" || p["android_channel_id"] != categoryID {
					t.Fatal("silent push missing quiet settings", p)
				}
			} else if p["ios_sound"] != nil || p["android_channel_id"] != nil {
				t.Fatal("normal push changed", p)
			}
		case <-time.After(5 * time.Second):
			t.Fatal("no mock push")
		}
	}
	path := fmt.Sprintf("/api/conversations/%d/messages", room)
	var normal, silent message
	if err = json.Unmarshal(call(path, `{"text":"ordinary","clientId":"normal"}`, 201), &normal); err != nil || normal.Silent {
		t.Fatal(normal, err)
	}
	checkPush(false)
	// Private previews and locked notifications must keep silent too.
	exec("INSERT INTO notification_preferences(user_id,show_preview) VALUES($1,FALSE)", ids[1])
	body := `{"text":"quiet","clientId":"quiet","silent":true}`
	if err = json.Unmarshal(call(path, body, 201), &silent); err != nil || !silent.Silent {
		t.Fatal(silent, err)
	}
	checkPush(true)
	var retry message
	if err = json.Unmarshal(call(path, body, 200), &retry); err != nil || retry.ID != silent.ID || !retry.Silent {
		t.Fatal(retry, err)
	}
	call(path, `{"text":"quiet","clientId":"quiet","silent":false}`, 409)
	loaded, err := s.loadMessage(ctx, silent.ID, ids[1])
	if err != nil || !loaded.Silent {
		t.Fatal(loaded, err)
	}
	var total int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM messages WHERE conversation_id=$1", room).Scan(&total); err != nil || total != 2 {
		t.Fatal(total, err)
	}
	listReq := httptest.NewRequest("GET", fmt.Sprintf("/api/conversations?id=%d", room), nil).WithContext(ctx)
	listReq.Header.Set("Authorization", "Bearer "+tokens[1])
	listResp := httptest.NewRecorder()
	authx.Middleware("silent-test", http.HandlerFunc(s.listConversations)).ServeHTTP(listResp, listReq)
	var conversations []conversation
	if listResp.Code != 200 || json.Unmarshal(listResp.Body.Bytes(), &conversations) != nil || len(conversations) != 1 || conversations[0].UnreadCount != 2 {
		t.Fatalf("normal and silent messages not counted: %d %s", listResp.Code, listResp.Body.String())
	}
	exec("UPDATE conversation_members SET locked_at=NOW() WHERE conversation_id=$1 AND user_id=$2", room, ids[1])
	queue := fmt.Sprintf("/api/conversations/%d/scheduled-messages", room)
	at := time.Now().Add(time.Hour).UTC().Format(time.RFC3339Nano)
	scheduledBody := fmt.Sprintf(`{"text":"later quiet","clientId":"schedule-quiet","sendAt":%q,"silent":true}`, at)
	var job scheduledMessage
	if err = json.Unmarshal(call(queue, scheduledBody, 201), &job); err != nil || !job.Silent {
		t.Fatal(job, err)
	}
	call(queue, strings.Replace(scheduledBody, "true", "false", 1), 409)
	exec("UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1", job.ID)
	messageID, sender, processed, err := s.dispatchScheduledMessage(ctx)
	if err != nil || !processed || messageID == 0 || sender != ids[0] {
		t.Fatal(messageID, sender, processed, err)
	}
	loaded, err = s.loadMessage(ctx, messageID, ids[0])
	if err != nil || !loaded.Silent {
		t.Fatal("scheduled silent lost", loaded, err)
	}
	s.notifyScheduledMessage(ctx, messageID, sender)
	checkPush(true)
	// Ordinary scheduled message stays unchanged as well.
	normalBody := fmt.Sprintf(`{"text":"later normal","clientId":"schedule-normal","sendAt":%q}`, at)
	if err = json.Unmarshal(call(queue, normalBody, 201), &job); err != nil || job.Silent {
		t.Fatal(job, err)
	}
	exec("UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1", job.ID)
	messageID, sender, processed, err = s.dispatchScheduledMessage(ctx)
	if err != nil || !processed || messageID == 0 {
		t.Fatal(messageID, processed, err)
	}
	s.notifyScheduledMessage(ctx, messageID, sender)
	checkPush(false)
	// Direct invocation is synchronous; no transport can be emitted by disabled or quiet preferences.
	n := onesignalx.Notification{Title: "fixture", Body: "quiet", Silent: true, Data: map[string]any{"type": "message", "conversationId": room}}
	exec("UPDATE notification_preferences SET group_messages=FALSE WHERE user_id=$1", ids[1])
	if err = s.push.SendForUsers(ctx, db, []int64{ids[1]}, onesignalx.GroupMessages, n); err != nil {
		t.Fatal(err)
	}
	select {
	case p := <-payloads:
		t.Fatal("mute bypassed", p)
	default:
	}
	start := time.Now().UTC().Add(-time.Hour).Format("15:04")
	end := time.Now().UTC().Add(time.Hour).Format("15:04")
	exec("UPDATE notification_preferences SET group_messages=TRUE,quiet_enabled=TRUE,quiet_start=$2,quiet_end=$3,time_zone='UTC' WHERE user_id=$1", ids[1], start, end)
	if err = s.push.SendForUsers(ctx, db, []int64{ids[1]}, onesignalx.GroupMessages, n); err != nil {
		t.Fatal(err)
	}
	select {
	case p := <-payloads:
		t.Fatal("quiet hours bypassed", p)
	default:
	}
}
