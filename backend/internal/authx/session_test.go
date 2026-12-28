package authx

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

const testSessionID = "aa000000-0000-4000-8000-000000000001"

type sessionRowStub struct {
	active      bool
	err         error
	remainingMS int64
}

func (r sessionRowStub) Scan(dest ...any) error {
	if r.err != nil {
		return r.err
	}
	switch v := dest[0].(type) {
	case *bool:
		*v = r.active
	case *int64:
		if r.active {
			*v = r.remainingMS
			if *v == 0 {
				*v = sessionCacheTTL.Milliseconds()
			}
		}
	}
	return nil
}

type sessionDBStub struct {
	active      bool
	err         error
	calls       int
	id          string
	userID      int64
	remainingMS int64
}

func (s *sessionDBStub) QueryRow(_ context.Context, _ string, args ...any) pgx.Row {
	s.calls++
	s.id = args[0].(string)
	s.userID = args[1].(int64)
	return sessionRowStub{active: s.active, err: s.err, remainingMS: s.remainingMS}
}

func TestSessionMiddlewareChecksRevokedAccessTokens(t *testing.T) {
	token, err := Sign("secret", 23, "example", "Example", testSessionID)
	if err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name   string
		active bool
		dbErr  error
		status int
	}{
		{"active", true, nil, http.StatusNoContent},
		{"revoked", false, nil, http.StatusUnauthorized},
		{"database unavailable", false, errors.New("database down"), http.StatusServiceUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			db := &sessionDBStub{active: tc.active, err: tc.dbErr}
			next := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				claims, ok := ClaimsFromContext(r.Context())
				if !ok || claims.UserID != 23 || claims.SessionID != testSessionID {
					t.Error("missing validated claims")
				}
				w.WriteHeader(http.StatusNoContent)
			})
			req := httptest.NewRequest(http.MethodGet, "/api/profile", nil)
			req.Header.Set("Authorization", "Bearer "+token)
			rec := httptest.NewRecorder()
			SessionMiddleware("secret", db, next).ServeHTTP(rec, req)
			if rec.Code != tc.status {
				t.Fatalf("status %d, expected %d", rec.Code, tc.status)
			}
			if db.calls != 1 || db.id != testSessionID || db.userID != 23 {
				t.Fatalf("session owner was not checked: %+v", db)
			}
		})
	}
}

type sessionRaceRow struct {
	onScan func()
}

func (r sessionRaceRow) Scan(dest ...any) error {
	r.onScan()
	*dest[0].(*int64) = sessionCacheTTL.Milliseconds()
	return nil
}

type sessionRaceDB struct {
	onScan func()
}

func (r sessionRaceDB) QueryRow(context.Context, string, ...any) pgx.Row {
	return sessionRaceRow{onScan: r.onScan}
}

