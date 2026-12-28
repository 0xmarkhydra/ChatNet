package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"os"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestPasswordCommitRecoveryIntegration(t *testing.T) {
	testPasswordCommitRecoveryIntegration(t, false)
}

func TestPasswordResetCommitRecoveryIntegration(t *testing.T) {
	testPasswordCommitRecoveryIntegration(t, true)
}

func testPasswordCommitRecoveryIntegration(t *testing.T, resetFlow bool) {
	t.Helper()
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
	dbName := cfg.ConnConfig.Database
	if dbName != "chatnet_it" && !(strings.HasPrefix(dbName, "test_") && len(dbName) > len("test_")) {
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
	exec := func(t *testing.T, query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	cleanupSQL := func(t *testing.T, query string, args ...any) {
		t.Helper()
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if _, err := db.Exec(cleanup, query, args...); err != nil {
				t.Error(err)
			}
		})
	}
	const oldPassword, newPassword = "fixture-old-password", "fixture-new-password"
	oldHash, err := bcrypt.GenerateFromPassword([]byte(oldPassword), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	stamp := time.Now().UnixNano()
	name := fmt.Sprintf("pwd_recovery_%d", stamp)
	email := name + "@example.invalid"
	var uid int64
	if err = db.QueryRow(ctx, "INSERT INTO users(email,username,display_name,password_hash) VALUES($1,$2,$2,$3) RETURNING id", email, name, string(oldHash)).Scan(&uid); err != nil {
		t.Fatal(err)
	}
	cleanupSQL(t, "DELETE FROM users WHERE id=$1", uid)
	totpKey := bytes.Repeat([]byte{3}, 32)
	plain, _, err := newTwoFactorSecret()
	if err != nil {
		t.Fatal(err)
	}
	encrypted, err := encryptTwoFactorSecret(totpKey, plain, uid)
	if err != nil {
		t.Fatal(err)
	}
	codes, hashes, err := newRecoveryCodes()
	if err != nil {
		t.Fatal(err)
	}
	exec(t, "INSERT INTO user_two_factor(user_id,secret_encrypted,enabled,last_totp_step,recovery_hashes) VALUES($1,$2,true,-1,$3)", uid, encrypted, hashes)
	ticket, err := randomURL(32)
	if err != nil {
		t.Fatal(err)
	}
	ticketHash := twoFactorHash("ticket", ticket)
	exec(t, "INSERT INTO two_factor_login_tickets(token_hash,user_id,expires_at) VALUES($1,$2,NOW()+interval '5 minutes')", ticketHash, uid)

	const secret = "password-recovery-fixture"
	var sids, tokens, active, revoked [2]string
	for i := range sids {
		sids[i] = uuid.NewString()
		refresh, err := randomURL(32)
		if err != nil {
			t.Fatal(err)
		}
		exec(t, "INSERT INTO auth_sessions(token_hash,user_id,expires_at,session_id) VALUES($1,$2,NOW()+interval '1 hour',$3::uuid)", sessionHash(refresh), uid, sids[i])
		tokens[i], err = authx.Sign(secret, uid, name, name, sids[i])
		if err != nil {
			t.Fatal(err)
		}
		active[i] = fmt.Sprintf("chatnet:auth:session:active:%d:%s", uid, sids[i])
		revoked[i] = fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", uid, sids[i])
		if n, err := rdb.Exists(ctx, active[i], revoked[i]).Result(); err != nil || n != 0 {
			t.Fatal("fixture session keys already occupied", err)
		}
		a, b := active[i], revoked[i]
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(cleanup, a, b).Err(); err != nil {
				t.Error(err)
			}
		})
	}
	// Documentation address unique per fixture user; all rate-limit keys stay scoped.
	n := uint64(uid)
	ip := netip.MustParseAddr(fmt.Sprintf("2001:db8:%x:%x:%x:%x:0:1", n>>48, (n>>32)&0xffff, (n>>16)&0xffff, n&0xffff))
	patterns := []string{
		fmt.Sprintf("chatnet:rate:password-change-account:*:%d", uid),
		fmt.Sprintf("chatnet:rate:2fa-account:*:%d", uid),
		"chatnet:rate:password-change-ip:*:" + ip.String(),
	}
	if resetFlow {
		emailKey := twoFactorHash("password-reset-email", email)
		patterns = append(patterns,
			"chatnet:rate:password-forgot-email:*:"+emailKey,
			"chatnet:rate:password-forgot-ip:*:"+ip.String(),
			"chatnet:rate:password-reset-email:*:"+emailKey,
			"chatnet:rate:password-reset-ip:*:"+ip.String())
	}
	for _, pattern := range patterns {
		initial := rdb.Scan(ctx, 0, pattern, 100).Iterator()
		if initial.Next(ctx) || initial.Err() != nil {
			t.Fatal("fixture rate keys already occupied or unavailable")
		}
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			var keys []string
			it := rdb.Scan(cleanup, 0, pattern, 100).Iterator()
			for it.Next(cleanup) {
				keys = append(keys, it.Val())
			}
			if err := it.Err(); err != nil {
				t.Error(err)
				return
			}
			if len(keys) != 0 {
				if err := rdb.Del(cleanup, keys...).Err(); err != nil {
					t.Error(err)
				}
			}
		})
	}
	var notices atomic.Int32
	otpCodes := make(chan string, 3)
	otpPattern := regexp.MustCompile(`[0-9]{6}`)
	noticeSubject := "Mật khẩu ChatNet đã được đổi"
	if resetFlow {
		noticeSubject = "Mật khẩu ChatNet đã được đặt lại"
	}
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var b struct {
			To            []string
			Subject, Text string
		}
		if r.Method != http.MethodPost || r.URL.Path != "/emails" || json.NewDecoder(r.Body).Decode(&b) != nil ||
			len(b.To) != 1 || b.To[0] != email ||
			strings.Contains(b.Text, oldPassword) || strings.Contains(b.Text, newPassword) || strings.Contains(b.Text, codes[0]) {
			t.Error("unexpected fixture notification")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		if resetFlow && b.Subject == "Mã đặt lại mật khẩu ChatNet" {
			code := otpPattern.FindString(b.Text)
			if code == "" {
				t.Error("fixture verification code missing")
				w.WriteHeader(http.StatusBadRequest)
				return
			}
			select {
			case otpCodes <- code:
			default:
				t.Error("unexpected additional verification email")
				w.WriteHeader(http.StatusBadRequest)
				return
			}
		} else if b.Subject == noticeSubject {
			notices.Add(1)
		} else {
			t.Error("unexpected fixture mail subject")
			w.WriteHeader(http.StatusBadRequest)
			return
		}
		w.WriteHeader(http.StatusOK)
	}))
	defer mail.Close()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: secret, otpPepper: "synthetic-password-reset-recovery", totpKey: totpKey, resendKey: "fixture-mail-key", emailFrom: "test@example.invalid", resendBase: mail.URL}
	guard := authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) { w.WriteHeader(http.StatusNoContent) }))
	checkAccess := func(t *testing.T, i, want int) {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, "/fixture/protected", nil).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[i])
		w := httptest.NewRecorder()
		guard.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("device %d HTTP%d want%d", i, w.Code, want)
		}
	}
	route := authx.CachedSessionMiddleware(secret, db, rdb, http.HandlerFunc(s.putPassword))
	change := func(t *testing.T, old, next, code string, want int) {
		t.Helper()
		body := fmt.Sprintf(`{"currentPassword":%q,"newPassword":%q,"twoFactorCode":%q}`, old, next, code)
		req := httptest.NewRequest(http.MethodPut, "/api/auth/password", strings.NewReader(body)).WithContext(ctx)
		req.RemoteAddr = netip.AddrPortFrom(ip, 43210).String()
		req.Header.Set("Authorization", "Bearer "+tokens[0])
		w := httptest.NewRecorder()
		route.ServeHTTP(w, req)
		if w.Code != want || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("password change HTTP%d want%d", w.Code, want)
		}
	}
	type resetProof struct{ token, code string }
	resetRequest := func(t *testing.T, path, body string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(http.MethodPost, "/api/auth/password/"+path, strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = netip.AddrPortFrom(ip, 43210).String()
		w := httptest.NewRecorder()
		switch path {
		case "forgot":
			s.forgotPassword(w, r)
		case "reset":
			s.resetPassword(w, r)
		default:
			t.Fatal("unexpected fixture route")
		}
		if w.Code != want || w.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("password %s HTTP%d want%d", path, w.Code, want)
		}
		return w
	}
	newProof := func(t *testing.T) resetProof {
		t.Helper()
		w := resetRequest(t, "forgot", fmt.Sprintf(`{"email":%q}`, email), http.StatusOK)
		var result struct {
			Token   string `json:"token"`
			Expires int    `json:"expiresInSeconds"`
		}
		if json.Unmarshal(w.Body.Bytes(), &result) != nil || len(result.Token) != 43 || result.Expires != int(signupTTL.Seconds()) {
			t.Fatal("invalid reset proof response")
		}
		key := resetPendingKey(result.Token)
		t.Cleanup(func() {
			cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
			defer stop()
			if err := rdb.Del(cleanup, key, key+":attempts").Err(); err != nil {
				t.Error(err)
			}
		})
		select {
		case code := <-otpCodes:
			return resetProof{result.Token, code}
		case <-ctx.Done():
			t.Fatal("local verification mail timeout")
		case <-time.After(3 * time.Second):
			t.Fatal("local verification mail timeout")
		}
		return resetProof{}
	}
	reset := func(t *testing.T, p resetProof, next, factor string, want int) {
		t.Helper()
		w := resetRequest(t, "reset", fmt.Sprintf(`{"token":%q,"code":%q,"newPassword":%q,"twoFactorCode":%q}`, p.token, p.code, next, factor), want)
		if want == http.StatusOK {
			var body map[string]any
			if json.Unmarshal(w.Body.Bytes(), &body) != nil || len(body) != 1 || body["ok"] != true {
				t.Fatal("password reset minted unexpected session or response")
			}
		}
	}
	proofConsumed := func(t *testing.T, p resetProof) {
		t.Helper()
		key := resetPendingKey(p.token)
		if n, err := rdb.Exists(ctx, key, key+":attempts").Result(); err != nil || n != 0 {
			t.Fatal("reset proof was not consumed", err)
		}
	}
	sub := rdb.Subscribe(ctx, authx.UserChannel(uid))
	defer sub.Close()
	if _, err = sub.Receive(ctx); err != nil {
		t.Fatal(err)
	}
	events := sub.Channel()
	checkSignals := func(t *testing.T, want int) {
		t.Helper()
		marker := fmt.Sprintf("pwd-recovery-%d-%d", stamp, time.Now().UnixNano())
		deadline, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		if n, err := rdb.Publish(deadline, authx.UserChannel(uid), marker).Result(); err != nil || n < 1 {
			t.Fatal("marker publish failed", err)
		}
		count := 0
		for {
			select {
			case item, ok := <-events:
				if !ok || item == nil {
					t.Fatal("fixture channel closed")
				}
				if item.Payload == marker {
					if count != want {
						t.Fatalf("signals=%d want=%d", count, want)
					}
					return
				}
				if item.Payload != authx.SessionRevocationSignal {
					t.Fatal("unexpected session event")
				}
				count++
			case <-deadline.Done():
				t.Fatal("fixture marker timeout")
			}
		}
	}
	checkState := func(t *testing.T, changed bool) {
		t.Helper()
		var hash string
		var changedAt *time.Time
		var storedSecret []byte
		var enabled bool
		var lastStep int64
		var remaining []string
		var tickets, audit int
		if err := db.QueryRow(ctx, `SELECT u.password_hash,u.password_changed_at,f.secret_encrypted,f.enabled,f.last_totp_step,f.recovery_hashes,
 (SELECT count(*) FROM two_factor_login_tickets WHERE user_id=u.id AND token_hash=$2),
 (SELECT count(*) FROM account_security_events WHERE user_id=u.id AND kind='password_changed')
 FROM users u JOIN user_two_factor f ON f.user_id=u.id WHERE u.id=$1`, uid, ticketHash).Scan(&hash, &changedAt, &storedSecret, &enabled, &lastStep, &remaining, &tickets, &audit); err != nil || !enabled || lastStep != -1 || !bytes.Equal(storedSecret, encrypted) {
			t.Fatal("password or two-factor fixture query mismatch", err)
		}
		if !changed {
			if hash != string(oldHash) || changedAt != nil || !slices.Equal(remaining, hashes) || tickets != 1 || audit != 0 || notices.Load() != 0 {
				t.Fatal("rollback changed credential, recovery code, ticket, audit or email")
			}
		} else if bcrypt.CompareHashAndPassword([]byte(hash), []byte(newPassword)) != nil ||
			bcrypt.CompareHashAndPassword([]byte(hash), []byte(oldPassword)) == nil || changedAt == nil ||
			!slices.Equal(remaining, hashes[1:]) || tickets != 0 || audit != 1 || notices.Load() != 1 {
			t.Fatal("commit did not atomically replace password/recovery code/ticket/audit/email")
		}
		for i, sid := range sids {
			valid := !changed || (!resetFlow && i == 0)
			var exists bool
			if err := db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid)", uid, sid).Scan(&exists); err != nil || exists != valid {
				t.Fatal("authoritative session state mismatch", i, err)
			}
			want := http.StatusUnauthorized
			if valid {
				want = http.StatusNoContent
			}
			checkAccess(t, i, want)
			values, err := rdb.MGet(ctx, active[i], revoked[i]).Result()
			if err != nil || len(values) != 2 {
				t.Fatal("cannot read session cache", err)
			}
			deadline, deadlineErr := strconv.ParseInt(fmt.Sprint(values[0]), 10, 64)
			now := time.Now().UnixMilli()
			if err != nil || valid && (deadlineErr != nil || deadline <= now || deadline > now+10000 || values[1] != nil) || !valid && (values[0] != nil || values[1] != "1") {
				t.Fatal("session cache mismatch", i, err)
			}
		}
	}
	checkState(t, false)
	var failedProof resetProof
	if resetFlow {
		failedProof = newProof(t)
	}
	t.Run("deferred commit failure", func(t *testing.T) {
		ident := pgx.Identifier{fmt.Sprintf("pwd_recovery_%d", stamp)}.Sanitize()
		exec(t, "CREATE FUNCTION "+ident+"() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture password commit fault'; END $$")
		cleanupSQL(t, "DROP FUNCTION "+ident+"()")
		exec(t, fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON account_security_events DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.user_id=%d AND NEW.kind='password_changed') EXECUTE FUNCTION %s()", ident, uid, ident))
		cleanupSQL(t, "DROP TRIGGER "+ident+" ON account_security_events")
		if resetFlow {
			reset(t, failedProof, newPassword, codes[0], http.StatusServiceUnavailable)
			proofConsumed(t, failedProof)
		} else {
			change(t, oldPassword, newPassword, codes[0], http.StatusServiceUnavailable)
		}
		checkState(t, false)
		checkSignals(t, 0)
	})
	if t.Failed() {
		return
	}
	if resetFlow {
		// The Redis OTP is one-shot, even when the PostgreSQL commit fails.
		reset(t, failedProof, newPassword, codes[0], http.StatusUnauthorized)
		checkState(t, false)
		checkSignals(t, 0)
		fresh, stale := newProof(t), newProof(t)
		if fresh.token == failedProof.token || stale.token == fresh.token || stale.token == failedProof.token {
			t.Fatal("reset proof reused")
		}
		reset(t, fresh, newPassword, codes[0], http.StatusOK)
		proofConsumed(t, fresh)
		checkState(t, true)
		checkSignals(t, 1)
		reset(t, fresh, "fixture-third-password", codes[1], http.StatusUnauthorized)
		reset(t, stale, "fixture-third-password", codes[1], http.StatusUnauthorized)
		checkState(t, true)
		checkSignals(t, 0)
		t.Log("failed commit preserved password, recovery proof, tickets and sessions; fresh OTP reset revoked all sessions; prior-version proof rejected")
		return
	}
	change(t, oldPassword, newPassword, codes[0], http.StatusOK)
	checkState(t, true)
	checkSignals(t, 1)
	change(t, newPassword, "fixture-third-password", codes[0], http.StatusUnauthorized)
	change(t, oldPassword, "fixture-third-password", codes[1], http.StatusUnauthorized)
	checkState(t, true)
	checkSignals(t, 0)
	t.Log("failed commit preserved password, recovery code, pending ticket and both sessions; retry consumed one proof and notified once")
}
