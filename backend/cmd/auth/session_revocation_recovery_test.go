package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestSessionRevocationCommitRecoveryIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal("invalid test database URL")
	}
	name := cfg.ConnConfig.Database
	if name != "chatnet_it" && !(strings.HasPrefix(name, "test_") && len(name) > len("test_")) {
		t.Fatal("disposable database required")
	}
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() {
		if err := rdb.Close(); err != nil {
			t.Error(err)
		}
	})
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	exec := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, sql, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, sql string, args ...any) {
		t.Helper()
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(cleanup, sql, args...); err != nil {
				t.Error(err)
			}
		})
	}
	const secret = "revocation-recovery-fixture"
	s := &server{db: db, redis: rdb, jwtSecret: secret}
	var users [2]int64
	var names [2]string
	stamp := time.Now().UnixNano()
	for i := range users {
		names[i] = fmt.Sprintf("revoke_recovery_%d_%d", stamp, i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		cleanupSQL(t, "DELETE FROM users WHERE id=$1", users[i])
	}
	type device struct {
		userID                             int64
		sid, refresh, jwt, active, revoked string
	}
	var devices [4]device
	for i, actor := range []int{0, 0, 0, 1} {
		d := &devices[i]
		d.userID, d.sid = users[actor], uuid.NewString()
		d.refresh, err = randomURL(32)
		if err != nil {
			t.Fatal(err)
		}
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id,user_agent) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid,$4)", sessionHash(d.refresh), d.userID, d.sid, fmt.Sprintf("fixture device %d", i))
		d.jwt, err = authx.Sign(secret, d.userID, names[actor], names[actor], d.sid)
		if err != nil {
			t.Fatal(err)
		}
		d.active = fmt.Sprintf("chatnet:auth:session:active:%d:%s", d.userID, d.sid)
		d.revoked = fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", d.userID, d.sid)
		if n, err := rdb.Exists(ctx, d.active, d.revoked).Result(); err != nil || n != 0 {
			t.Fatal("fixture session cache already occupied", err)
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(cleanup, d.active, d.revoked).Err(); err != nil {
				t.Error(err)
			}
		})
	}
	guard := authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusNoContent)
	}))
	checkAccess := func(t *testing.T, index, status int) {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, "/fixture/protected", nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+devices[index].jwt)
		w := httptest.NewRecorder()
		guard.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("device %d HTTP%d want%d", index, w.Code, status)
		}
	}
	call := func(t *testing.T, h http.HandlerFunc, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(http.MethodPost, "/api/auth/sessions", strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = "203.0.113.17:43210"
		r.Header.Set("User-Agent", "Mozilla/5.0 (Windows NT 10.0) Chrome/123.0 Safari/537.36")
		w := httptest.NewRecorder()
		h(w, r)
		if w.Code != status || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("session response HTTP%d want%d or missing no-store", w.Code, status)
		}
		return w.Body.Bytes()
	}
	identity := func(index int) string {
		return fmt.Sprintf(`{"refreshToken":%q}`, devices[index].refresh)
	}
	for i := range devices {
		checkAccess(t, i, http.StatusNoContent)
	}
	var channels [2]<-chan *redis.Message
	for i, userID := range users {
		sub := rdb.Subscribe(ctx, authx.UserChannel(userID))
		defer sub.Close()
		if _, err = sub.Receive(ctx); err != nil {
			t.Fatal(err)
		}
		channels[i] = sub.Channel()
	}
	checkEvents := func(t *testing.T, want int) {
		t.Helper()
		for i, userID := range users {
			marker := fmt.Sprintf("revocation-recovery-%d-%d-%d", stamp, i, time.Now().UnixNano())
			deadline, stop := context.WithTimeout(ctx, 3*time.Second)
			if n, err := rdb.Publish(deadline, authx.UserChannel(userID), marker).Result(); err != nil || n < 1 {
				stop()
				t.Fatal("marker publish failed", err)
			}
			count := 0
		read:
			for {
				select {
				case event, ok := <-channels[i]:
					if !ok || event == nil {
						stop()
						t.Fatal("fixture channel closed")
					}
					if event.Payload == marker {
						break read
					}
					if event.Payload != authx.SessionRevocationSignal {
						stop()
						t.Fatal("unexpected session event")
					}
					count++
				case <-deadline.Done():
					stop()
					t.Fatal("fixture marker timeout")
				}
			}
			stop()
			expected := 0
			if i == 0 {
				expected = want
			}
			if count != expected {
				t.Fatalf("actor %d signals=%d want=%d", i, count, expected)
			}
		}
	}
	checkState := func(t *testing.T, revoked bool) {
		t.Helper()
		var auditA, auditB int
		if err := db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='other_session_revoked'),
 (SELECT count(*) FROM account_security_events WHERE user_id=$2 AND kind='other_session_revoked')`, users[0], users[1]).Scan(&auditA, &auditB); err != nil || auditB != 0 || (!revoked && auditA != 0) || (revoked && auditA != 1) {
			t.Fatal("revocation audit mismatch", auditA, auditB, err)
		}
		for i, d := range devices {
			wantActive := !revoked || (i != 1 && i != 2)
			var exists bool
			if err := db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid AND expires_at>NOW())", d.userID, d.sid).Scan(&exists); err != nil || exists != wantActive {
				t.Fatalf("device %d authoritative session mismatch err=%v", i, err)
			}
			status := http.StatusUnauthorized
			if wantActive {
				status = http.StatusNoContent
			}
			checkAccess(t, i, status)
			values, err := rdb.MGet(ctx, d.active, d.revoked).Result()
			if err != nil || len(values) != 2 {
				t.Fatal("cannot read session cache", err)
			}
			deadline, deadlineErr := strconv.ParseInt(fmt.Sprint(values[0]), 10, 64)
			now := time.Now().UnixMilli()
			if err != nil || wantActive && (deadlineErr != nil || deadline <= now || deadline > now+10000 || values[1] != nil) ||
				!wantActive && (values[0] != nil || values[1] != "1") {
				t.Fatalf("device %d cache mismatch err=%v", i, err)
			}
			if !wantActive {
				ttl, err := rdb.PTTL(ctx, d.revoked).Result()
				if err != nil || ttl <= 24*time.Hour || ttl > 25*time.Hour {
					t.Fatalf("device %d tombstone TTL mismatch", i)
				}
			}
		}
	}
	checkState(t, false)
	t.Run("deferred commit failure", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("revocation_recovery_%d", stamp)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture revocation commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON account_security_events DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d AND NEW.kind='other_session_revoked') EXECUTE FUNCTION %s()", ident, users[0], ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON account_security_events")
		call(t, s.revokeOtherSessions, identity(0), http.StatusServiceUnavailable)
		checkState(t, false)
		checkEvents(t, 0)
	})
	if t.Failed() {
		return
	}
	call(t, s.revokeOtherSessions, identity(0), http.StatusNoContent)
	checkState(t, true)
	checkEvents(t, 1)
	for _, i := range []int{1, 2} {
		call(t, s.listSessions, identity(i), http.StatusUnauthorized)
	}
	var list []managedSession
	if err = json.Unmarshal(call(t, s.listSessions, identity(0), http.StatusOK), &list); err != nil || len(list) != 1 || list[0].ID != devices[0].sid || !list[0].Current {
		t.Fatal("current session not retained", err)
	}
	call(t, s.revokeOtherSessions, identity(0), http.StatusNoContent)
	call(t, s.revokeSession, fmt.Sprintf(`{"refreshToken":%q,"sessionId":%q}`, devices[0].refresh, devices[3].sid), http.StatusNotFound)
	checkState(t, true)
	checkEvents(t, 0)
	t.Log("failed commit preserved all four sessions, no audit or signal; retry revoked two sessions once, current and other account stayed active")
}
