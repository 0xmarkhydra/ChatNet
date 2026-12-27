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

func TestNormalizeProfileUsername(t *testing.T) {
	username, err := normalizeProfileUsername(" Mong.LV-36 ")
	if err != nil {
		t.Fatalf("valid username rejected: %v", err)
	}
	if username != "mong.lv-36" {
		t.Fatalf("unexpected normalized username: %q", username)
	}

	for _, value := range []string{"mo", "-mong", "mong_", "mông", "mong lv"} {
		if _, err := normalizeProfileUsername(value); err == nil {
			t.Fatalf("invalid username accepted: %q", value)
		}
	}
}

func TestNormalizeProfileDisplayName(t *testing.T) {
	displayName, err := normalizeProfileDisplayName("  Lê Văn Mong  ")
	if err != nil {
		t.Fatalf("valid display name rejected: %v", err)
	}
	if displayName != "Lê Văn Mong" {
		t.Fatalf("unexpected display name: %q", displayName)
	}

	for _, value := range []string{"", "   ", "Mong\nAdmin"} {
		if _, err := normalizeProfileDisplayName(value); err == nil {
			t.Fatalf("invalid display name accepted: %q", value)
		}
	}
}

func TestProfileUpdateCommitRecoveryIntegration(t *testing.T) {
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
	const secret = "profile-update-recovery-fixture"
	var ids [2]int64
	var names [2]string
	var tokens, sessions [3]string
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, sql, args...); e != nil {
			t.Fatal(e)
		}
	}
	session := func(actor int, id int64, name string) {
		t.Helper()
		sid := uuid.NewString()
		sessions[actor] = sid
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, e := authx.Sign(secret, id, name, "Profile Fixture", sid)
		if e != nil {
			t.Fatal(e)
		}
		tokens[actor] = token
	}
	for i := range ids {
		names[i] = fmt.Sprintf("profile_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name,bio,city,workplace,school) VALUES($1,$2,'!','Profile Fixture','old bio','old city','old work','old school') RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		session(i, ids[i], names[i])
		if i == 0 {
			session(2, ids[i], names[i])
		}
	}
	s := &server{db: db, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, h := range map[string]http.HandlerFunc{"GET /api/profile": s.getProfile, "PUT /api/profile": s.updateProfile, "GET /api/users/{username}/profile": s.getUserProfile} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, h))
	}
	req := func(actor int, method, path, body string, want int) string {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if actor >= 0 {
			r.Header.Set("Authorization", "Bearer "+tokens[actor])
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s actor %d: status %d want %d", method, path, actor, w.Code, want)
		}
		if actor >= 0 && w.Header().Get("Cache-Control") != "no-store" {
			t.Fatal("profile response cacheable")
		}
		return w.Body.String()
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if e := db.QueryRow(ctx, `SELECT jsonb_build_object(
  'users',(SELECT COALESCE(jsonb_agg(to_jsonb(u) ORDER BY id),'[]') FROM users u WHERE id=ANY($1)),
  'sessions',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY session_id),'[]') FROM auth_sessions s WHERE user_id=ANY($1)))::text`, ids[:]).Scan(&state); e != nil {
			t.Fatal(e)
		}
		return state
	}
	path := func(name string) string { return "/api/users/" + name + "/profile" }
	views := func(name string) [5]string {
		t.Helper()
		return [5]string{req(0, "GET", "/api/profile", "", 200), req(2, "GET", "/api/profile", "", 200), req(1, "GET", "/api/profile", "", 200), req(1, "GET", path(name), "", 200), req(0, "GET", path(names[1]), "", 200)}
	}
	update := func(actor int, body string) profileState {
		t.Helper()
		var result profileUpdateResponse
		if e := json.Unmarshal([]byte(req(actor, "PUT", "/api/profile", body, 200)), &result); e != nil {
			t.Fatal(e)
		}
		claims, e := authx.Parse(secret, result.Token)
		if e != nil || claims.UserID != ids[0] || claims.SessionID != sessions[actor] || claims.Username != result.Username || claims.DisplayName != result.DisplayName {
			t.Fatal("refreshed token identity/session mismatch", e)
		}
		tokens[actor] = result.Token
		return result.profileState
	}
	fault := func(actor int, body, name string) {
		t.Helper()
		before, prior := snapshot(), views(name)
		ident := fmt.Sprintf("profile_update_commit_%d", ids[0])
		exec("CREATE FUNCTION " + ident + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture profile commit failure'; END $$")
		defer exec("DROP FUNCTION " + ident + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER UPDATE ON users DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.id=%d) EXECUTE FUNCTION %s()", ident, ids[0], ident))
		defer exec("DROP TRIGGER " + ident + " ON users")
		response := req(actor, "PUT", "/api/profile", body, 500)
		if strings.Contains(response, `"token"`) || snapshot() != before || views(name) != prior {
			t.Fatal("failed profile write exposed token or changed durable state/device views")
		}
	}
	req(-1, "GET", "/api/profile", "", 401)
	renamed := fmt.Sprintf("updated_%d", ids[0])
	modern := fmt.Sprintf(`{"username":%q,"displayName":" Đà Nẵng 旅 ","bio":"Hành trình 🌏","city":"Huế","workplace":"Travel","school":"Trường"}`, strings.ToUpper(renamed))
	fault(0, modern, names[0])
	req(1, "GET", path(renamed), "", 404)
	first := update(2, modern)
	if first.Username != renamed || first.DisplayName != "Đà Nẵng 旅" || first.Bio != "Hành trình 🌏" || first.City != "Huế" || first.Workplace != "Travel" || first.School != "Trường" {
		t.Fatal("profile retry lost fields")
	}
	req(1, "GET", path(names[0]), "", 404)
	current := views(renamed)
	if current[0] != current[1] {
		t.Fatal("existing session did not see profile rename")
	}
	legacy := fmt.Sprintf(`{"username":%q,"displayName":"Legacy update","city":""}`, renamed)
	fault(2, legacy, renamed)
	second := update(0, legacy)
	if second.DisplayName != "Legacy update" || second.City != "" || second.Bio != first.Bio || second.Workplace != first.Workplace || second.School != first.School {
		t.Fatal("legacy update lost omitted fields")
	}
	final := views(renamed)
	if final[0] != final[1] || final[2] != current[2] || final[4] != current[4] {
		t.Fatal("cross-session or peer isolation failed")
	}
	before := snapshot()
	req(2, "PUT", "/api/profile", fmt.Sprintf(`{"username":%q,"displayName":"duplicate"}`, names[1]), 409)
	req(2, "PUT", "/api/profile", fmt.Sprintf(`{"username":%q,"displayName":"invalid","bio":%q}`, renamed, strings.Repeat("界", 161)), 400)
	if snapshot() != before || views(renamed) != final {
		t.Fatal("invalid or duplicate profile write mutated state")
	}
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if snapshot() != before || views(renamed) != final {
		t.Fatal("migration replay changed profile or session data")
	}
}
