package main

import (
	"bytes"
	"context"
	"encoding/base32"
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
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestLoginIdentifierIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "fixture-test", totpKey: bytes.Repeat([]byte{3}, 32)}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/auth/login", s.login)
	mux.HandleFunc("GET /api/auth/username-available", s.usernameAvailable)
	mux.Handle("POST /api/auth/2fa/setup", authx.Middleware(s.jwtSecret, http.HandlerFunc(s.twoFactorSetup)))
	mux.Handle("POST /api/auth/2fa/enable", authx.Middleware(s.jwtSecret, http.HandlerFunc(s.twoFactorEnable)))
	create := func() user {
		t.Helper()
		n := fmt.Sprintf("login_fixture_%d", time.Now().UnixNano())
		h, err := bcrypt.GenerateFromPassword([]byte("old-password"), bcrypt.MinCost)
		if err != nil {
			t.Fatal(err)
		}
		var u user
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,$3,$2) RETURNING id,email,username,display_name,created_at`, n+"@example.invalid", n, string(h)).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", u.ID) })
		return u
	}
	ip := fmt.Sprintf("[2001:db8:2::%x:%x]:1234", time.Now().UnixNano()>>16&65535, time.Now().UnixNano()&65535)
	type reply struct {
		Token     string `json:"token"`
		Required  bool   `json:"twoFactorRequired"`
		Ticket    string `json:"ticket"`
		Encoded   string `json:"secret"`
		Enabled   bool   `json:"enabled"`
		Available bool   `json:"available"`
		Error     string `json:"error"`
	}
	req := func(method, path, body, token string, want int) reply {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = ip
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s status=%d want=%d", method, path, w.Code, want)
		}
		var v reply
		if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	login := func(field, value, password string, want int) reply {
		t.Helper()
		return req("POST", "/api/auth/login", fmt.Sprintf(`{%q:%q,"password":%q}`, field, value, password), "", want)
	}
	u := create()
	for _, alias := range []struct{ field, value string }{
		{"email", strings.ToUpper(u.Email)},
		{"identifier", strings.ToUpper(u.Username)},
		{"identifier", strings.ToUpper(u.Email)},
	} {
		if v := login(alias.field, alias.value, "old-password", 200); v.Token == "" || v.Required {
			t.Fatal("alias login failed")
		}
	}
	bad := login("identifier", "missing_fixture", "old-password", 401).Error
	if bad == "" || login("identifier", "missing@example.invalid", "old-password", 401).Error != bad {
		t.Fatal("inconsistent missing account error")
	}
	for i := 0; i < 9; i++ {
		field, value := "email", u.Email
		if i%2 == 0 {
			field, value = "identifier", u.Username
		}
		if v := login(field, value, "wrong-password", 401); v.Error != bad {
			t.Fatal("different error for wrong password")
		}
	}
	login("identifier", u.Username, "old-password", 429)
	login("email", u.Email, "old-password", 429)

	m := create()
	initial := login("email", m.Email, "old-password", 200)
	setup := req("POST", "/api/auth/2fa/setup", "{}", initial.Token, 200)
	plain, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(setup.Encoded)
	if err != nil {
		t.Fatal(err)
	}
	enabled := req("POST", "/api/auth/2fa/enable", fmt.Sprintf(`{"code":%q}`, totpCode(plain, time.Now().Unix()/30, 6)), initial.Token, 200)
	if !enabled.Enabled {
		t.Fatal("setup failed")
	}
	for _, alias := range []struct{ field, value string }{{"email", m.Email}, {"identifier", strings.ToUpper(m.Username)}} {
		if v := login(alias.field, alias.value, "old-password", 200); !v.Required || v.Ticket == "" || v.Token != "" {
			t.Fatal("alias bypassed 2FA")
		}
	}

	available := "/api/auth/username-available?username="
	if req("GET", available+strings.ToUpper(u.Username), "", "", 200).Available {
		t.Fatal("existing username marked available")
	}
	if !req("GET", available+"unregistered_fixture_name", "", "", 200).Available {
		t.Fatal("unused username rejected")
	}
	req("GET", available+"ab", "", "", 400)
	req("GET", available+"bad%40name", "", "", 400)
	// Independent rate budget for the public availability endpoint.
	for i := 0; i < 28; i++ {
		req("GET", available+"unregistered_fixture_name", "", "", 200)
	}
	req("GET", available+"unregistered_fixture_name", "", "", 429)
}
