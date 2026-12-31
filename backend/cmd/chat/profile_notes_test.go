package main

import (
	profiledomain "chatnet/cmd/chat/internal/profile"
	"chatnet/internal/authx"
	"chatnet/internal/database"
	"context"
	"encoding/json"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"
)

func TestProfileNoteValidation(t *testing.T) {
	if !profiledomain.ValidNote(strings.Repeat("😀", 60), "friends") {
		t.Fatal("60 Unicode characters rejected")
	}
	for _, x := range [][2]string{{"", "friends"}, {strings.Repeat("😀", 61), "public"}, {"a\x00b", "public"}, {"hi", "invalid"}} {
		if profiledomain.ValidNote(x[0], x[1]) {
			t.Fatal("invalid note accepted")
		}
	}
}
func TestProfileNotesIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("local test database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	users := make([]int64, 3)
	names := make([]string, 3)
	tokens := make([]string, 4)
	const secret = "profile-note-recovery-fixture"
	exec := func(sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	session := func(id int64, name string) string {
		t.Helper()
		sid := uuid.NewString()
		exec("INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,now()+interval '1 hour',$3::uuid)", sid+"-fixture", id, sid)
		token, err := authx.Sign(secret, id, name, "Notes Test", sid)
		if err != nil {
			t.Fatal(err)
		}
		return token
	}
	for i := range users {
		names[i] = fmt.Sprintf("note_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','Notes Test') RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", users[i])
		tokens[i] = session(users[i], names[i])
		if i == 0 {
			tokens[3] = session(users[i], names[i])
		}
	}
	s := &server{db: db, jwtSecret: secret}
	mux := http.NewServeMux()
	for pattern, fn := range map[string]http.HandlerFunc{"GET /api/profile/note": s.getProfileNote, "GET /api/users/{username}/note": s.getProfileNote, "POST /api/profile/note": s.saveProfileNote, "DELETE /api/profile/note": s.deleteProfileNote} {
		mux.Handle(pattern, authx.SessionMiddleware(secret, db, fn))
	}
	call := func(user int, method, path, body string, want int) map[string]json.RawMessage {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		if user >= 0 {
			req.Header.Set("Authorization", "Bearer "+tokens[user])
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != want {
			t.Fatalf("%s %s got %d want %d: %s", method, path, rec.Code, want, rec.Body.String())
		}
		result := map[string]json.RawMessage{}
		json.Unmarshal(rec.Body.Bytes(), &result)
		return result
	}
	publish := func(visibility string) profileNote {
		t.Helper()
		data := call(0, "POST", "/api/profile/note", fmt.Sprintf(`{"content":"Một ngày thật đẹp 😀","visibility":%q}`, visibility), 200)
		var n profileNote
		if err = json.Unmarshal(data["note"], &n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	check := func(user int, path string, visible bool) {
		t.Helper()
		data := call(user, "GET", path, "", 200)
		if (string(data["note"]) != "null") != visible {
			t.Fatalf("wrong visibility for user %d: %s", user, data["note"])
		}
	}
	snapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT COALESCE(jsonb_agg(to_jsonb(n) ORDER BY user_id),'[]')::text FROM profile_notes n WHERE user_id=ANY($1)`, users).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	views := func() []string {
		t.Helper()
		path := "/api/users/" + names[0] + "/note"
		return []string{
			string(call(0, "GET", "/api/profile/note", "", 200)["note"]),
			string(call(3, "GET", "/api/profile/note", "", 200)["note"]),
			string(call(1, "GET", path, "", 200)["note"]),
			string(call(2, "GET", path, "", 200)["note"]),
			string(call(2, "GET", "/api/profile/note", "", 200)["note"]),
		}
	}
	fault := func(change, row string, attempt func()) {
		t.Helper()
		before, prior := snapshot(), views()
		name := fmt.Sprintf("profile_note_commit_%d", users[0])
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture profile note commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON profile_notes DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.user_id=%d) EXECUTE FUNCTION %s()", name, change, row, users[0], name))
		defer exec("DROP TRIGGER " + name + " ON profile_notes")
		attempt()
		if snapshot() != before || !slices.Equal(views(), prior) {
			t.Fatal("failed note operation changed durable rows or audience views")
		}
	}
	call(2, "POST", "/api/profile/note", `{"content":"Independent private note","visibility":"private"}`, 200)
	independent := string(call(2, "GET", "/api/profile/note", "", 200)["note"])
	path := "/api/users/" + names[0] + "/note"
	call(-1, "POST", "/api/profile/note", `{"content":"x","visibility":"public"}`, 401)
	call(0, "POST", "/api/profile/note", `{"content":"   ","visibility":"public"}`, 400)
	fault("INSERT", "NEW", func() {
		call(3, "POST", "/api/profile/note", `{"content":"Một ngày thật đẹp 😀","visibility":"friends"}`, 503)
	})
	note := publish("friends")
	if time.Until(note.ExpiresAt) < 23*time.Hour || time.Until(note.ExpiresAt) > 25*time.Hour {
		t.Fatal("wrong expiration")
	}
	check(0, "/api/profile/note", true)
	check(1, path, false)
	check(2, path, false)
	call(0, "PUT", "/api/profile/note", `{"content":"edit","visibility":"public"}`, 405)
	call(0, "POST", "/api/profile/note", `{"content":"edit","visibility":"public"}`, 409)
	call(1, "DELETE", "/api/profile/note", fmt.Sprintf(`{"version":%q}`, note.Version), 409)
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", users[0], users[1])
	check(1, path, true)
	for _, pair := range [][2]int64{{users[0], users[1]}, {users[1], users[0]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		call(1, "GET", path, "", 404)
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
	}
	fault("DELETE", "OLD", func() {
		call(3, "DELETE", "/api/profile/note", fmt.Sprintf(`{"version":%q}`, note.Version), 503)
	})
	call(3, "DELETE", "/api/profile/note", fmt.Sprintf(`{"version":%q}`, note.Version), 200)
	check(0, "/api/profile/note", false)
	check(3, "/api/profile/note", false)
	call(0, "DELETE", "/api/profile/note", fmt.Sprintf(`{"version":%q}`, note.Version), 409)
	check(1, path, false)
	note = publish("private")
	check(1, path, false)
	check(2, path, false)
	call(0, "DELETE", "/api/profile/note", fmt.Sprintf(`{"version":%q}`, note.Version), 200)
	note = publish("public")
	check(2, path, true)
	call(0, "DELETE", "/api/profile/note", `{"version":"outdated"}`, 409)
	check(0, "/api/profile/note", true)
	exec("UPDATE profile_notes SET expires_at=NOW()-INTERVAL '1 second' WHERE user_id=$1", users[0])
	check(0, "/api/profile/note", false)
	check(2, path, false)
	fault("UPDATE", "NEW", func() {
		call(3, "POST", "/api/profile/note", `{"content":"Một ngày thật đẹp 😀","visibility":"friends"}`, 503)
	})
	fresh := publish("friends")
	if fresh.Version == note.Version {
		t.Fatal("new note reused version")
	}
	beforeStale, priorViews := snapshot(), views()
	call(3, "DELETE", "/api/profile/note", fmt.Sprintf(`{"version":%q}`, note.Version), 409)
	if snapshot() != beforeStale || !slices.Equal(views(), priorViews) || priorViews[0] != priorViews[1] || priorViews[2] == "null" || priorViews[3] != "null" || priorViews[4] != independent {
		t.Fatal("stale second device deleted or exposed the new note")
	}
	call(3, "DELETE", "/api/profile/note", fmt.Sprintf(`{"version":%q}`, fresh.Version), 200)
	check(0, "/api/profile/note", false)
	check(1, path, false)
	if string(call(2, "GET", "/api/profile/note", "", 200)["note"]) != independent {
		t.Fatal("independent note changed")
	}
	// Exercise the public API's Unicode boundary, including a permitted
	// newline, rather than only the standalone validator.
	content := strings.Repeat("🌄", 57) + "Á\n日"
	payload := func(text string) string {
		raw, err := json.Marshal(map[string]string{"content": text, "visibility": "public"})
		if err != nil {
			t.Fatal(err)
		}
		return string(raw)
	}
	beforeInvalid := snapshot()
	for _, text := range []string{content + "日", "   ", "abc\tdef"} {
		call(3, "POST", "/api/profile/note", payload(text), 400)
		if snapshot() != beforeInvalid {
			t.Fatal("invalid note changed persisted rows")
		}
	}
	data := call(3, "POST", "/api/profile/note", payload("  "+content+"  "), 200)
	var maxNote profileNote
	if err := json.Unmarshal(data["note"], &maxNote); err != nil ||
		maxNote.Content != content || maxNote.Visibility != "public" ||
		maxNote.Version == "" || maxNote.ExpiresAt.Sub(maxNote.CreatedAt) != 24*time.Hour {
		t.Fatal("maximum-length note content, version or timestamps mismatch", err)
	}
	rawNote := string(data["note"])
	for _, actor := range []int{0, 3} {
		if string(call(actor, "GET", "/api/profile/note", "", 200)["note"]) != rawNote {
			t.Fatal("owner devices disagree after note creation")
		}
	}
	beforeReplay := snapshot()
	call(0, "POST", "/api/profile/note", payload(content), 409)
	for i := 0; i < 2; i++ {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	if snapshot() != beforeReplay {
		t.Fatal("note replay or migration changed stored rows")
	}
	for _, actor := range []int{0, 3} {
		if string(call(actor, "GET", "/api/profile/note", "", 200)["note"]) != rawNote {
			t.Fatal("owner devices disagree after migration")
		}
	}
	if string(call(2, "GET", "/api/profile/note", "", 200)["note"]) != independent {
		t.Fatal("independent note changed during migration")
	}
}
