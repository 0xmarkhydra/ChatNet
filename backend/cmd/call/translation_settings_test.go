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

func TestCallTranslationSettingsIntegration(t *testing.T) {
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
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal("repeat migration", err)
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
	var ids [2]int64
	var tokens [2]string
	for i := range ids {
		name := fmt.Sprintf("translation_settings_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("settings-fixture", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}}
	mux := http.NewServeMux()
	path := "/api/calls/translation/settings"
	for route, h := range map[string]http.HandlerFunc{"GET " + path: s.getCallTranslationSettings, "PUT " + path: s.putCallTranslationSettings, "POST /api/calls/{id}/translation-session": s.createCallTranslationSession} {
		mux.Handle(route, authx.Middleware("settings-fixture", h))
	}
	call := func(actor int, method, path, body string, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	settings := func(actor int, method, body string) callTranslationSettings {
		t.Helper()
		var v callTranslationSettings
		if e := json.Unmarshal(call(actor, method, path, body, 200), &v); e != nil {
			t.Fatal(e)
		}
		return v
	}
	if v := settings(0, "GET", ""); v != defaultCallTranslationSettings() {
		t.Fatalf("default %+v", v)
	}
	want := callTranslationSettings{true, "en", "zh-Hans", 23, false, false, "speaker"}
	if v := settings(0, "PUT", `{"autoStart":true,"spokenLanguage":"en","targetLanguage":"zh-Hans","duckingDb":23,"bilingualSubtitles":false,"noiseCancellation":false,"audioOutput":"speaker"}`); v != want {
		t.Fatalf("saved %+v", v)
	}
	if v := settings(0, "GET", ""); v != want {
		t.Fatal("not persisted")
	}
	for _, bad := range []string{`{"targetLanguage":"xx"}`, `{"spokenLanguage":"auto-invalid"}`, `{"duckingDb":31}`, `{"audioOutput":"AirPods Pro"}`, `{"consent":true}`} {
		call(0, "PUT", path, bad, 400)
	}
	if v := settings(0, "GET", ""); v != want {
		t.Fatal("invalid update changed settings")
	}
	want.TargetLanguage = "ko"
	if v := settings(0, "PUT", `{"targetLanguage":"ko"}`); v != want {
		t.Fatal("partial update lost other fields")
	}
	if v := settings(1, "GET", ""); v != defaultCallTranslationSettings() {
		t.Fatal("settings leaked across accounts")
	}
	if v := settings(1, "PUT", `{"autoStart":true}`); !v.AutoStart {
		t.Fatal("auto start failed")
	}
	var room int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','translation settings fixture',$1) RETURNING id", ids[0]).Scan(&room); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", room)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')", room, ids[0], ids[1])
	id, e := secureID("call_", 16)
	if e != nil {
		t.Fatal(e)
	}
	rn, e := secureID("cn_", 16)
	if e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room) VALUES($1,$2,$3,'audio','active',$4)", id, room, ids[0], rn)
	exec("INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW()),($1,$3,'participant',NOW())", id, ids[0], ids[1])
	// The endpoint checks provider configuration before consent. A synthetic key
	// reaches the consent check, without ever opening a provider connection.
	t.Setenv("GEMINI_API_KEY", "synthetic-test-only")
	session := "/api/calls/" + id + "/translation-session"
	for i := range ids {
		if n, e := rdb.Exists(ctx, translationConsentKey(id, ids[i])).Result(); e != nil || n != 0 {
			t.Fatal("preference created consent", e)
		}
		out := call(i, "POST", session, fmt.Sprintf(`{"targetLanguage":"vi","speakerId":%q}`, participantIdentity(ids[1-i])), 403)
		if !strings.Contains(string(out), "has not consented") {
			t.Fatal("consent check was bypassed")
		}
	}
}
