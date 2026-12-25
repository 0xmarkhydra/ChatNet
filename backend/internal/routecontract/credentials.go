package routecontract

import (
	"context"
	"os"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// BadBearers returns tokens a session route must refuse without touching the
// database: not a JWT, signed with another secret, and expired.
func BadBearers(t testing.TB, secret string) []Bearer {
	t.Helper()
	wrong, err := authx.Sign(secret+"-other", 1, "contract", "contract", "00000000-0000-0000-0000-000000000001")
	if err != nil {
		t.Fatal(err)
	}
	past := time.Now().Add(-2 * time.Hour)
	expired, err := jwt.NewWithClaims(jwt.SigningMethodHS256, authx.Claims{
		UserID:    1,
		Username:  "contract",
		SessionID: "00000000-0000-0000-0000-000000000001",
		RegisteredClaims: jwt.RegisteredClaims{
			Subject:   "1",
			IssuedAt:  jwt.NewNumericDate(past.Add(-time.Hour)),
			ExpiresAt: jwt.NewNumericDate(past),
		},
	}).SignedString([]byte(secret))
	if err != nil {
		t.Fatal(err)
	}
	return []Bearer{{Name: "malformed", Value: "not-a-jwt"}, {Name: "wrong-secret", Value: wrong}, {Name: "expired", Value: expired}}
}

// OrphanBearer is correctly signed and unexpired but names a session that
// does not exist, like a token whose session was revoked.
func OrphanBearer(t testing.TB, secret string) Bearer {
	t.Helper()
	token, err := authx.Sign(secret, 1, "contract", "contract", "00000000-0000-0000-0000-00000000dead")
	if err != nil {
		t.Fatal(err)
	}
	return Bearer{Name: "revoked-session", Value: token}
}

// Integration opens the disposable test database and Redis named by
// CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR, or skips the test.
func Integration(t testing.TB) (*pgxpool.Pool, *redis.Client) {
	t.Helper()
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("disposable PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { _ = rdb.Close() })
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	return db, rdb
}
