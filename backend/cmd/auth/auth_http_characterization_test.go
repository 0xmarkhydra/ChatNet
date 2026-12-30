package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/routecontract"
	"golang.org/x/crypto/bcrypt"
)

// SOCCO-229: pins the observable HTTP behaviour of the password and session
// flows (status, JSON keys, cache headers) through the real router, so the
// handler/service/repository split (SOCCO-235) can be checked against it.
func TestAuthHTTPCharacterizationIntegration(t *testing.T) {
	db, rdb := routecontract.Integration(t)
	ctx := context.Background()
	stamp := time.Now().UnixNano()
	email := fmt.Sprintf("char_%d@example.invalid", stamp)
	username := fmt.Sprintf("char_%d", stamp)
	hash, err := bcrypt.GenerateFromPassword([]byte("characterize-pass"), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	var userID int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,$3,'Char Test') RETURNING id`,
		email, username, string(hash)).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _, _ = db.Exec(ctx, "DELETE FROM users WHERE id=$1", userID) })

	mux := (&server{db: db, redis: rdb, jwtSecret: "char-secret"}).routes()
	do := func(method, path, body, bearer string) *httptest.ResponseRecorder {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("User-Agent", "characterization")
		req.RemoteAddr = fmt.Sprintf("192.0.2.%d:1234", stamp%200+1)
		if bearer != "" {
			req.Header.Set("Authorization", "Bearer "+bearer)
		}
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		return rec
	}
	keys := func(rec *httptest.ResponseRecorder) string {
		t.Helper()
		var obj map[string]json.RawMessage
		if err := json.Unmarshal(rec.Body.Bytes(), &obj); err != nil {
			t.Fatalf("not a JSON object: %s", rec.Body.String())
		}
		out := make([]string, 0, len(obj))
		for k := range obj {
			out = append(out, k)
		}
		sort.Strings(out)
		return strings.Join(out, ",")
	}
	expect := func(step string, rec *httptest.ResponseRecorder, status int, wantKeys string) {
		t.Helper()
		if rec.Code != status {
			t.Fatalf("%s: status %d, want %d: %s", step, rec.Code, status, rec.Body.String())
		}
		if wantKeys != "" {
			if got := keys(rec); got != wantKeys {
				t.Fatalf("%s: keys %q, want %q", step, got, wantKeys)
			}
		}
	}

	expect("wrong password", do("POST", "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":"nope"}`, email), ""), 401, "error")
	expect("unknown email", do("POST", "/api/auth/login", `{"email":"nobody@example.invalid","password":"x"}`, ""), 401, "error")
	login := do("POST", "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":"characterize-pass"}`, strings.ToUpper(email)), "")
	expect("login", login, 200, "refreshToken,token,user")
	if login.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("login must not be cached")
	}
	var session struct {
		Token        string `json:"token"`
		RefreshToken string `json:"refreshToken"`
		User         map[string]any
	}
	if err := json.Unmarshal(login.Body.Bytes(), &session); err != nil {
		t.Fatal("invalid fixture login response")
	}
	claims, err := authx.Parse("char-secret", session.Token)
	if err != nil || claims.UserID != userID || claims.SessionID == "" {
		t.Fatal("invalid issued fixture session")
	}
	active := fmt.Sprintf("chatnet:auth:session:active:%d:%s", userID, claims.SessionID)
	revoked := fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", userID, claims.SessionID)
	t.Cleanup(func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		if err := rdb.Del(cleanup, active, revoked).Err(); err != nil {
			t.Error("clean characterization fixture session keys failed")
		}
	})
	userKeys := make([]string, 0, len(session.User))
	for k := range session.User {
		userKeys = append(userKeys, k)
	}
	sort.Strings(userKeys)
	if strings.Join(userKeys, ",") != "createdAt,displayName,email,id,username" {
		t.Fatalf("user keys %v", userKeys)
	}

	expect("me", do("GET", "/api/auth/me", "", session.Token), 200, "createdAt,displayName,email,id,username")
	expect("refresh", do("POST", "/api/auth/refresh", fmt.Sprintf(`{"refreshToken":%q}`, session.RefreshToken), ""), 200, "refreshToken,token,user")
	expect("refresh without token", do("POST", "/api/auth/refresh", `{}`, session.Token), 401, "error")
	expect("refresh malformed", do("POST", "/api/auth/refresh", `{"refreshToken":"short"}`, ""), 400, "error")

	list := do("POST", "/api/auth/sessions/list", fmt.Sprintf(`{"refreshToken":%q}`, session.RefreshToken), "")
	expect("list sessions", list, 200, "")
	var sessions []map[string]any
	if err := json.Unmarshal(list.Body.Bytes(), &sessions); err != nil || len(sessions) != 1 || sessions[0]["current"] != true || sessions[0]["userAgent"] != "characterization" {
		t.Fatalf("sessions: %s", list.Body.String())
	}
	expect("revoke unknown session", do("POST", "/api/auth/sessions/revoke",
		fmt.Sprintf(`{"refreshToken":%q,"sessionId":"00000000-0000-0000-0000-000000000000"}`, session.RefreshToken), ""), 404, "error")
	expect("revoke others", do("POST", "/api/auth/sessions/revoke-others", fmt.Sprintf(`{"refreshToken":%q}`, session.RefreshToken), ""), 204, "")

	logout := do("POST", "/api/auth/logout", fmt.Sprintf(`{"refreshToken":%q}`, session.RefreshToken), "")
	expect("logout", logout, 204, "")
	expect("logout again is idempotent", do("POST", "/api/auth/logout", fmt.Sprintf(`{"refreshToken":%q}`, session.RefreshToken), ""), 204, "")
	expect("refresh after logout", do("POST", "/api/auth/refresh", fmt.Sprintf(`{"refreshToken":%q}`, session.RefreshToken), ""), 401, "error")
	expect("me after logout", do("GET", "/api/auth/me", "", session.Token), 401, "")
	expect("list after logout", do("POST", "/api/auth/sessions/list", fmt.Sprintf(`{"refreshToken":%q}`, session.RefreshToken), ""), 401, "error")
	if http.StatusNoContent != logout.Code || logout.Body.Len() != 0 {
		t.Fatal("logout must return an empty 204")
	}
	if ttl, err := rdb.TTL(ctx, revoked).Result(); err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
		t.Fatal("logout marker must outlive access token", err)
	}
}
