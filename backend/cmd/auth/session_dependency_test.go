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

func TestSessionDependencyOutageIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil || !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		t.Fatal("disposable DB required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	apiDB, err := pgxpool.NewWithConfig(ctx, cfg.Copy())
	if err != nil {
		t.Fatal(err)
	}
	defer apiDB.Close()
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	name, err := newUsername()
	if err != nil {
		t.Fatal(err)
	}
	var uid int64
	if err := db.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,'!') RETURNING id", name+"@example.invalid", name).Scan(&uid); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", uid)
	const secret = "dependency-outage-fixture"
	var tokens, refreshes, ids [3]string
	var keys []string
	defer func() {
		if len(keys) > 0 {
			clean, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(clean, keys...).Err(); err != nil {
				t.Error(err)
			}
		}
	}()
	for i := range ids {
		refreshes[i], err = randomURL(32)
		if err != nil {
			t.Fatal(err)
		}
		if err := db.QueryRow(ctx, "INSERT INTO auth_sessions(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+INTERVAL '1 hour') RETURNING session_id::text", sessionHash(refreshes[i]), uid).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		keys = append(keys, fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, ids[i]), fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, ids[i]))
		tokens[i], err = authx.Sign(secret, uid, name, name, ids[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	healthy := (&server{db: apiDB, redis: rdb, jwtSecret: secret}).routes()
	request := func(mux http.Handler, method, path, token, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, req)
		if w.Code != want {
			t.Fatalf("%s %s status=%d want=%d", method, path, w.Code, want)
		}
		return w.Body.Bytes()
	}
	const status, profile = "/api/auth/session/status", "/api/auth/me"
	request(healthy, "GET", status, tokens[0], "", 204)
	request(healthy, "GET", status, tokens[1], "", 204)
	request(healthy, "POST", "/api/auth/logout", "", fmt.Sprintf(`{"refreshToken":%q}`, refreshes[1]), 204)
	request(healthy, "GET", status, tokens[1], "", 401)

	// Close only the application's private client, never the shared service.
	offlineRedis := redis.NewClient(&redis.Options{Addr: addr})
	offlineRedis.Close()
	fallback := (&server{db: apiDB, redis: offlineRedis, jwtSecret: secret}).routes()
	request(fallback, "GET", status, tokens[0], "", 204)
	var got user
	if err := json.Unmarshal(request(fallback, "GET", profile, tokens[0], "", 200), &got); err != nil || got.ID != uid {
		t.Fatal("valid PostgreSQL fallback did not return own account")
	}
	request(fallback, "GET", profile, tokens[1], "", 401)
	request(fallback, "GET", status, tokens[1], "", 401)
	request(fallback, "GET", status, "invalid", "", 401)

	// A separate closed DB pool models a failed DB connection, not deletion.
	// Redis tombstones still deny; a cold cache or both dependencies unavailable
	// must not authorize or create a new session.
	apiDB.Close()
	request(healthy, "GET", status, tokens[1], "", 401)
	request(healthy, "GET", status, tokens[2], "", 503)
	request(fallback, "GET", status, tokens[0], "", 503)
	request(fallback, "GET", profile, tokens[0], "", 503)
	request(fallback, "POST", "/api/auth/refresh", "", fmt.Sprintf(`{"refreshToken":%q}`, refreshes[0]), 503)
	var count int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE user_id=$1", uid).Scan(&count); err != nil || count != 2 {
		t.Fatal("dependency outage changed authoritative sessions", count, err)
	}
}
