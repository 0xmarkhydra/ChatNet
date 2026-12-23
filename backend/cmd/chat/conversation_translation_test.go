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

func TestConversationTranslationSettingsIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if e = rdb.Ping(ctx).Err(); e != nil {
		t.Fatal(e)
	}
	const secret = "conversation-translation-fixture"
	var ids [3]int64
	var names, tokens [3]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	for i := range ids {
		names[i] = fmt.Sprintf("ct_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], e = authx.Sign(secret, ids[i], names[i], names[i])
		if e != nil {
			t.Fatal(e)
		}
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{"GET /api/conversations/{id}/translation-settings": s.conversationTranslationSettings, "PUT /api/conversations/{id}/translation-settings": s.conversationTranslationSettings, "GET /api/conversations/{id}/notification-settings": s.getGroupNotificationPreferences, "PUT /api/conversations/{id}/notification-settings": s.putGroupNotificationPreferences} {
		mux.Handle(pattern, authx.Middleware(secret, h))
	}
	req := func(actor int, method, path, body string, status int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%d %s %s got%d want%d: %s", actor, method, path, w.Code, status, w.Body.String())
		}
		return w.Body.String()
	}
	exec("INSERT INTO user_preferences(user_id,translation_target,auto_translate) VALUES($1,'vi',false)", ids[0])
	t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
	t.Setenv("CHATNET_E2EE_AUTO_DEFAULT", "0")
	for _, kind := range []string{"direct", "group"} {
		var room int64
		if e = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES($1,'fixture',$2) RETURNING id", kind, ids[0]).Scan(&room); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, ids[0], ids[1])
		base := fmt.Sprintf("/api/conversations/%d", room)
		settings := base + "/translation-settings"
		notify := base + "/notification-settings"
		check := func(actor int, mode, target string, auto, encrypted bool) {
			t.Helper()
			var v conversationTranslation
			body := req(actor, "GET", settings, "", 200)
			if json.Unmarshal([]byte(body), &v) != nil || v.Mode != mode || v.EffectiveTargetLanguage != target || v.EffectiveAutoTranslate != auto || v.Encrypted != encrypted {
				t.Fatal(body)
			}
		}
		check(0, "account", "vi", false, false)
		check(1, "account", "en", true, false)
		req(2, "GET", settings, "", 403)
		req(2, "PUT", settings, `{"mode":"on"}`, 403)
		req(0, "PUT", settings, `{"mode":"on","targetLanguage":"Klingon"}`, 400)
		req(0, "PUT", settings, `{"mode":"on","targetLanguage":"JA"}`, 200)
		check(0, "on", "ja", true, false)
		check(1, "account", "en", true, false)
		req(0, "PUT", settings, `{"mode":"off"}`, 200)
		check(0, "off", "vi", false, false)
		req(0, "PUT", settings, `{"mode":"account"}`, 200)
		check(0, "account", "vi", false, false)
		req(0, "PUT", settings, `{"mode":"on","targetLanguage":"ko"}`, 200)
		if kind == "direct" {
			t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "1")
			t.Setenv("CHATNET_E2EE_AUTO_DEFAULT", "1")
			check(0, "on", "ko", false, false)
			t.Setenv("CHATNET_E2EE_EXPERIMENTAL", "0")
			t.Setenv("CHATNET_E2EE_AUTO_DEFAULT", "0")
		}
		exec("INSERT INTO e2ee_mls_groups(conversation_id,epoch) VALUES($1,1)", room)
		check(0, "on", "ko", false, true)
		check(1, "account", "en", false, true)
		req(2, "GET", notify, "", 403)
		var n groupNotificationPreferences
		body := req(1, "GET", notify, "", 200)
		if json.Unmarshal([]byte(body), &n) != nil || !n.MessageNotifications || n.MutedUntil != nil {
			t.Fatal(body)
		}
		body = req(1, "PUT", notify, `{"messageNotifications":true,"mentionNotifications":true,"muteMinutes":60}`, 200)
		if json.Unmarshal([]byte(body), &n) != nil || n.MutedUntil == nil || n.MessageNotifications || n.MuteMinutes != 60 || time.Until(*n.MutedUntil) < 59*time.Minute {
			t.Fatal(body)
		}
		until := *n.MutedUntil
		body = req(1, "GET", notify, "", 200)
		if json.Unmarshal([]byte(body), &n) != nil || n.MutedUntil == nil || !n.MutedUntil.Equal(until) || n.MessageNotifications {
			t.Fatal(body)
		}
		exec("UPDATE group_notification_preferences SET muted_until=NOW()-INTERVAL '1 second' WHERE conversation_id=$1 AND user_id=$2", room, ids[1])
		body = req(1, "GET", notify, "", 200)
		if strings.Contains(body, "mutedUntil") || !strings.Contains(body, `"messageNotifications":true`) {
			t.Fatal(body)
		}
		body = req(1, "PUT", notify, `{"messageNotifications":false,"mentionNotifications":true}`, 200)
		if strings.Contains(body, "mutedUntil") || !strings.Contains(body, `"messageNotifications":false`) {
			t.Fatal(body)
		}
		exec("DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", room, ids[0])
		req(0, "GET", settings, "", 403)
		exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", room, ids[0])
		check(0, "account", "vi", false, true)
	}
}
