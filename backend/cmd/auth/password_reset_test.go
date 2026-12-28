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
	"regexp"
	"strings"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestPasswordResetPurposeIsolation(t *testing.T) {
	s := &server{otpPepper: "fixture"}
	token, code := strings.Repeat("a", 43), "123456"
	if resetPendingKey(token) == signupPendingKey(token) || resetPendingKey(token) == passwordPendingKey(1, token) || s.resetCodeHash(token, code) == s.passwordCodeHash(token, code) || s.resetCodeHash(token, code) == s.otpHash(token, code) {
		t.Fatal("password reset proof not isolated")
	}
}

func TestPasswordResetIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 120*time.Second)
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
	var ownedKeys []string
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		if len(ownedKeys) > 0 {
			if err := rdb.Del(cleanup, ownedKeys...).Err(); err != nil {
				t.Error("clean owned auth fixture keys failed")
				return
			}
			if n, err := rdb.Exists(cleanup, ownedKeys...).Result(); err != nil || n != 0 {
				t.Error("owned auth fixture keys remain after cleanup")
			}
		}
	}()
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	codes := make(chan string, 16)
	var notices atomic.Int32
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var b struct{ Text string }
		if json.NewDecoder(r.Body).Decode(&b) != nil {
			w.WriteHeader(400)
			return
		}
		if code := regexp.MustCompile(`[0-9]{6}`).FindString(b.Text); code != "" {
			codes <- code
		} else {
			notices.Add(1)
		}
		w.WriteHeader(200)
	}))
	defer mail.Close()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "fixture-test", otpPepper: "fixture-pepper", totpKey: bytes.Repeat([]byte{7}, 32), resendKey: "fixture", emailFrom: "test@example.invalid", resendBase: mail.URL}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/auth/password/forgot", s.forgotPassword)
	mux.HandleFunc("POST /api/auth/password/reset", s.resetPassword)
	mux.HandleFunc("POST /api/auth/login", s.login)
	mux.HandleFunc("POST /api/auth/refresh", s.refresh)
	mux.HandleFunc("POST /api/auth/2fa/verify", s.twoFactorVerify)
	for path, h := range map[string]http.HandlerFunc{"GET /api/auth/password": s.getPasswordStatus, "POST /api/auth/2fa/setup": s.twoFactorSetup, "POST /api/auth/2fa/enable": s.twoFactorEnable} {
		mux.Handle(path, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
	create := func() user {
		t.Helper()
		n := fmt.Sprintf("reset_fixture_%d", time.Now().UnixNano())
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
	type reply struct {
		Token    string   `json:"token"`
		Refresh  string   `json:"refreshToken"`
		Expires  int      `json:"expiresInSeconds"`
		Ticket   string   `json:"ticket"`
		Required bool     `json:"twoFactorRequired"`
		Encoded  string   `json:"secret"`
		Recovery []string `json:"recoveryCodes"`
		OK       bool     `json:"ok"`
	}
	stampIP := uint64(time.Now().UnixNano())
	ip := fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", stampIP>>48, stampIP>>32&65535, stampIP>>16&65535, stampIP&65535)
	// Keep rate subjects scoped to fixture IPs and email hashes; don't reset
	// counters while exercising the actual rate limits.
	rateSubjects := map[[2]string]int64{}
	rateWindow := func(scope string) int64 {
		if scope == "2fa-ticket" {
			return int64(twoFactorTTL.Seconds())
		}
		return 600
	}
	ownRateSubject := func(scope, subject string) {
		t.Helper()
		pair := [2]string{scope, subject}
		if _, ok := rateSubjects[pair]; ok {
			return
		}
		bucket := time.Now().Unix() / rateWindow(scope)
		key := fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, bucket, subject)
		if n, err := rdb.Exists(ctx, key).Result(); err != nil || n != 0 {
			t.Fatal("password reset fixture rate key occupied", err)
		}
		rateSubjects[pair] = bucket
	}
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		var keys []string
		for pair, start := range rateSubjects {
			for bucket := start; bucket <= time.Now().Unix()/rateWindow(pair[0]); bucket++ {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", pair[0], bucket, pair[1]))
			}
		}
		if len(keys) == 0 {
			return
		}
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error(err)
			return
		}
		if n, err := rdb.Exists(cleanup, keys...).Result(); err != nil || n != 0 {
			t.Error("fixture reset rate keys remain", err)
		}
	}()
	request := func(method, path, body, access string) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		r.RemoteAddr = ip
		if path == "/api/auth/password/forgot" {
			var input struct{ Email string }
			if err := json.Unmarshal([]byte(body), &input); err != nil {
				t.Fatal(err)
			}
			subject := twoFactorHash("password-reset-email", strings.ToLower(strings.TrimSpace(input.Email)))
			ownRateSubject("password-forgot-email", subject)
			ownRateSubject("password-reset-email", subject)
			ownRateSubject("password-forgot-ip", clientIP(r, nil))
		} else if path == "/api/auth/password/reset" {
			ownRateSubject("password-reset-ip", clientIP(r, nil))
		}
		if access != "" {
			r.Header.Set("Authorization", "Bearer "+access)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		// Track every issued reset challenge, including decoys and a successful
		// request immediately before a rate-limit bucket changes.
		if path == "/api/auth/password/forgot" && w.Code == http.StatusOK {
			var issued reply
			if err := json.Unmarshal(w.Body.Bytes(), &issued); err != nil || len(issued.Token) != 43 || !tokenRE.MatchString(issued.Token) {
				t.Fatal("invalid fixture reset token")
			}
			key := resetPendingKey(issued.Token)
			ownedKeys = append(ownedKeys, key, key+":attempts")
		}
		return w
	}
	req := func(method, path, body, access string, want int) reply {
		t.Helper()
		w := request(method, path, body, access)
		if w.Code != want {
			t.Fatalf("%s %s status=%d want=%d", method, path, w.Code, want)
		}
		if want >= 400 {
			return reply{}
		}
		var v reply
		if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	base := "/api/auth/password"
	forgot := func(email string) reply {
		t.Helper()
		v := req("POST", base+"/forgot", fmt.Sprintf(`{"email":%q}`, email), "", 200)
		if len(v.Token) != 43 || v.Expires != 600 {
			t.Fatal("invalid forgot response")
		}
		return v
	}
	get := func(email string) (string, string) {
		t.Helper()
		v := forgot(email)
		select {
		case code := <-codes:
			return v.Token, code
		case <-time.After(2 * time.Second):
			t.Fatal("fixture email not sent")
		}
		return "", ""
	}
	reset := func(token, code, password, factor string, want int) reply {
		t.Helper()
		return req("POST", base+"/reset", fmt.Sprintf(`{"token":%q,"code":%q,"newPassword":%q,"twoFactorCode":%q}`, token, code, password, factor), "", want)
	}
	login := func(u user, password string, want int) reply {
		t.Helper()
		ownRateSubject("login-email", strings.ToLower(u.Email))
		ownRateSubject("login-ip", clientIP(&http.Request{RemoteAddr: ip}, nil))
		v := req("POST", "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":%q}`, u.Email, password), "", want)
		if v.Token != "" {
			claims, err := authx.Parse(s.jwtSecret, v.Token)
			if err != nil || claims.UserID != u.ID || claims.SessionID == "" {
				t.Fatal("invalid reset fixture session")
			}
			for _, state := range []string{"active", "revoked"} {
				ownedKeys = append(ownedKeys, fmt.Sprintf("chatnet:auth:session:%s:%d:%s", state, u.ID, claims.SessionID))
			}
		}
		return v
	}

	unknown := fmt.Sprintf("missing_%d@example.invalid", time.Now().UnixNano())
	v := forgot(unknown)
	select {
	case <-codes:
		t.Fatal("mail sent to nonexistent account")
	case <-time.After(150 * time.Millisecond):
	}
	reset(v.Token, "123456", "new-password", "", 401)
	u := create()
	first, second := login(u, "old-password", 200), login(u, "old-password", 200)
	req("GET", base, "", first.Token, 200)
	req("GET", base, "", second.Token, 200)
	token, code := get(u.Email)
	wrong := "000000"
	if code == wrong {
		wrong = "111111"
	}
	for range maxOTPAttempts {
		reset(token, wrong, "new-password", "", 401)
	}
	reset(token, code, "new-password", "", 401)
	token, code = get(u.Email)
	if err := rdb.PExpire(ctx, resetPendingKey(token), time.Millisecond).Err(); err != nil {
		t.Fatal(err)
	}
	time.Sleep(15 * time.Millisecond)
	reset(token, code, "new-password", "", 401)
	token, code = get(u.Email)
	if v := reset(token, code, "new-password", "", 200); !v.OK || v.Token != "" || v.Refresh != "" {
		t.Fatal("reset minted session or no success")
	}
	reset(token, code, "another-password", "", 401)
	req("GET", base, "", first.Token, 401)
	req("GET", base, "", second.Token, 401)
	req("POST", "/api/auth/refresh", fmt.Sprintf(`{"refreshToken":%q}`, first.Refresh), "", 401)
	login(u, "old-password", 401)
	login(u, "new-password", 200)
	if notices.Load() != 1 {
		t.Fatal("missing reset notification")
	}

	m := create()
	ownRateSubject("2fa-setup", fmt.Sprint(m.ID))
	ownRateSubject("2fa-account", fmt.Sprint(m.ID))
	ownRateSubject("2fa-manage-ip", clientIP(&http.Request{RemoteAddr: ip}, nil))
	ownRateSubject("2fa-verify-ip", clientIP(&http.Request{RemoteAddr: ip}, nil))
	initial := login(m, "old-password", 200)
	setup := req("POST", "/api/auth/2fa/setup", "{}", initial.Token, 200)
	plain, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(setup.Encoded)
	if err != nil {
		t.Fatal(err)
	}
	enable := req("POST", "/api/auth/2fa/enable", fmt.Sprintf(`{"code":%q}`, totpCode(plain, time.Now().Unix()/30, 6)), initial.Token, 200)
	if len(enable.Recovery) != 10 {
		t.Fatal("recovery codes missing")
	}
	ticket := login(m, "old-password", 200)
	if !ticket.Required || ticket.Ticket == "" {
		t.Fatal("expected pending two-factor session")
	}
	ownRateSubject("2fa-ticket", twoFactorHash("ticket", ticket.Ticket))
	token, code = get(m.Email)
	reset(token, code, "new-mfa-password", "", 401)
	reset(token, code, "new-mfa-password", "wrong", 401)
	reset(token, code, "new-mfa-password", enable.Recovery[0], 200)
	req("GET", base, "", initial.Token, 401)
	req("POST", "/api/auth/2fa/verify", fmt.Sprintf(`{"ticket":%q,"code":%q}`, ticket.Ticket, enable.Recovery[1]), "", 410)
	var pending int
	if err = db.QueryRow(ctx, "SELECT count(*) FROM two_factor_login_tickets WHERE user_id=$1", m.ID).Scan(&pending); err != nil || pending != 0 {
		t.Fatal("old 2FA tickets not revoked")
	}
	// A TOTP can also complete recovery, without reusing the setup step.
	token, code = get(m.Email)
	var last int64
	if err = db.QueryRow(ctx, "SELECT last_totp_step FROM user_two_factor WHERE user_id=$1", m.ID).Scan(&last); err != nil {
		t.Fatal(err)
	}
	step := max(time.Now().Unix()/30, last+1)
	reset(token, code, "second-mfa-password", totpCode(plain, step, 6), 200)
	if v := login(m, "second-mfa-password", 200); !v.Required || v.Token != "" {
		t.Fatal("2FA disabled by reset")
	}

	// Exercise both real fixed-window limits with fresh subjects. If a
	// burst straddles a ten-minute boundary, repeat it in a fresh bucket.
	checkRateBurst := func(limit int, distinctEmails bool) {
		t.Helper()
		for attempt := 0; attempt < 3; attempt++ {
			stamp := time.Now().UnixNano()
			ip = fmt.Sprintf("[2001:db8:1:%x:%x:%x:%x:1]:1234", uint64(stamp)>>48, uint64(stamp)>>32&65535, uint64(stamp)>>16&65535, uint64(stamp)&65535)
			bucket := time.Now().Unix() / 600
			complete := true
			for i := 0; i <= limit; i++ {
				emailIndex := 0
				if distinctEmails {
					emailIndex = i
				}
				email := fmt.Sprintf("unknown_rate_%d_%d@example.invalid", stamp, emailIndex)
				w := request("POST", base+"/forgot", fmt.Sprintf(`{"email":%q}`, email), "")
				if time.Now().Unix()/600 != bucket {
					complete = false
					break
				}
				want := 200
				if i == limit {
					want = 429
				}
				if w.Code != want {
					t.Fatalf("forgot rate burst distinct=%t request=%d status=%d want=%d", distinctEmails, i, w.Code, want)
				}
				if want == 200 {
					var v reply
					if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil || len(v.Token) != 43 || v.Expires != 600 {
						t.Fatal("invalid forgot response in rate burst")
					}
				}
			}
			if complete {
				return
			}
		}
		t.Fatal("could not verify rate limit within a single time bucket")
	}
	checkRateBurst(3, false)
	checkRateBurst(10, true)
	for _, token := range []string{first.Token, second.Token, initial.Token} {
		claims, err := authx.Parse(s.jwtSecret, token)
		if err != nil {
			t.Fatal("invalid revoked fixture session")
		}
		ttl, err := rdb.TTL(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", claims.UserID, claims.SessionID)).Result()
		if err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
			t.Fatal("revocation marker must outlive access token", err)
		}
	}
}
