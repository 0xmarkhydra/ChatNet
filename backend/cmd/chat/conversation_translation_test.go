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
	"github.com/google/uuid"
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
	var names [3]string
	var tokens [5]string
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(id int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, name, sid)
		if e != nil {
			t.Fatal(e)
		}
		return token
	}
	for i := range ids {
		names[i] = fmt.Sprintf("ct_%d_%d", time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); e != nil {
			t.Fatal(e)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i] = session(ids[i], names[i])
		if i < 2 {
			tokens[i+3] = session(ids[i], names[i])
		}
	}
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{"GET /api/conversations/{id}/translation-settings": s.conversationTranslationSettings, "PUT /api/conversations/{id}/translation-settings": s.conversationTranslationSettings, "GET /api/conversations/{id}/notification-settings": s.getGroupNotificationPreferences, "PUT /api/conversations/{id}/notification-settings": s.putGroupNotificationPreferences} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, h))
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
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
   'translation',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY conversation_id,user_id),'[]') FROM conversation_translation_preferences p WHERE user_id=ANY($1)),
   'notification',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY conversation_id,user_id),'[]') FROM group_notification_preferences p WHERE user_id=ANY($1)),
   'account',(SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY user_id),'[]') FROM user_preferences p WHERE user_id=ANY($1)))::text`, ids[:]).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	channels := []string{userChannel(ids[0]), userChannel(ids[1]), userChannel(ids[2])}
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
		views := func() [10]string {
			t.Helper()
			var v [10]string
			for actor := range tokens {
				status := 200
				if actor == 2 {
					status = 403
				}
				v[actor*2] = req(actor, "GET", settings, "", status)
				v[actor*2+1] = req(actor, "GET", notify, "", status)
			}
			return v
		}
		recoverWrite := func(table, operation string, actor int, path, body string, failure int) string {
			t.Helper()
			before, prior := snapshot(), views()
			sub := rdb.Subscribe(ctx, channels...)
			defer sub.Close()
			for range channels {
				if _, e := sub.Receive(ctx); e != nil {
					t.Fatal(e)
				}
			}
			events := func(want bool) {
				t.Helper()
				marker := "conversation-settings-fixture-" + uuid.NewString()
				wait, stop := context.WithTimeout(ctx, 3*time.Second)
				defer stop()
				if n, e := rdb.Publish(wait, channels[0], marker).Result(); e != nil || n != 1 {
					t.Fatal("fixture marker", n, e)
				}
				seen := 0
				for {
					m, e := sub.ReceiveMessage(wait)
					if e != nil {
						t.Fatal(e)
					}
					if m.Channel == channels[0] && m.Payload == marker {
						break
					}
					var event realtimeEvent
					if !want || m.Channel != channels[actor] || json.Unmarshal([]byte(m.Payload), &event) != nil || event != (realtimeEvent{Type: "conversation.updated", ConversationID: room}) {
						t.Fatal("unexpected settings event", m.Channel)
					}
					seen++
				}
				if want && seen != 1 {
					t.Fatal("expected one private settings invalidation", seen)
				}
			}
			func() {
				name := fmt.Sprintf("conversation_settings_commit_%d", room)
				exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture conversation settings commit failure'; END $$")
				defer exec("DROP FUNCTION " + name + "()")
				exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.conversation_id=%d AND NEW.user_id=%d) EXECUTE FUNCTION %s()", name, operation, table, room, ids[actor], name))
				defer exec("DROP TRIGGER " + name + " ON " + table)
				req(actor, "PUT", path, body, failure)
				events(false)
				if snapshot() != before || views() != prior {
					t.Fatal("failed conversation setting changed durable rows or device views")
				}
			}()
			result := req(actor+3, "PUT", path, body, 200)
			events(true)
			after := views()
			if after[actor*2] != after[(actor+3)*2] || after[actor*2+1] != after[(actor+3)*2+1] {
				t.Fatal("device setting views differ")
			}
			for i := range after {
				if i/2 != actor && i/2 != actor+3 && after[i] != prior[i] {
					t.Fatal("private preference changed another member's view", i)
				}
			}
			return result
		}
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
		recoverWrite("conversation_translation_preferences", "INSERT", 0, settings, `{"mode":"on","targetLanguage":"JA"}`, 503)
		check(0, "on", "ja", true, false)
		check(1, "account", "en", true, false)
		recoverWrite("conversation_translation_preferences", "UPDATE", 0, settings, `{"mode":"off"}`, 503)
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
		body = recoverWrite("group_notification_preferences", "INSERT", 1, notify, `{"messageNotifications":true,"mentionNotifications":true,"muteMinutes":60}`, 500)
		if json.Unmarshal([]byte(body), &n) != nil || n.MutedUntil == nil || n.MessageNotifications || n.MuteMinutes != 60 || time.Until(*n.MutedUntil) < 59*time.Minute {
			t.Fatal(body)
		}
		until := *n.MutedUntil
		body = req(1, "GET", notify, "", 200)
		if json.Unmarshal([]byte(body), &n) != nil || n.MutedUntil == nil || !n.MutedUntil.Equal(until) || n.MessageNotifications {
			t.Fatal(body)
		}
		body = recoverWrite("group_notification_preferences", "UPDATE", 1, notify, `{"messageNotifications":true,"mentionNotifications":false,"muteMinutes":240}`, 500)
		if json.Unmarshal([]byte(body), &n) != nil || n.MutedUntil == nil || n.MessageNotifications || n.MentionNotifications || n.MuteMinutes != 240 || time.Until(*n.MutedUntil) < 239*time.Minute {
			t.Fatal(body)
		}
		// Re-establish the original 60-minute setting before the expiry check.
		req(1, "PUT", notify, `{"messageNotifications":true,"mentionNotifications":true,"muteMinutes":60}`, 200)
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
		before, prior := snapshot(), views()
		if e = database.Migrate(ctx, db); e != nil {
			t.Fatal(e)
		}
		if snapshot() != before || views() != prior {
			t.Fatal("migration replay changed room preferences")
		}
	}
}
