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
)

func TestNormalizeAppLocale(t *testing.T) {
	for input, expected := range map[string]string{"": "auto", " auto ": "auto", "VI": "vi", "en": "en", "zh": "zh", "ja": "ja", "ko": "ko"} {
		got, ok := normalizeAppLocale(input)
		if !ok || got != expected {
			t.Fatalf("normalizeAppLocale(%q)=(%q,%v), want (%q,true)", input, got, ok, expected)
		}
	}
	for _, input := range []string{"xx", "eng", "vi-VN", "123", "ar", "fr"} {
		if got, ok := normalizeAppLocale(input); ok {
			t.Fatalf("normalizeAppLocale(%q)=(%q,true), want invalid", input, got)
		}
	}
}

func TestUserPreferencesCommitRecoveryIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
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
	const secret = "user-preferences-recovery-fixture"
	var users [2]int64
	var tokens [3]string
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, sql, args...); e != nil {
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
	for i := range users {
		name := fmt.Sprintf("userpref_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		tokens[i] = session(users[i], name)
		if i == 0 {
			tokens[2] = session(users[i], name)
		}
	}
	s := &server{db: db, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{
		"GET /api/preferences": s.getPreferences, "PUT /api/preferences": s.updatePreferences,
		"GET /api/preferences/translation": s.getTranslationPreferences, "PUT /api/preferences/translation": s.updateTranslationPreferences,
	} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, h))
	}
	call := func(actor int, method, path, body string, want int) userPreferences {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s actor %d: %d want %d: %s", method, path, actor, w.Code, want, w.Body.String())
		}
		var p userPreferences
		if want == 200 {
			if e := json.Unmarshal(w.Body.Bytes(), &p); e != nil {
				t.Fatal(e)
			}
		}
		if path == "/api/preferences" && actor >= 0 && want != 401 && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("missing no-store")
		}
		return p
	}
	const base = "/api/preferences"
	const legacy = base + "/translation"
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, "SELECT COALESCE(jsonb_agg(to_jsonb(p) ORDER BY user_id),'[]')::text FROM user_preferences p WHERE user_id=ANY($1)", users[:]).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	views := func() [6]userPreferences {
		t.Helper()
		var v [6]userPreferences
		for i := 0; i < 3; i++ {
			v[2*i] = call(i, "GET", base, "", 200)
			v[2*i+1] = call(i, "GET", legacy, "", 200)
		}
		return v
	}
	fault := func(change string, actor int, path, body string) {
		t.Helper()
		before := snapshot()
		name := fmt.Sprintf("user_pref_commit_%d", users[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture preferences commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON user_preferences DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d) EXECUTE FUNCTION %s()", name, change, users[0], name))
		defer exec("DROP TRIGGER " + name + " ON user_preferences")
		call(actor, "PUT", path, body, 500)
		if snapshot() != before {
			t.Fatal("failed write changed durable preferences")
		}
	}
	call(-1, "GET", base, "", 401)
	call(-1, "PUT", legacy, `{"targetLanguage":"ja","autoTranslate":false}`, 401)
	initial := `{"targetLanguage":" JA ","autoTranslate":false,"appLocale":"KO"}`
	fault("INSERT", 0, base, initial)
	if snapshot() != "[]" {
		t.Fatal("failed initialization left a row")
	}
	first := userPreferences{TargetLanguage: "ja", AutoTranslate: false, AppLocale: "ko"}
	if got := call(2, "PUT", base, initial, 200); got != first {
		t.Fatal("initial retry", got)
	}
	other := userPreferences{TargetLanguage: "en", AutoTranslate: true, AppLocale: "auto"}
	if got := call(1, "GET", base, "", 200); got != other {
		t.Fatal("peer default", got)
	}
	prior := views()
	next := `{"targetLanguage":" zh ","autoTranslate":true}`
	fault("UPDATE", 2, legacy, next)
	if views() != prior {
		t.Fatal("failed legacy write changed device views")
	}
	call(0, "PUT", legacy, next, 200)
	expected := userPreferences{TargetLanguage: "zh", AutoTranslate: true, AppLocale: "ko"}
	v := views()
	if v[0] != expected || v[4] != expected || v[2] != other || v[1] != (userPreferences{TargetLanguage: "zh", AutoTranslate: true}) || v[5] != v[1] || v[3] != (userPreferences{TargetLanguage: "en", AutoTranslate: true}) {
		t.Fatalf("legacy synchronization or locale preservation failed: %+v", v)
	}
	next = `{"targetLanguage":"vi","autoTranslate":false,"appLocale":"ja"}`
	fault("UPDATE", 0, base, next)
	if views() != v {
		t.Fatal("failed modern write changed device views")
	}
	call(2, "PUT", base, next, 200)
	expected = userPreferences{TargetLanguage: "vi", AutoTranslate: false, AppLocale: "ja"}
	final := views()
	if final[0] != expected || final[4] != expected || final[2] != other || final[1] != (userPreferences{TargetLanguage: "vi"}) || final[5] != final[1] || final[3] != v[3] {
		t.Fatalf("modern synchronization failed: %+v", final)
	}
	before := snapshot()
	call(0, "PUT", base, `{"targetLanguage":"vi","autoTranslate":true,"appLocale":"unsupported"}`, 400)
	call(2, "PUT", legacy, `{"targetLanguage":"unsupported","autoTranslate":true}`, 400)
	if snapshot() != before || views() != final {
		t.Fatal("invalid request changed preferences")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before || views() != final {
		t.Fatal("migration replay changed preferences")
	}
}
