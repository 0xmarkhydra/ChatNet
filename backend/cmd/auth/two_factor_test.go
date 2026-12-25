package main

import (
	"bytes"
	"context"
	"encoding/base32"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestRFC6238SHA1(t *testing.T) {
	fixture := []byte("12345678901234567890") // public RFC test vector
	for _, v := range []struct {
		unix int64
		want string
	}{
		{59, "94287082"}, {1111111109, "07081804"}, {1111111111, "14050471"}, {1234567890, "89005924"}, {2000000000, "69279037"}, {20000000000, "65353130"},
	} {
		if got := totpCode(fixture, v.unix/30, 8); got != v.want {
			t.Errorf("RFC time %d: %s want %s", v.unix, got, v.want)
		}
	}
	at := time.Unix(1234567890, 0)
	step := at.Unix() / 30
	code := totpCode(fixture, step, 6)
	if got, ok := matchingTOTPStep(fixture, code, at, step-1); !ok || got != step {
		t.Fatal("current code rejected")
	}
	if _, ok := matchingTOTPStep(fixture, code, at, step); ok {
		t.Fatal("replay allowed")
	}
	if _, ok := matchingTOTPStep(fixture, totpCode(fixture, step+3, 6), at, step); ok {
		t.Fatal("unexpected future window")
	}
}
func TestTwoFactorEncryptionAndRecovery(t *testing.T) {
	key := bytes.Repeat([]byte{7}, 32)
	plain, encoded, err := newTwoFactorSecret()
	if err != nil {
		t.Fatal(err)
	}
	if got, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(encoded); err != nil || !bytes.Equal(plain, got) {
		t.Fatal("invalid encoding")
	}
	cipher, err := encryptTwoFactorSecret(key, plain, 100)
	if err != nil || bytes.Contains(cipher, plain) {
		t.Fatal("secret not encrypted")
	}
	if got, err := decryptTwoFactorSecret(key, cipher, 100); err != nil || !bytes.Equal(got, plain) {
		t.Fatal("cannot decrypt")
	}
	if _, err := decryptTwoFactorSecret(key, cipher, 101); err == nil {
		t.Fatal("cipher not bound to user")
	}
	cipher[len(cipher)-1] ^= 1
	if _, err := decryptTwoFactorSecret(key, cipher, 100); err == nil {
		t.Fatal("tampering accepted")
	}
	if _, err := encryptTwoFactorSecret(nil, plain, 100); err == nil {
		t.Fatal("missing key allowed")
	}
	if parseTwoFactorKey("") != nil || parseTwoFactorKey("bad") != nil || !bytes.Equal(parseTwoFactorKey(base64.StdEncoding.EncodeToString(key)), key) {
		t.Fatal("key validation incorrect")
	}
	codes, hashes, err := newRecoveryCodes()
	if err != nil || len(codes) != 10 || len(hashes) != 10 {
		t.Fatal("recovery generation failed")
	}
	seen := map[string]bool{}
	for i, code := range codes {
		if seen[code] || hashes[i] == code || recoveryCodeIndex(hashes, code) != i {
			t.Fatal("invalid recovery generation")
		}
		seen[code] = true
	}
	remaining := append(append([]string{}, hashes[:3]...), hashes[4:]...)
	if recoveryCodeIndex(remaining, codes[3]) != -1 {
		t.Fatal("consumed recovery still valid")
	}
	if twoFactorHash("ticket", codes[0]) == hashes[0] {
		t.Fatal("hash purposes not separated")
	}
}
func TestTwoFactorIntegration(t *testing.T) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("requires isolated PostgreSQL and Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	for range 2 {
		if err := database.Migrate(ctx, db); err != nil {
			t.Fatal(err)
		}
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	if err := rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "synthetic-test", otpPepper: "synthetic-pepper"}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/auth/login", s.login)
	mux.HandleFunc("POST /api/auth/email/verify", s.registerVerify)
	mux.HandleFunc("POST /api/auth/2fa/verify", s.twoFactorVerify)
	for path, h := range map[string]http.HandlerFunc{
		"GET /api/auth/2fa": s.twoFactorStatus, "POST /api/auth/2fa/setup": s.twoFactorSetup, "POST /api/auth/2fa/enable": s.twoFactorEnable,
		"POST /api/auth/2fa/disable": s.twoFactorDisable, "POST /api/auth/2fa/recovery-codes": s.twoFactorRecovery,
	} {
		mux.Handle(path, authx.Middleware(s.jwtSecret, h))
	}
	var cleanupIDs []int64
	defer func() {
		for _, id := range cleanupIDs {
			db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		}
	}()
	create := func() (user, string) {
		t.Helper()
		n := fmt.Sprintf("totptest_%d", time.Now().UnixNano())
		var u user
		h, err := bcrypt.GenerateFromPassword([]byte("synthetic-pass"), bcrypt.MinCost)
		if err != nil {
			t.Fatal(err)
		}
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,$3,$2)
  RETURNING id,email,username,display_name,created_at`, n+"@example.invalid", n, string(h)).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt); err != nil {
			t.Fatal(err)
		}
		cleanupIDs = append(cleanupIDs, u.ID)
		return u, fmt.Sprintf(`{"email":%q,"password":"synthetic-pass"}`, u.Email)
	}
	// Use one fresh documentation-range client IP per integration run,
	// instead of sharing the default httptest address rate bucket.
	stamp := uint64(time.Now().UnixNano())
	fixtureIP := fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", (stamp>>48)&0xffff, (stamp>>32)&0xffff, (stamp>>16)&0xffff, stamp&0xffff)
	req := func(method, path, body, access string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.RemoteAddr = fixtureIP
		if access != "" {
			r.Header.Set("Authorization", "Bearer "+access)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s status %d want %d", method, path, w.Code, want)
		}
		return w
	}
	type reply struct {
		Token     string   `json:"token"`
		Ticket    string   `json:"ticket"`
		Refresh   string   `json:"refreshToken"`
		Required  bool     `json:"twoFactorRequired"`
		Expires   int      `json:"expiresInSeconds"`
		Enabled   bool     `json:"enabled"`
		Encoded   string   `json:"secret"`
		URL       string   `json:"otpauthUrl"`
		Recovery  []string `json:"recoveryCodes"`
		Remaining int      `json:"recoveryCodesRemaining"`
	}
	decode := func(w *httptest.ResponseRecorder) reply {
		t.Helper()
		var v reply
		if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil {
			t.Fatal(err)
		}
		return v
	}
	countSessions := func(id int64) int {
		t.Helper()
		var n int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE user_id=$1", id).Scan(&n); err != nil {
			t.Fatal(err)
		}
		return n
	}
	loginPath := "/api/auth/login"
	base := "/api/auth/2fa"
	u, first := create()
	initial := decode(req("POST", loginPath, first, "", 200))
	if initial.Token == "" || initial.Required {
		t.Fatal("ordinary login changed")
	}
	req("POST", base+"/setup", "{}", initial.Token, 503)
	s.totpKey = bytes.Repeat([]byte{7}, 32)
	setup := decode(req("POST", base+"/setup", "{}", initial.Token, 200))
	if setup.Encoded == "" || !strings.HasPrefix(setup.URL, "otpauth://totp/") {
		t.Fatal("setup response invalid")
	}
	plain, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(setup.Encoded)
	if err != nil {
		t.Fatal(err)
	}
	var blob []byte
	var enabled bool
	if err := db.QueryRow(ctx, "SELECT secret_encrypted,enabled FROM user_two_factor WHERE user_id=$1", u.ID).Scan(&blob, &enabled); err != nil || enabled || bytes.Contains(blob, plain) {
		t.Fatal("setup enabled or exposed plaintext")
	}
	if p := decode(req("POST", loginPath, first, "", 200)); p.Token == "" || p.Required {
		t.Fatal("pending setup blocked login")
	}
	before := countSessions(u.ID)
	code := totpCode(plain, time.Now().Unix()/30, 6)
	change := func(path, code string, want int) *httptest.ResponseRecorder {
		return req("POST", base+path, fmt.Sprintf(`{"code":%q}`, code), initial.Token, want)
	}
	enabledReply := decode(change("/enable", code, 200))
	if !enabledReply.Enabled || len(enabledReply.Recovery) != 10 {
		t.Fatal("enable did not return codes")
	}
	status := decode(req("GET", base, "", initial.Token, 200))
	if !status.Enabled || status.Remaining != 10 || len(status.Recovery) != 0 {
		t.Fatal("status leaked codes")
	}
	var hashes []string
	if err := db.QueryRow(ctx, "SELECT recovery_hashes FROM user_two_factor WHERE user_id=$1", u.ID).Scan(&hashes); err != nil || len(hashes) != 10 {
		t.Fatal("recovery hashes missing")
	}
	for i, h := range hashes {
		if h == enabledReply.Recovery[i] || h != twoFactorHash("recovery", enabledReply.Recovery[i]) {
			t.Fatal("stored recovery credential not hashed")
		}
	}
	getTicket := func() string {
		t.Helper()
		v := decode(req("POST", loginPath, first, "", 200))
		if !v.Required || v.Token != "" || v.Refresh != "" || len(v.Ticket) != 43 || v.Expires != 300 {
			t.Fatal("first factor issued session or invalid ticket")
		}
		return v.Ticket
	}
	verifyBody := func(ticket, code string) string { return fmt.Sprintf(`{"ticket":%q,"code":%q}`, ticket, code) }
	ticket := getTicket()
	if countSessions(u.ID) != before {
		t.Fatal("password bypass")
	}
	// Existing-account email verification must pass through the same gate.
	emailTicket, err := randomURL(32)
	if err != nil {
		t.Fatal(err)
	}
	otp := "234567"
	if err := s.savePending(ctx, emailTicket, pendingSignup{EmailOnly: true, Email: u.Email, Username: u.Username, DisplayName: u.DisplayName, PasswordHash: "!", CodeHash: s.otpHash(emailTicket, otp)}, signupTTL); err != nil {
		t.Fatal(err)
	}
	emailReply := decode(req("POST", "/api/auth/email/verify", fmt.Sprintf(`{"token":%q,"code":%q}`, emailTicket, otp), "", 200))
	if !emailReply.Required || emailReply.Token != "" || emailReply.Refresh != "" || countSessions(u.ID) != before {
		t.Fatal("email bypass")
	}
	req("POST", base+"/verify", verifyBody(ticket, code), "", 401) // enable consumed TOTP
	var previous int64
	if err := db.QueryRow(ctx, "SELECT last_totp_step FROM user_two_factor WHERE user_id=$1", u.ID).Scan(&previous); err != nil {
		t.Fatal(err)
	}
	step := time.Now().Unix() / 30
	if step <= previous {
		step = previous + 1
	}
	fresh := totpCode(plain, step, 6)
	verified := decode(req("POST", base+"/verify", verifyBody(ticket, fresh), "", 200))
	if verified.Token == "" || verified.Refresh == "" {
		t.Fatal("verified login did not issue session")
	}
	req("POST", base+"/verify", verifyBody(ticket, fresh), "", 410)
	req("POST", base+"/verify", verifyBody(emailReply.Ticket, fresh), "", 401)
	// Two independent tickets racing the same recovery credential: exactly one succeeds.
	a, b := getTicket(), getTicket()
	results := make(chan int, 2)
	var wg sync.WaitGroup
	for _, token := range []string{a, b} {
		wg.Add(1)
		go func(token string) {
			defer wg.Done()
			w := httptest.NewRecorder()
			r := httptest.NewRequest("POST", base+"/verify", strings.NewReader(verifyBody(token, enabledReply.Recovery[0])))
			r.RemoteAddr = fixtureIP
			mux.ServeHTTP(w, r)
			results <- w.Code
		}(token)
	}
	wg.Wait()
	close(results)
	success, failed := 0, 0
	for status := range results {
		if status == 200 {
			success++
		} else if status == 401 {
			failed++
		}
	}
	if success != 1 || failed != 1 {
		t.Fatal("recovery code was not atomically consumed")
	}
	rotated := decode(change("/recovery-codes", enabledReply.Recovery[1], 200))
	if len(rotated.Recovery) != 10 {
		t.Fatal("rotation did not return new codes")
	}
	req("POST", base+"/verify", verifyBody(getTicket(), enabledReply.Recovery[2]), "", 401)
	expired := getTicket()
	if _, err := db.Exec(ctx, "UPDATE two_factor_login_tickets SET expires_at=NOW()-INTERVAL '1 second' WHERE token_hash=$1", twoFactorHash("ticket", expired)); err != nil {
		t.Fatal(err)
	}
	req("POST", base+"/verify", verifyBody(expired, rotated.Recovery[0]), "", 410)
	change("/disable", rotated.Recovery[1], 200)
	if v := decode(req("POST", loginPath, first, "", 200)); v.Token == "" || v.Required {
		t.Fatal("disable did not restore ordinary login")
	}
	// Separate account: five attempts per ticket, and account limit across tickets.
	v, body := create()
	access := decode(req("POST", loginPath, body, "", 200)).Token
	set := decode(req("POST", base+"/setup", "{}", access, 200))
	p, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(set.Encoded)
	if err != nil {
		t.Fatal(err)
	}
	req("POST", base+"/enable", fmt.Sprintf(`{"code":%q}`, totpCode(p, time.Now().Unix()/30, 6)), access, 200)
	t1 := decode(req("POST", loginPath, body, "", 200)).Ticket
	for range 5 {
		req("POST", base+"/verify", verifyBody(t1, "incorrect"), "", 401)
	}
	req("POST", base+"/verify", verifyBody(t1, "incorrect"), "", 429)
	t2 := decode(req("POST", loginPath, body, "", 200)).Ticket
	for range 4 {
		req("POST", base+"/verify", verifyBody(t2, "incorrect"), "", 401)
	}
	req("POST", base+"/verify", verifyBody(t2, "incorrect"), "", 429)
	var attempts int
	if err := db.QueryRow(ctx, "SELECT attempts FROM two_factor_login_tickets WHERE token_hash=$1 AND user_id=$2", twoFactorHash("ticket", t2), v.ID).Scan(&attempts); err != nil || attempts != 4 {
		t.Fatal("account limiter did not stop additional attempts")
	}
	for _, kind := range []string{"two_factor_enabled", "two_factor_disabled"} {
		var n int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind=$2", u.ID, kind).Scan(&n); err != nil || n != 1 {
			t.Fatal("2FA security event", kind, n, err)
		}
	}
	var failedAttempts int
	if err := db.QueryRow(ctx, "SELECT COALESCE(sum(attempts),0) FROM account_security_events WHERE user_id=$1 AND kind='login_failed'", v.ID).Scan(&failedAttempts); err != nil || failedAttempts != 9 {
		t.Fatal("failed second factors", failedAttempts, err)
	}
}