func TestSessionRedisCacheAndRevocation(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		addr = "127.0.0.1:6379"
	}
	client := redis.NewClient(&redis.Options{Addr: addr, DialTimeout: time.Second, ReadTimeout: time.Second, WriteTimeout: time.Second})
	defer client.Close()
	ctx := context.Background()
	if err := client.Ping(ctx).Err(); err != nil {
		if os.Getenv("CHATNET_TEST_REDIS_ADDR") != "" {
			t.Fatalf("configured test Redis unavailable: %v", err)
		}
		t.Skip("set CHATNET_TEST_REDIS_ADDR or start local Redis to exercise session cache")
	}
	claims := &Claims{UserID: time.Now().UnixNano(), SessionID: testSessionID}
	activeKey := sessionCacheKey(claims.UserID, claims.SessionID)
	revokedKey := sessionRevokedKey(claims.UserID, claims.SessionID)
	keys := []string{activeKey, revokedKey,
		sessionCacheKey(claims.UserID+1, testSessionID), sessionRevokedKey(claims.UserID+1, testSessionID),
		sessionCacheKey(claims.UserID+2, testSessionID), sessionRevokedKey(claims.UserID+2, testSessionID)}
	if n, err := client.Exists(ctx, keys...).Result(); err != nil || n != 0 {
		t.Fatal("session fixture keys not empty", err)
	}
	defer func() {
		// The request client is deliberately closed to exercise the outage path.
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		cleaner := redis.NewClient(&redis.Options{Addr: addr, DialTimeout: time.Second, ReadTimeout: time.Second, WriteTimeout: time.Second})
		defer cleaner.Close()
		if err := cleaner.Del(cleanup, keys...).Err(); err != nil {
			t.Error("clean session cache fixture keys failed", err)
		}
	}()

	db := &sessionDBStub{active: true}
	active, err := SessionActiveCached(ctx, db, client, claims)
	if err != nil || !active || db.calls != 1 {
		t.Fatalf("initial session not cached: active=%v err=%v dbcalls=%d", active, err, db.calls)
	}
	db.err = errors.New("database down")
	active, err = SessionActiveCached(ctx, db, client, claims)
	if err != nil || !active || db.calls != 1 {
		t.Fatalf("cache hit still queried PostgreSQL: active=%v err=%v dbcalls=%d", active, err, db.calls)
	}
	if err := InvalidateSessions(ctx, client, claims.UserID, claims.SessionID); err != nil {
		t.Fatal(err)
	}
	active, err = SessionActiveCached(ctx, db, client, claims)
	if err != nil || active || db.calls != 1 {
		t.Fatalf("revocation must override cached access: active=%v err=%v dbcalls=%d", active, err, db.calls)
	}
	if n := client.Exists(ctx, activeKey).Val(); n != 0 {
		t.Fatal("revocation left positive cache entry")
	}

	// The second user, even with an identical sid, must have separate cache keys.
	other := &Claims{UserID: claims.UserID + 1, SessionID: testSessionID}
	otherDB := &sessionDBStub{active: true}
	active, err = SessionActiveCached(ctx, otherDB, client, other)
	if err != nil || !active {
		t.Fatalf("another account was affected by revocation: %v %v", active, err)
	}

	// A DB query that overlaps a revocation must not refill the positive key.
	racing := &Claims{UserID: claims.UserID + 2, SessionID: testSessionID}
	raceDB := sessionRaceDB{onScan: func() {
		if err := InvalidateSessions(ctx, client, racing.UserID, racing.SessionID); err != nil {
			t.Fatal(err)
		}
	}}
	active, err = SessionActiveCached(ctx, raceDB, client, racing)
	if err != nil || active {
		t.Fatalf("racing cache fill resurrected revoked session: %v %v", active, err)
	}
	if client.Exists(ctx, sessionCacheKey(racing.UserID, racing.SessionID)).Val() != 0 {
		t.Fatal("race repopulated active cache after revocation")
	}

	for _, key := range []string{revokedKey, sessionRevokedKey(racing.UserID, racing.SessionID)} {
		if ttl, err := client.TTL(ctx, key).Result(); err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
			t.Fatal("revocation marker must outlive access token", err)
		}
	}

	// A cache entry may be shorter than the default TTL and expired DB
	// sessions must never create a positive cache entry.
	if err := client.Del(ctx, sessionCacheKey(other.UserID, other.SessionID)).Err(); err != nil {
		t.Fatal(err)
	}
	otherDB.remainingMS = 1200
	if active, err := SessionActiveCached(ctx, otherDB, client, other); err != nil || !active {
		t.Fatal("short session was not accepted", err)
	}
	if ttl, err := client.PTTL(ctx, sessionCacheKey(other.UserID, other.SessionID)).Result(); err != nil || ttl <= 0 || ttl > 1200*time.Millisecond {
		t.Fatal("cache TTL exceeds remaining session lifetime", ttl, err)
	}
	if err := client.Del(ctx, sessionCacheKey(other.UserID, other.SessionID)).Err(); err != nil {
		t.Fatal(err)
	}
	otherDB.active = false
	if active, err := SessionActiveCached(ctx, otherDB, client, other); err != nil || active {
		t.Fatal("expired session accepted", err)
	}
	if client.Exists(ctx, sessionCacheKey(other.UserID, other.SessionID)).Val() != 0 {
		t.Fatal("expired session cached")
	}

	// Redis failures must fall back to PostgreSQL, never trust a stale local cache.
	client.Close()
	offline := &sessionDBStub{active: false}
	active, err = SessionActiveCached(ctx, offline, client, other)
	if err != nil || active || offline.calls != 1 {
		t.Fatalf("Redis outage did not consult PostgreSQL: %v %v %d", active, err, offline.calls)
	}
	offline.err = errors.New("database unavailable")
	_, err = SessionActiveCached(ctx, offline, client, other)
	if err == nil {
		t.Fatal("simultaneous Redis/PostgreSQL failure must fail closed")
	}
}

func TestSessionMiddlewareRejectsTokensWithoutBackingSession(t *testing.T) {
	for _, sid := range []string{"", "not-a-uuid"} {
		token, err := Sign("secret", 23, "example", "Example", sid)
		if err != nil {
			t.Fatal(err)
		}
		db := &sessionDBStub{active: true}
		req := httptest.NewRequest(http.MethodGet, "/api/profile", nil)
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		SessionMiddleware("secret", db, http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
			t.Error("invalid token reached endpoint")
		})).ServeHTTP(rec, req)
		if rec.Code != http.StatusUnauthorized || db.calls != 0 {
			t.Fatalf("invalid sid %q accepted: status=%d calls=%d", sid, rec.Code, db.calls)
		}
	}
}

func TestSessionCacheTTLIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, stop := context.WithTimeout(context.Background(), 15*time.Second)
	defer stop()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	name := "ttl_" + uuid.NewString()
	claims := &Claims{SessionID: uuid.NewString()}
	if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!','fixture') RETURNING id", name+"@example.invalid", name).Scan(&claims.UserID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", claims.UserID)
	key := sessionCacheKey(claims.UserID, claims.SessionID)
	defer rdb.Del(context.Background(), key)
	if _, err := db.Exec(ctx, "INSERT INTO auth_sessions(token_hash,user_id,session_id,expires_at) VALUES($1,$2,$3::uuid,clock_timestamp()+interval '2 seconds')", name, claims.UserID, claims.SessionID); err != nil {
		t.Fatal(err)
	}
	if active, err := SessionActiveCached(ctx, db, rdb, claims); err != nil || !active {
		t.Fatal("short-lived session not authorized", err)
	}
	if ttl, err := rdb.PTTL(ctx, key).Result(); err != nil || ttl <= 0 || ttl > 2*time.Second {
		t.Fatal("positive cache exceeds database lifetime", ttl, err)
	}
}
