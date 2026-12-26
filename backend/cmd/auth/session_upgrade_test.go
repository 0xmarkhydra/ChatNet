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
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestLegacyRefreshUpgradesExistingSessionAfterMigration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_AUTH_UPGRADE_DATABASE_URL")
	if dsn == "" {
		t.Skip("requires a new disposable loopback database for the legacy schema")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid fixture database configuration")
	}
	if cfg.ConnConfig.Host != "127.0.0.1" || (cfg.ConnConfig.Database != "chatnet_auth_upgrade" && cfg.ConnConfig.Database != "test_d") {
		t.Fatal("legacy fixture requires its dedicated local database")
	}

	ctx, expire := context.WithTimeout(context.Background(), 45*time.Second)
	defer expire()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal("open synthetic legacy database")
	}
	t.Cleanup(db.Close)

	var empty bool
	if err := db.QueryRow(ctx, `SELECT current_schema()='public' AND NOT EXISTS(SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE')`).Scan(&empty); err != nil || !empty {
		t.Fatalf("expected a new fixture database: %v", err)
	}
	const preDeviceSessionSchema = `
		CREATE TABLE users (
			id BIGSERIAL PRIMARY KEY,
			email VARCHAR(254) UNIQUE NOT NULL,
			username VARCHAR(64) UNIQUE NOT NULL,
			password_hash TEXT NOT NULL,
			display_name VARCHAR(100) NOT NULL,
			email_verified_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		);
		CREATE TABLE auth_sessions (
			token_hash TEXT PRIMARY KEY,
			user_id BIGINT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
			expires_at TIMESTAMPTZ NOT NULL,
			created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
		);
	`
	if _, err := db.Exec(ctx, preDeviceSessionSchema); err != nil {
		t.Fatal(err)
	}
	var userID int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
		VALUES('legacy-fixture@example.invalid','legacy_fixture','!','Legacy fixture')
		RETURNING id`).Scan(&userID); err != nil {
		t.Fatal(err)
	}
	const fixtureSecret = "chatnet-synthetic-session-compatibility"
	access, err := authx.Sign(fixtureSecret, userID, "legacy_fixture", "Legacy fixture")
	if err != nil {
		t.Fatal(err)
	}
	validRefresh, err := randomURL(32)
	if err != nil {
		t.Fatal(err)
	}
	expiredRefresh, err := randomURL(32)
	if err != nil {
		t.Fatal(err)
	}
	originalExpiry := time.Now().UTC().Truncate(time.Second).Add(time.Hour)
	if _, err := db.Exec(ctx, `INSERT INTO auth_sessions(token_hash,user_id,expires_at)
		VALUES ($1,$3,$4),($2,$3,$5)`, sessionHash(validRefresh), sessionHash(expiredRefresh), userID, originalExpiry, originalExpiry.Add(-2*time.Hour)); err != nil {
		t.Fatal(err)
	}

	var assignedSID string
	for pass := 0; pass < 2; pass++ {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatalf("upgrade run %d: %v", pass+1, err)
		}
		var sid, displayName string
		var expiry time.Time
		if err := db.QueryRow(ctx, `SELECT session_id::text,expires_at,display_name
			FROM auth_sessions JOIN users ON users.id=auth_sessions.user_id WHERE token_hash=$1`,
			sessionHash(validRefresh)).Scan(&sid, &expiry, &displayName); err != nil {
			t.Fatal(err)
		}
		if sid == "" || !expiry.Equal(originalExpiry) || displayName != "Legacy fixture" ||
			(pass != 0 && sid != assignedSID) {
			t.Fatal("migration did not retain the existing session and user")
		}
		assignedSID = sid
	}

	s := &server{db: db, jwtSecret: fixtureSecret}
	request := func(handler http.Handler, token, refresh string) *httptest.ResponseRecorder {
		raw, err := json.Marshal(map[string]string{"refreshToken": refresh})
		if err != nil {
			t.Fatal(err)
		}
		r := httptest.NewRequest(http.MethodPost, "/", strings.NewReader(string(raw))).WithContext(ctx)
		if token != "" {
			r.Header.Set("Authorization", "Bearer "+token)
		}
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		return w
	}
	requireCode := func(got *httptest.ResponseRecorder, want int) {
		t.Helper()
		if got.Code != want {
			t.Fatalf("status %d, want %d", got.Code, want)
		}
	}
	guard := authx.SessionMiddleware(fixtureSecret, db, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		claims, ok := authx.ClaimsFromContext(r.Context())
		if !ok || claims.UserID != userID || claims.SessionID != assignedSID {
			t.Error("guard lost the existing user or session identity")
			return
		}
		w.WriteHeader(http.StatusNoContent)
	}))
	refresh := http.HandlerFunc(s.refresh)
	requireCode(request(guard, access, ""), http.StatusUnauthorized)
	// Refresh never reads Authorization: an empty refresh token is refused even
	// when a valid legacy access token is attached.
	requireCode(request(refresh, access, ""), http.StatusUnauthorized)
	requireCode(request(refresh, access, expiredRefresh), http.StatusUnauthorized)
	renewed := request(refresh, access, validRefresh)
	requireCode(renewed, http.StatusOK)
	if renewed.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("refresh response must not be cached")
	}
	var result struct {
		Token        string `json:"token"`
		RefreshToken string `json:"refreshToken"`
		User         struct {
			ID int64 `json:"id"`
		} `json:"user"`
	}
	if err := json.Unmarshal(renewed.Body.Bytes(), &result); err != nil {
		t.Fatal(err)
	}
	claims, err := authx.Parse(fixtureSecret, result.Token)
	if err != nil || claims.SessionID != assignedSID || claims.UserID != userID ||
		result.User.ID != userID || result.RefreshToken != validRefresh {
		t.Fatal("expected a bound access token for the original session only")
	}
	var rows int
	var stillExpires time.Time
	if err := db.QueryRow(ctx, `SELECT COUNT(*) FROM auth_sessions WHERE user_id=$1`, userID).Scan(&rows); err != nil || rows != 2 {
		t.Fatalf("refresh changed session cardinality: %d, error: %v", rows, err)
	}
	if err := db.QueryRow(ctx, `SELECT expires_at FROM auth_sessions WHERE token_hash=$1`, sessionHash(validRefresh)).Scan(&stillExpires); err != nil || !stillExpires.Equal(originalExpiry) {
		t.Fatalf("refresh changed fixed session expiry: %v", err)
	}
	requireCode(request(guard, result.Token, ""), http.StatusNoContent)
	requireCode(request(http.HandlerFunc(s.logout), "", validRefresh), http.StatusNoContent)
	requireCode(request(guard, result.Token, ""), http.StatusUnauthorized)
	requireCode(request(refresh, access, validRefresh), http.StatusUnauthorized)
}
