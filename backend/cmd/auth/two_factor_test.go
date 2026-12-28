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
	"slices"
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
	// Register only synthetic subjects before use and keep all real rate
	// counters intact until the complete scenario (including races) ends.
	type rateSubject struct {
		scope, subject string
		window         int64
	}
	rateBuckets := map[rateSubject]int64{}
	ownRate := func(scope, subject string, window time.Duration) {
		t.Helper()
		id := rateSubject{scope, subject, int64(window.Seconds())}
		if _, ok := rateBuckets[id]; ok {
			return
		}
		bucket := time.Now().Unix() / id.window
		key := fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, bucket, subject)
		if n, err := rdb.Exists(ctx, key).Result(); err != nil || n != 0 {
			t.Fatal("two-factor fixture rate keys occupied", err)
		}
		rateBuckets[id] = bucket
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		var keys []string
		for id, start := range rateBuckets {
			for bucket := start; bucket <= time.Now().Unix()/id.window; bucket++ {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", id.scope, bucket, id.subject))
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
			t.Error("two-factor fixture rate keys remain", err)
		}
	}()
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
		ownRate("login-email", strings.ToLower(u.Email), 10*time.Minute)
		for _, scope := range []string{"2fa-account", "2fa-setup"} {
			ownRate(scope, fmt.Sprint(u.ID), 10*time.Minute)
		}
		return u, fmt.Sprintf(`{"email":%q,"password":"synthetic-pass"}`, u.Email)
	}
	// Use one fresh documentation-range client IP per integration run,
	// instead of sharing the default httptest address rate bucket.
	stamp := uint64(time.Now().UnixNano())
	fixtureIP := fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", (stamp>>48)&0xffff, (stamp>>32)&0xffff, (stamp>>16)&0xffff, stamp&0xffff)
	rateIP := clientIP(&http.Request{RemoteAddr: fixtureIP}, nil)
	for _, scope := range []string{"login-ip", "2fa-manage-ip", "2fa-verify-ip", "signup-verify-ip"} {
		ownRate(scope, rateIP, 10*time.Minute)
	}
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
		if v.Ticket != "" {
			ownRate("2fa-ticket", twoFactorHash("ticket", v.Ticket), twoFactorTTL)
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
	ownRate("signup-verify-token", emailTicket, 10*time.Minute)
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
	// A separate account keeps the rollback checks within the real account limiter.
	t.Run("commit failures preserve credentials and tickets", func(t *testing.T) {
		faultUser, body := create()
		access := decode(req("POST", loginPath, body, "", 200)).Token
		setup := decode(req("POST", base+"/setup", "{}", access, 200))
		secret, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(setup.Encoded)
		if err != nil {
			t.Fatal(err)
		}
		exec := func(sql string) {
			t.Helper()
			if _, err := db.Exec(ctx, sql); err != nil {
				t.Fatal(err)
			}
		}
		snapshot := func() string {
			t.Helper()
			var state string
			if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
				'factor',(SELECT to_jsonb(f) FROM user_two_factor f WHERE user_id=$1),
				'tickets',(SELECT COALESCE(jsonb_agg(to_jsonb(t) ORDER BY token_hash),'[]') FROM two_factor_login_tickets t WHERE user_id=$1),
				'sessions',(SELECT COALESCE(jsonb_agg(to_jsonb(s) ORDER BY token_hash),'[]') FROM auth_sessions s WHERE user_id=$1),
				'events',(SELECT COALESCE(jsonb_agg(to_jsonb(e) ORDER BY id),'[]') FROM account_security_events e WHERE user_id=$1))::text`, faultUser.ID).Scan(&state); err != nil {
				t.Fatal(err)
			}
			return state
		}
		fault := func(table, operation, predicate string, attempt func() *httptest.ResponseRecorder) {
			t.Helper()
			before := snapshot()
			name := fmt.Sprintf("two_factor_commit_fixture_%d", faultUser.ID)
			exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture commit failure'; END $$")
			defer exec("DROP FUNCTION " + name + "()")
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON %s DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s) EXECUTE FUNCTION %s()", name, operation, table, predicate, name))
			defer exec("DROP TRIGGER " + name + " ON " + table)
			failed := attempt()
			v := decode(failed)
			if failed.Header().Get("Cache-Control") != "no-store" || v.Token != "" || v.Refresh != "" || v.Ticket != "" || v.Encoded != "" || len(v.Recovery) != 0 {
				t.Fatal("failed two-factor operation exposed credentials")
			}
			if snapshot() != before {
				t.Fatal("failed two-factor operation changed durable state")
			}
		}
		manage := func(path, code string, status int) *httptest.ResponseRecorder {
			return req("POST", base+path, fmt.Sprintf(`{"code":%q}`, code), access, status)
		}
		// Enable must roll back the TOTP consumption and security event together.
		predicate := fmt.Sprintf("NEW.user_id=%d", faultUser.ID)
		totp := totpCode(secret, time.Now().Unix()/30, 6)
		fault("account_security_events", "INSERT", predicate+" AND NEW.kind='two_factor_enabled'", func() *httptest.ResponseRecorder {
			return manage("/enable", totp, 503)
		})
		if state := decode(req("GET", base, "", access, 200)); state.Enabled || state.Remaining != 0 {
			t.Fatal("failed enable visible to client")
		}
		enabled := decode(manage("/enable", totp, 200))
		if !enabled.Enabled || len(enabled.Recovery) != 10 {
			t.Fatal("enable retry did not return recovery credentials")
		}
		// Rotation consumes the old proof and replaces the list atomically.
		fault("user_two_factor", "UPDATE", predicate, func() *httptest.ResponseRecorder {
			return manage("/recovery-codes", enabled.Recovery[0], 503)
		})
		if state := decode(req("GET", base, "", access, 200)); !state.Enabled || state.Remaining != 10 {
			t.Fatal("failed recovery rotation changed count")
		}
		rotated := decode(manage("/recovery-codes", enabled.Recovery[0], 200))
		if len(rotated.Recovery) != 10 {
			t.Fatal("rotation retry did not return new codes")
		}
		loginTicket := func() string {
			t.Helper()
			v := decode(req("POST", loginPath, body, "", 200))
			if !v.Required || v.Token != "" || v.Refresh != "" || v.Ticket == "" {
				t.Fatal("two-factor login gate failed")
			}
			return v.Ticket
		}
		ticket := loginTicket()
		req("POST", base+"/verify", verifyBody(ticket, enabled.Recovery[1]), "", 401)
		sessions := countSessions(faultUser.ID)
		// A failed session commit must leave the same recovery code and ticket usable.
		fault("auth_sessions", "INSERT", predicate, func() *httptest.ResponseRecorder {
			return req("POST", base+"/verify", verifyBody(ticket, rotated.Recovery[0]), "", 503)
		})
		if countSessions(faultUser.ID) != sessions {
			t.Fatal("failed verification issued a session")
		}
		v := decode(req("POST", base+"/verify", verifyBody(ticket, rotated.Recovery[0]), "", 200))
		if v.Token == "" || v.Refresh == "" || countSessions(faultUser.ID) != sessions+1 {
			t.Fatal("verification retry did not issue exactly one session")
		}
		req("POST", base+"/verify", verifyBody(ticket, rotated.Recovery[0]), "", 410)
		if state := decode(req("GET", base, "", access, 200)); state.Remaining != 9 {
			t.Fatal("verification retry did not consume exactly one recovery credential")
		}
		pending := loginTicket()
		// Disable must preserve all tickets, consumed-proof state and history on fault.
		fault("account_security_events", "INSERT", predicate+" AND NEW.kind='two_factor_disabled'", func() *httptest.ResponseRecorder {
			return manage("/disable", rotated.Recovery[1], 503)
		})
		if state := decode(req("GET", base, "", access, 200)); !state.Enabled || state.Remaining != 9 {
			t.Fatal("failed disable changed two-factor state")
		}
		disabled := decode(manage("/disable", rotated.Recovery[1], 200))
		if disabled.Enabled || disabled.Remaining != 0 || len(disabled.Recovery) != 0 {
			t.Fatal("disable retry did not clear two-factor credentials")
		}
		req("POST", base+"/verify", verifyBody(pending, rotated.Recovery[2]), "", 410)
		var factors, tickets, enabledEvents, disabledEvents int
		if err := db.QueryRow(ctx, `SELECT
			(SELECT count(*) FROM user_two_factor WHERE user_id=$1),
			(SELECT count(*) FROM two_factor_login_tickets WHERE user_id=$1),
			(SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='two_factor_enabled'),
			(SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='two_factor_disabled')`, faultUser.ID).Scan(&factors, &tickets, &enabledEvents, &disabledEvents); err != nil ||
			factors != 0 || tickets != 0 || enabledEvents != 1 || disabledEvents != 1 {
			t.Fatal("disable retry did not remove tickets and record actions exactly once", err)
		}
		if v := decode(req("POST", loginPath, body, "", 200)); v.Required || v.Token == "" || v.Refresh == "" {
			t.Fatal("ordinary login not restored")
		}
	})
	t.Run("recovery credentials cannot cross account tickets", func(t *testing.T) {
		// Separate actors and IP keep this case independent of the rate-limit
		// exhaustion checks above, without relaxing any real limiter.
		stamp := uint64(time.Now().UnixNano())
		fixtureIP = fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", stamp>>48, stamp>>32&65535, stamp>>16&65535, stamp&65535)
		ip := clientIP(&http.Request{RemoteAddr: fixtureIP}, nil)
		for _, scope := range []string{"login-ip", "2fa-manage-ip", "2fa-verify-ip"} {
			ownRate(scope, ip, 10*time.Minute)
		}
		type actor struct {
			id             int64
			access, ticket string
			codes, hashes  []string
			step           int64
			sessions       int
		}
		var pair [2]actor
		state := func(id int64) ([]string, int64) {
			t.Helper()
			var hashes []string
			var step int64
			if err := db.QueryRow(ctx, "SELECT recovery_hashes,last_totp_step FROM user_two_factor WHERE user_id=$1 AND enabled", id).Scan(&hashes, &step); err != nil {
				t.Fatal("cannot read enabled factor", err)
			}
			return hashes, step
		}
		for i := range pair {
			u, body := create()
			a := &pair[i]
			a.id = u.ID
			a.access = decode(req("POST", loginPath, body, "", 200)).Token
			setup := decode(req("POST", base+"/setup", "{}", a.access, 200))
			secret, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(setup.Encoded)
			if err != nil {
				t.Fatal("invalid setup secret")
			}
			enabled := decode(req("POST", base+"/enable", fmt.Sprintf(`{"code":%q}`, totpCode(secret, time.Now().Unix()/30, 6)), a.access, 200))
			if !enabled.Enabled || len(enabled.Recovery) != 10 {
				t.Fatal("recovery setup failed")
			}
			a.codes = enabled.Recovery
			a.hashes, a.step = state(a.id)
			if len(a.hashes) != 10 || a.hashes[0] != twoFactorHash("recovery", a.codes[0]) {
				t.Fatal("recovery state mismatch")
			}
			a.sessions = countSessions(a.id)
			login := decode(req("POST", loginPath, body, "", 200))
			if !login.Required || login.Token != "" || login.Refresh != "" || login.Ticket == "" || countSessions(a.id) != a.sessions {
				t.Fatal("first factor issued an unexpected session")
			}
			a.ticket = login.Ticket
		}
		for _, hash := range pair[0].hashes {
			if slices.Contains(pair[1].hashes, hash) {
				t.Fatal("synthetic recovery credentials overlap")
			}
		}
		check := func(a actor, consumed bool) {
			t.Helper()
			hashes, step := state(a.id)
			want, sessions := a.hashes, a.sessions
			if consumed {
				want, sessions = a.hashes[1:], sessions+1
			}
			if !slices.Equal(want, hashes) || step != a.step || countSessions(a.id) != sessions {
				t.Fatal("factor or session state changed for wrong account")
			}
		}
		for i, a := range pair {
			other := pair[1-i]
			w := req("POST", base+"/verify", verifyBody(a.ticket, other.codes[0]), "", 401)
			denied := decode(w)
			if w.Header().Get("Cache-Control") != "no-store" || denied.Token != "" || denied.Refresh != "" || denied.Ticket != "" || len(denied.Recovery) != 0 || strings.Contains(w.Body.String(), other.codes[0]) {
				t.Fatal("denial exposed credentials")
			}
			var attempts int
			if err := db.QueryRow(ctx, "SELECT attempts FROM two_factor_login_tickets WHERE token_hash=$1 AND user_id=$2", twoFactorHash("ticket", a.ticket), a.id).Scan(&attempts); err != nil || attempts != 1 {
				t.Fatal("foreign proof did not count against its ticket")
			}
			check(a, false)
			check(other, false)
		}
		for _, a := range pair {
			var failures int
			if err := db.QueryRow(ctx, "SELECT COALESCE(sum(attempts),0) FROM account_security_events WHERE user_id=$1 AND kind='login_failed'", a.id).Scan(&failures); err != nil || failures != 1 {
				t.Fatal("failure audit attributed to wrong account")
			}
		}
		for i, a := range pair {
			granted := decode(req("POST", base+"/verify", verifyBody(a.ticket, a.codes[0]), "", 200))
			claims, err := authx.Parse(s.jwtSecret, granted.Token)
			if err != nil || claims.UserID != a.id || claims.SessionID == "" || granted.Refresh == "" {
				t.Fatal("session issued for wrong account")
			}
			var sessions int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM auth_sessions WHERE user_id=$1 AND session_id=$2::uuid", a.id, claims.SessionID).Scan(&sessions); err != nil || sessions != 1 {
				t.Fatal("issued session not bound to its account")
			}
			req("POST", base+"/verify", verifyBody(a.ticket, a.codes[0]), "", 410)
			check(a, true)
			check(pair[1-i], i == 1)
		}
	})
}
