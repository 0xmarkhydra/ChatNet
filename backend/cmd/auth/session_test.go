package main

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestRefreshRejectsInvalidCredentials(t *testing.T) {
	s := &server{jwtSecret: "test"}
	for _, body := range []string{`{`, `{"refreshToken":"short"}`, `{"refreshToken":123}`, `{"unknown":"value"}`, `{} {}`, `{"refreshToken":"` + strings.Repeat("x", 2000) + `"}`} {
		w := httptest.NewRecorder()
		s.refresh(w, httptest.NewRequest("POST", "/api/auth/refresh", strings.NewReader(body)))
		if w.Code != http.StatusBadRequest {
			t.Fatalf("got %d for %s", w.Code, body)
		}
	}
	expired, err := jwt.NewWithClaims(jwt.SigningMethodHS256, authx.Claims{
		UserID: 1,
		RegisteredClaims: jwt.RegisteredClaims{
			ExpiresAt: jwt.NewNumericDate(time.Now().Add(-time.Minute)),
		},
	}).SignedString([]byte(s.jwtSecret))
	if err != nil {
		t.Fatal(err)
	}
	for _, access := range []string{"", "invalid", expired} {
		w := httptest.NewRecorder()
		r := httptest.NewRequest("POST", "/api/auth/refresh", strings.NewReader(`{}`))
		r.Header.Set("Authorization", "Bearer "+access)
		s.refresh(w, r)
		if w.Code != http.StatusUnauthorized {
			t.Fatalf("invalid access upgraded: %d", w.Code)
		}
	}
}

