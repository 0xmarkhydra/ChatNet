package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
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

func TestDetailedGroupPermissionsIntegration(t *testing.T) {
	url, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if url == "" || redisAddr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	if err := database.MigrateScheduledMessages(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
	secret := "synthetic-test-only"
	stamp := time.Now().UnixNano()
	var users [4]int64
	var tokens [4]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	for i := range users {
		n := fmt.Sprintf("gpolicy_%d_%d", stamp, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, n+"@example.invalid", n).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		tokens[i], err = authx.Sign(secret, users[i], n, n)
		if err != nil {
			t.Fatal(err)
		}
	}
	var room, direct, msg int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','test',$1) RETURNING id`, users[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id`, directKey(users[0], users[2]), users[0]).Scan(&direct); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", direct)
	for i, role := range []string{"owner", "admin", "member"} {
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,$3)", room, users[i], role)
	}
	for _, id := range []int64{users[0], users[2]} {
		exec("INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2)", direct, id)
	}
	if err := db.QueryRow(ctx, "INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'pin me') RETURNING id", room, users[0]).Scan(&msg); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/conversations/{id}/group-settings":      s.getGroupSettings,
		"PATCH /api/conversations/{id}/group-settings":    s.patchGroupSettings,
		"PATCH /api/conversations/{id}":                   s.updateGroup,
		"PUT /api/conversations/{id}/avatar":              s.updateGroupAvatar,
		"POST /api/conversations/{id}/invites":            s.createGroupInvite,
		"POST /api/conversations/{id}/channels":           s.createGroupChannel,
		"POST /api/conversations/{id}/messages":           s.createMessage,
		"PUT /api/messages/{id}/pin":                      s.setMessagePin,
		"DELETE /api/messages/{id}/pin":                   s.setMessagePin,
		"POST /api/conversations/{id}/scheduled-messages": s.scheduleMessage,
	} {
		mux.Handle(path, authx.Middleware(secret, h))
	}
	base := fmt.Sprintf("/api/conversations/%d", room)
	settings := base + "/group-settings"
	req := func(actor int, method, path, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, r)
		if rec.Code != want {
			t.Fatalf("%d %s %s: %d want %d: %s", actor, method, path, rec.Code, want, rec.Body.String())
		}
		return rec
	}
	var initial groupGovernanceSettings
	if err := json.Unmarshal(req(2, "GET", settings, "", 200).Body.Bytes(), &initial); err != nil {
		t.Fatal(err)
	}
	if initial.WhoCanSend != "everyone" || initial.WhoCanPin != "everyone" || initial.WhoCanInvite != "admins" || initial.WhoCanEditInfo != "admins" || initial.WhoCanCreateChannel != "owner" {
		t.Fatalf("defaults %+v", initial)
	}
	req(1, "PATCH", settings, `{"whoCanSend":"owner"}`, 403)
	req(2, "PATCH", settings, `{"whoCanSend":"owner"}`, 403)
	req(3, "GET", settings, "", 403)
	req(0, "PATCH", settings, `{"whoCanSend":"invalid"}`, 400)
	req(0, "PATCH", settings, `{"whoCanSend":"everyone","whoCanEditInfo":"everyone","whoCanInvite":"everyone","whoCanPin":"everyone","whoCanCreateChannel":"everyone"}`, 200)
	req(0, "PATCH", settings, `{"adminCanInvite":true,"adminCanEditInfo":true,"adminCanApprove":true,"requireApproval":false}`, 200)
	var after groupGovernanceSettings
	if err := json.Unmarshal(req(0, "GET", settings, "", 200).Body.Bytes(), &after); err != nil || after.WhoCanInvite != "everyone" || after.WhoCanEditInfo != "everyone" || after.WhoCanCreateChannel != "everyone" {
		t.Fatalf("legacy patch lost setting: %+v %v", after, err)
	}
	pending, err := s.createScheduledMessage(ctx, room, users[2], scheduleMessageInput{Text: "later", ClientID: fmt.Sprintf("pending-%d", stamp), SendAt: time.Now().Add(time.Hour)})
	if err != nil {
		t.Fatal(err)
	}
	for _, policy := range []string{"owner", "admins", "everyone"} {
		payload := fmt.Sprintf(`{"whoCanSend":%q,"whoCanEditInfo":%q,"whoCanInvite":%q,"whoCanPin":%q,"whoCanCreateChannel":%q}`, policy, policy, policy, policy, policy)
		req(0, "PATCH", settings, payload, 200)
		for actor := range users {
			allowed := actor == 0 || (actor == 1 && policy != "owner") || (actor == 2 && policy == "everyone")
			status := func(ok int) int {
				if allowed {
					return ok
				}
				return 403
			}
			req(actor, "PATCH", base, `{"name":"renamed"}`, status(200))
			req(actor, "PUT", base+"/avatar", `{"attachment":null}`, status(200))
			req(actor, "POST", base+"/invites", `{"expiresInHours":1}`, status(201))
			req(actor, "POST", base+"/channels", fmt.Sprintf(`{"name":"%s-%d"}`, policy, actor), status(201))
			req(actor, "POST", base+"/messages", `{"text":"message","forwarded":true}`, status(201))
			pin := fmt.Sprintf("/api/messages/%d/pin", msg)
			req(actor, "PUT", pin, "", status(200))
			req(actor, "DELETE", pin, "", status(200))
			req(actor, "POST", base+"/scheduled-messages", fmt.Sprintf(`{"text":"later","clientId":"%s-%d-%d","sendAt":%q}`, policy, actor, stamp, time.Now().Add(time.Hour).UTC().Format(time.RFC3339Nano)), status(201))
		}
	}
	req(0, "PATCH", settings, `{"whoCanSend":"owner"}`, 200)
	exec("UPDATE scheduled_messages SET send_at=NOW()-INTERVAL '1 second' WHERE id=$1", pending.ID)
	id, _, processed, err := s.dispatchScheduledMessage(ctx)
	if err != nil || !processed || id != 0 {
		t.Fatalf("revoked scheduled message: %d %v %v", id, processed, err)
	}
	var state string
	if err := db.QueryRow(ctx, "SELECT state FROM scheduled_messages WHERE id=$1", pending.ID).Scan(&state); err != nil || state != "failed" {
		t.Fatalf("state %q %v", state, err)
	}
	req(2, "POST", fmt.Sprintf("/api/conversations/%d/messages", direct), `{"text":"direct unaffected"}`, 201)
}