func TestSessionIntegration(t *testing.T) {
	if os.Getenv("CHATNET_TEST_DATABASE_URL") == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL for disposable database")
	}
	ctx := context.Background()
	db, err := pgxpool.New(ctx, os.Getenv("CHATNET_TEST_DATABASE_URL"))
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	name, err := newUsername()
	if err != nil {
		t.Fatal(err)
	}
	var u user
	err = db.QueryRow(ctx, `INSERT INTO users(email,username,display_name,password_hash)
		VALUES($1,$2,'Session test','!') RETURNING id,email,username,display_name,created_at`,
		name+"@example.com", name).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", u.ID)
	s := &server{db: db, jwtSecret: "session-test"}
	w := httptest.NewRecorder()
	s.startSession(w, httptest.NewRequest("POST", "/", nil), u, http.StatusOK)
	var initial struct{ Token, RefreshToken string }
	if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &initial) != nil || len(initial.RefreshToken) != 43 {
		t.Fatalf("session issue failed: %d %s", w.Code, w.Body.String())
	}
	if w.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("credentials must not be cached")
	}
	initialClaims, err := authx.Parse(s.jwtSecret, initial.Token)
	if err != nil || initialClaims.SessionID == "" {
		t.Fatal("access token must be bound to its session")
	}
	active, err := authx.SessionActive(ctx, db, initialClaims)
	if err != nil || !active {
		t.Fatal("newly created access token should be authorized")
	}
	var hash string
	var expires time.Time
	if err := db.QueryRow(ctx, "SELECT token_hash,expires_at FROM auth_sessions WHERE user_id=$1", u.ID).Scan(&hash, &expires); err != nil {
		t.Fatal(err)
	}
	if hash != sessionHash(initial.RefreshToken) || time.Until(expires) > sessionTTL || time.Until(expires) < sessionTTL-time.Minute {
		t.Fatal("session hash or bounded expiry incorrect")
	}
	call := func(handler http.HandlerFunc, refresh, access string, status int) *httptest.ResponseRecorder {
		t.Helper()
		body, _ := json.Marshal(map[string]string{"refreshToken": refresh})
		r := httptest.NewRequest("POST", "/", strings.NewReader(string(body)))
		r.Header.Set("Authorization", "Bearer "+access)
		w := httptest.NewRecorder()
		handler(w, r)
		if w.Code != status {
			t.Fatalf("got %d want %d: %s", w.Code, status, w.Body.String())
		}
		return w
	}
	// A restart needs only PostgreSQL and the same signing secret, not Redis.
	s = &server{db: db, jwtSecret: s.jwtSecret}
	if _, err := db.Exec(ctx, "UPDATE users SET display_name='Updated' WHERE id=$1", u.ID); err != nil {
		t.Fatal(err)
	}
	for i := 0; i < 3; i++ {
		result := call(s.refresh, initial.RefreshToken, "expired-access-is-not-needed", http.StatusOK)
		var renewed struct{ Token, RefreshToken string }
		if err := json.Unmarshal(result.Body.Bytes(), &renewed); err != nil {
			t.Fatal(err)
		}
		claims, err := authx.Parse(s.jwtSecret, renewed.Token)
		if err != nil || claims.UserID != u.ID || claims.DisplayName != "Updated" || renewed.RefreshToken != initial.RefreshToken {
			t.Fatal("refresh did not retain user identity and current profile")
		}
	}
	call(s.refresh, strings.Repeat("x", 43), initial.Token, http.StatusUnauthorized)

	// Expire a real sibling session, not an already deleted row. The old
	// credential cannot refresh, and issuing a new session removes only
	// expired credentials without extending the original session lifetime.
	type credential struct{ Token, RefreshToken string }
	issueSibling := func() (credential, *authx.Claims) {
		t.Helper()
		w := httptest.NewRecorder()
		s.startSession(w, httptest.NewRequest("POST", "/", nil), u, http.StatusOK)
		var v credential
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &v) != nil || len(v.RefreshToken) != 43 {
			t.Fatal("sibling session issue failed")
		}
		claims, err := authx.Parse(s.jwtSecret, v.Token)
		if err != nil || claims.UserID != u.ID || claims.SessionID == initialClaims.SessionID {
			t.Fatal("sibling session not independently bound")
		}
		return v, claims
	}
	expiring, expiredClaims := issueSibling()
	if active, err := authx.SessionActive(ctx, db, expiredClaims); err != nil || !active {
		t.Fatal("sibling was not active before expiry", err)
	}
	if tag, err := db.Exec(ctx, "UPDATE auth_sessions SET expires_at=NOW()-INTERVAL '1 second' WHERE session_id=$1::uuid AND user_id=$2", expiredClaims.SessionID, u.ID); err != nil || tag.RowsAffected() != 1 {
		t.Fatal("could not expire exact sibling", err)
	}
	snapshot := func(query string, args ...any) string {
		t.Helper()
		var raw string
		if err := db.QueryRow(ctx, query, args...).Scan(&raw); err != nil {
			t.Fatal(err)
		}
		return raw
	}
	all := func() string {
		return snapshot("SELECT jsonb_agg(to_jsonb(s) ORDER BY session_id)::text FROM auth_sessions s WHERE user_id=$1", u.ID)
	}
	beforeExpiry := all()
	for range 3 {
		w := call(s.refresh, expiring.RefreshToken, expiring.Token, http.StatusUnauthorized)
		var denied map[string]any
		if json.Unmarshal(w.Body.Bytes(), &denied) != nil || denied["token"] != nil || denied["refreshToken"] != nil || denied["user"] != nil {
			t.Fatal("expired session received credentials")
		}
	}
	if active, err := authx.SessionActive(ctx, db, expiredClaims); err != nil || active || all() != beforeExpiry {
		t.Fatal("expired refresh modified or reactivated session", err)
	}
	if active, err := authx.SessionActive(ctx, db, initialClaims); err != nil || !active {
		t.Fatal("expiry affected different session", err)
	}
	siblingBefore := snapshot("SELECT to_jsonb(s)::text FROM auth_sessions s WHERE session_id=$1::uuid", initialClaims.SessionID)
	replacement, replacementClaims := issueSibling()
	if replacementClaims.SessionID == expiredClaims.SessionID {
		t.Fatal("new session reused expired session identity")
	}
	var rows int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE user_id=$1 AND (session_id=$2::uuid OR session_id=$3::uuid)", u.ID, initialClaims.SessionID, replacementClaims.SessionID).Scan(&rows); err != nil || rows != 2 {
		t.Fatal("active sibling lost during expiry cleanup", rows, err)
	}
	if err := db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE session_id=$1::uuid", expiredClaims.SessionID).Scan(&rows); err != nil || rows != 0 {
		t.Fatal("expired session not removed", rows, err)
	}
	if snapshot("SELECT to_jsonb(s)::text FROM auth_sessions s WHERE session_id=$1::uuid", initialClaims.SessionID) != siblingBefore {
		t.Fatal("issuing replacement altered original session")
	}
	call(s.refresh, expiring.RefreshToken, expiring.Token, http.StatusUnauthorized)
	call(s.refresh, initial.RefreshToken, "", http.StatusOK)
	var stillExpires time.Time
	if err := db.QueryRow(ctx, "SELECT expires_at FROM auth_sessions WHERE session_id=$1::uuid", initialClaims.SessionID).Scan(&stillExpires); err != nil || !stillExpires.Equal(expires) {
		t.Fatal("original fixed refresh lifetime changed", err)
	}
	call(s.logout, replacement.RefreshToken, "", http.StatusNoContent)
	call(s.logout, initial.RefreshToken, "", http.StatusNoContent)
	active, err = authx.SessionActive(ctx, db, initialClaims)
	if err != nil || active {
		t.Fatal("revoked session still authorizes its access token")
	}
	call(s.logout, initial.RefreshToken, "", http.StatusNoContent)
	call(s.refresh, initial.RefreshToken, initial.Token, http.StatusUnauthorized)

	// Revoked access credentials must never mint a new refresh token.
	call(s.refresh, "", initial.Token, http.StatusUnauthorized)
	if _, err := db.Exec(ctx, "UPDATE auth_sessions SET expires_at=NOW()-INTERVAL '1 second' WHERE user_id=$1", u.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "DELETE FROM users WHERE id=$1", u.ID); err != nil {
		t.Fatal(err)
	}
	call(s.refresh, "", initial.Token, http.StatusUnauthorized)
	db.Close()
	call(s.refresh, initial.RefreshToken, "", http.StatusServiceUnavailable)
	call(s.logout, initial.RefreshToken, "", http.StatusServiceUnavailable)
}
