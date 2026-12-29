package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"regexp"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

func TestAuthBodiesRejectExtraOrOversizedJSON(t *testing.T) {
	handlers := []struct {
		path    string
		handler func(http.ResponseWriter, *http.Request)
	}{
		{"/api/auth/email/start", (&server{}).registerStart},
		{"/api/auth/email/verify", (&server{}).registerVerify},
		{"/api/auth/email/resend", (&server{}).registerResend},
		{"/api/auth/login", (&server{}).login},
	}
	for _, item := range handlers {
		for _, raw := range []string{
			`{"email":"a@example.com","unknown":true}`,
			`{} {}`,
			`{"padding":"` + strings.Repeat("x", 5000) + `"}`,
		} {
			r := httptest.NewRequest(http.MethodPost, item.path, strings.NewReader(raw))
			w := httptest.NewRecorder()
			item.handler(w, r)
			if w.Code != http.StatusBadRequest {
				t.Fatalf("%s accepted unsafe JSON (%d): %s", item.path, w.Code, w.Body.String())
			}
		}
	}
}

func TestOTPConfigurationMissingDoesNotCreatePendingRequest(t *testing.T) {
	for _, path := range []string{"/api/auth/email/start", "/api/auth/register/start"} {
		s := &server{}
		request := httptest.NewRequest(http.MethodPost, path, strings.NewReader(`{"email":"test@example.com"}`))
		response := httptest.NewRecorder()
		s.registerStart(response, request)
		if response.Code != http.StatusServiceUnavailable {
			t.Fatalf("%s: got %d, want 503: %s", path, response.Code, response.Body.String())
		}
	}
}

func TestResendOTPConfigurationMissing(t *testing.T) {
	s := &server{}
	token := strings.Repeat("a", 40)
	request := httptest.NewRequest(http.MethodPost, "/api/auth/email/resend", strings.NewReader(fmt.Sprintf(`{"token":%q}`, token)))
	response := httptest.NewRecorder()
	s.registerResend(response, request)
	if response.Code != http.StatusServiceUnavailable {
		t.Fatalf("got %d, want 503: %s", response.Code, response.Body.String())
	}
}

func TestGeneratedUsername(t *testing.T) {
	seen := map[string]bool{}
	for i := 0; i < 100; i++ {
		name, err := newUsername()
		if err != nil || !regexp.MustCompile(`^user_[0-9a-f]{16}$`).MatchString(name) || !validUsername(name) || seen[name] {
			t.Fatalf("invalid or repeated generated username: %q, %v", name, err)
		}
		seen[name] = true
	}
}

func TestEmailOnlyRejectsInvalidEmail(t *testing.T) {
	for _, email := range []string{"", "invalid", "x@y", strings.Repeat("a", 250) + "@test.com"} {
		request := httptest.NewRequest(http.MethodPost, "/api/auth/email/start", strings.NewReader(fmt.Sprintf(`{"email":%q}`, email)))
		response := httptest.NewRecorder()
		(&server{}).registerStart(response, request)
		if response.Code != http.StatusBadRequest {
			t.Fatalf("invalid email accepted: %d", response.Code)
		}
	}
}

// Run against disposable services with CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR.
func TestEmailAuthIntegration(t *testing.T) {
	dbURL, redisAddr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dbURL == "" || redisAddr == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL and CHATNET_TEST_REDIS_ADDR for integration tests")
	}
	ctx := context.Background()
	db, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: redisAddr})
	t.Cleanup(func() { _ = rdb.Close() })
	codes := make(chan string, 10)
	var rejectMail atomic.Bool
	failedMail := make(chan struct{ key, code string }, 2)
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var body struct{ Text string }
		if err := json.NewDecoder(r.Body).Decode(&body); err != nil {
			t.Error(err)
		}
		code := regexp.MustCompile(`[0-9]{6}`).FindString(body.Text)
		if rejectMail.Load() {
			failedMail <- struct{ key, code string }{r.Header.Get("Idempotency-Key"), code}
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
		codes <- code
		w.WriteHeader(http.StatusOK)
	}))
	defer mail.Close()
	s := &server{db: db, redis: rdb, jwtSecret: "test-secret", otpPepper: "test-pepper",
		resendBase: mail.URL, resendKey: "test", emailFrom: "test@example.com"}
	call := func(handler http.HandlerFunc, path, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		w := httptest.NewRecorder()
		handler(w, httptest.NewRequest(http.MethodPost, path, strings.NewReader(body)))
		if w.Code != status {
			t.Fatalf("%s: got %d, want %d: %s", path, w.Code, status, w.Body.String())
		}
		return w
	}
	suffix, err := newUsername()
	if err != nil {
		t.Fatal(err)
	}
	email := suffix + "@example.com"
	defer db.Exec(ctx, "DELETE FROM users WHERE email=$1", email)
	start := func(email string) (string, string) {
		t.Helper()
		w := call(s.registerStart, "/api/auth/email/start", fmt.Sprintf(`{"email":%q}`, strings.ToUpper(email)), http.StatusAccepted)
		var result struct{ VerificationToken string }
		if err := json.Unmarshal(w.Body.Bytes(), &result); err != nil {
			t.Fatal(err)
		}
		t.Cleanup(func() { _ = s.clearPending(ctx, result.VerificationToken) })
		return result.VerificationToken, <-codes
	}
	verify := func(token, code string, status int) *httptest.ResponseRecorder {
		t.Helper()
		return call(s.registerVerify, "/api/auth/email/verify", fmt.Sprintf(`{"token":%q,"code":%q}`, token, code), status)
	}
	token, code := start(email)
	var count int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM users WHERE email=$1", email).Scan(&count); err != nil || count != 0 {
		t.Fatalf("account created before verification: %d, %v", count, err)
	}
	result := verify(token, code, http.StatusOK)
	var session struct {
		Token string
		User  user
	}
	if err := json.Unmarshal(result.Body.Bytes(), &session); err != nil {
		t.Fatal(err)
	}
	if session.User.Email != email || session.User.Username != session.User.DisplayName || !strings.HasPrefix(session.User.Username, "user_") {
		t.Fatalf("incorrect defaults: %+v", session.User)
	}
	if _, err := authx.Parse(s.jwtSecret, session.Token); err != nil {
		t.Fatal(err)
	}
	verify(token, code, http.StatusGone)
	call(s.login, "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":"!"}`, email), http.StatusUnauthorized)

	// Existing password accounts keep both identity and password when using OTP.
	hash, err := bcrypt.GenerateFromPassword([]byte("old-password"), bcrypt.MinCost)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "UPDATE users SET password_hash=$1,display_name='Old Name' WHERE email=$2", string(hash), email); err != nil {
		t.Fatal(err)
	}
	token, code = start(email)
	result = verify(token, code, http.StatusOK)
	var returning struct{ User user }
	if err := json.Unmarshal(result.Body.Bytes(), &returning); err != nil {
		t.Fatal(err)
	}
	if returning.User.ID != session.User.ID || returning.User.Username != session.User.Username || returning.User.DisplayName != "Old Name" {
		t.Fatal("OTP login changed existing identity")
	}
	call(s.login, "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":"old-password"}`, email), http.StatusOK)

	token, code = start(email)
	wrong := "000000"
	if code == wrong {
		wrong = "111111"
	}
	verify(token, wrong, http.StatusUnauthorized)
	call(s.registerResend, "/api/auth/email/resend", fmt.Sprintf(`{"token":%q}`, token), http.StatusOK)
	newCode := <-codes
	// Resend must preserve the failed-attempt budget.
	if attempts := rdb.Get(ctx, signupAttemptsKey(token)).Val(); attempts != "1" {
		t.Fatalf("resend reset attempts: %q", attempts)
	}
	wrong = "000000"
	if newCode == wrong {
		wrong = "111111"
	}
	for i := 0; i < 3; i++ {
		verify(token, wrong, http.StatusUnauthorized)
	}
	verify(token, wrong, http.StatusGone)
	verify(token, newCode, http.StatusGone)

	token, code = start(email)
	if err := rdb.PExpire(ctx, signupPendingKey(token), time.Millisecond).Err(); err != nil {
		t.Fatal(err)
	}
	time.Sleep(5 * time.Millisecond)
	verify(token, code, http.StatusGone)

	token, err = randomURL(32)
	if err != nil {
		t.Fatal(err)
	}
	code = "234567"
	if err := s.savePending(ctx, token, pendingSignup{CodeHash: s.otpHash(token, code)}, signupTTL); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = s.clearPending(ctx, token) })
	pending, _, ok, err := s.loadPending(ctx, token)
	if err != nil || !ok {
		t.Fatalf("pending missing: %v", err)
	}
	oldHash := pending.CodeHash
	nextCode := "123456"
	if nextCode == code {
		nextCode = "654321"
	}
	pending.CodeHash = s.otpHash(token, nextCode)
	if ok, err := s.replacePending(ctx, token, oldHash, pending); err != nil || !ok {
		t.Fatalf("replace failed: %v", err)
	}
	verify(token, code, http.StatusUnauthorized)
	var successes atomic.Int32
	var wg sync.WaitGroup
	for i := 0; i < 10; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, state, err := s.consumeOTP(ctx, token, nextCode)
			if err != nil {
				t.Error(err)
			}
			if state == -2 {
				successes.Add(1)
			}
		}()
	}
	wg.Wait()
	if successes.Load() != 1 {
		t.Fatalf("OTP consumed %d times", successes.Load())
	}
	if ok, err := s.replacePending(ctx, token, pending.CodeHash, pending); err != nil || ok {
		t.Fatalf("resend resurrected consumed OTP: %v", err)
	}
	// Both failure points consume the one-time OTP. Recovery requires a new
	// challenge, and must never create a duplicate identity or phantom session.
	exec := func(sql string) {
		t.Helper()
		if _, err := db.Exec(ctx, sql); err != nil {
			t.Fatal(err)
		}
	}
	noCredentials := func(w *httptest.ResponseRecorder) {
		t.Helper()
		var response map[string]any
		if json.Unmarshal(w.Body.Bytes(), &response) != nil || response["token"] != nil ||
			response["refreshToken"] != nil || response["ticket"] != nil || response["user"] != nil {
			t.Fatal("failed email verification exposed credentials")
		}
	}
	type verified struct {
		Token, RefreshToken string
		User                user
	}
	checkSuccess := func(w *httptest.ResponseRecorder, email string) verified {
		t.Helper()
		var v verified
		if err := json.Unmarshal(w.Body.Bytes(), &v); err != nil || v.Token == "" || v.RefreshToken == "" || v.User.Email != email {
			t.Fatal("fresh OTP did not grant a session")
		}
		claims, err := authx.Parse(s.jwtSecret, v.Token)
		if err != nil {
			t.Fatal(err)
		}
		if active, err := authx.SessionActive(ctx, db, claims); err != nil || !active {
			t.Fatal("fresh OTP session not active")
		}
		var accounts, sessions, events int
		if err := db.QueryRow(ctx, `SELECT
			(SELECT count(*) FROM users WHERE email=$1),
			(SELECT count(*) FROM auth_sessions WHERE user_id=$2),
			(SELECT count(*) FROM account_security_events WHERE user_id=$2 AND kind='login')`, email, v.User.ID).Scan(&accounts, &sessions, &events); err != nil ||
			accounts != 1 || sessions != 1 || events != 1 {
			t.Fatal("fresh OTP did not create exactly one account, session and login event")
		}
		return v
	}
	if !t.Run("account commit failure requires fresh OTP", func(t *testing.T) {
		address := suffix + "-account-fault@example.invalid"
		defer db.Exec(ctx, "DELETE FROM users WHERE email=$1", address)
		challenge, proof := start(address)
		name := "email_account_commit_" + suffix
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture account commit fault'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		func() {
			exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER INSERT ON users DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (NEW.email='%s') EXECUTE FUNCTION %s()", name, address, name))
			defer exec("DROP TRIGGER " + name + " ON users")
			noCredentials(verify(challenge, proof, 500))
			var n int
			if err := db.QueryRow(ctx, "SELECT count(*) FROM users WHERE email=$1", address).Scan(&n); err != nil || n != 0 {
				t.Fatal("failed account creation persisted identity")
			}
			noCredentials(verify(challenge, proof, 410))
		}()
		fresh, next := start(address)
		checkSuccess(verify(fresh, next, 200), address)
		noCredentials(verify(fresh, next, 410))
	}) {
		return
	}
	if !t.Run("session commit failure preserves verified identity", func(t *testing.T) {
		address := suffix + "-session-fault@example.invalid"
		defer db.Exec(ctx, "DELETE FROM users WHERE email=$1", address)
		challenge, proof := start(address)
		name := "email_session_commit_" + suffix
		exec(fmt.Sprintf("CREATE FUNCTION %s() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN IF EXISTS(SELECT 1 FROM users WHERE id=NEW.user_id AND email='%s') THEN RAISE EXCEPTION 'fixture session commit fault'; END IF; RETURN NULL; END $$", name, address))
		defer exec("DROP FUNCTION " + name + "()")
		var prior user
		func() {
			exec("CREATE CONSTRAINT TRIGGER " + name + " AFTER INSERT ON auth_sessions DEFERRABLE INITIALLY DEFERRED FOR EACH ROW EXECUTE FUNCTION " + name + "()")
			defer exec("DROP TRIGGER " + name + " ON auth_sessions")
			noCredentials(verify(challenge, proof, 503))
			var verifiedAt bool
			var sessions, events int
			if err := db.QueryRow(ctx, `SELECT id,email,username,display_name,created_at,email_verified_at IS NOT NULL,
				(SELECT count(*) FROM auth_sessions WHERE user_id=u.id),
				(SELECT count(*) FROM account_security_events WHERE user_id=u.id) FROM users u WHERE email=$1`, address).Scan(
				&prior.ID, &prior.Email, &prior.Username, &prior.DisplayName, &prior.CreatedAt, &verifiedAt, &sessions, &events); err != nil ||
				!verifiedAt || prior.ID <= 0 || sessions != 0 || events != 0 {
				t.Fatal("failed session creation lost verified identity or persisted session/history")
			}
			noCredentials(verify(challenge, proof, 410))
		}()
		fresh, next := start(address)
		v := checkSuccess(verify(fresh, next, 200), address)
		if v.User.ID != prior.ID || v.User.Username != prior.Username || v.User.DisplayName != prior.DisplayName || !v.User.CreatedAt.Equal(prior.CreatedAt) {
			t.Fatal("fresh OTP replaced identity")
		}
		noCredentials(verify(fresh, next, 410))
	}) {
		return
	}

	// The password signup path must not issue an OTP for an existing identity,
	// and two verified challenges racing for one username cannot both win.
	const legacyStart = "/api/auth/register/start"
	const legacyVerify = "/api/auth/register/verify"
	legacyName := suffix + "-legacy"
	addresses := [2]string{suffix + "-legacy-a@example.invalid", suffix + "-legacy-b@example.invalid"}
	for _, address := range addresses {
		defer db.Exec(ctx, "DELETE FROM users WHERE email=$1", address)
	}
	legacyBody := func(address, name string, i int) string {
		return fmt.Sprintf(`{"email":%q,"username":%q,"password":%q,"displayName":%q}`, address, name, fmt.Sprintf("fixture-password-%d", i), fmt.Sprintf("Legacy fixture %d", i))
	}
	for _, body := range []string{legacyBody(strings.ToUpper(email), legacyName, 0), legacyBody(addresses[0], strings.ToUpper(session.User.Username), 0)} {
		w := call(s.registerStart, legacyStart, body, http.StatusConflict)
		noCredentials(w)
		var response map[string]any
		if json.Unmarshal(w.Body.Bytes(), &response) != nil || response["verificationToken"] != nil || len(codes) != 0 {
			t.Fatal("duplicate signup issued an OTP or verification token")
		}
	}
	var challenges, proofs [2]string
	for i, address := range addresses {
		w := call(s.registerStart, legacyStart, legacyBody(address, strings.ToUpper(legacyName), i), http.StatusAccepted)
		var response struct{ VerificationToken string }
		if err := json.Unmarshal(w.Body.Bytes(), &response); err != nil || response.VerificationToken == "" {
			t.Fatal("missing legacy challenge", err)
		}
		challenges[i] = response.VerificationToken
		t.Cleanup(func() { _ = s.clearPending(ctx, response.VerificationToken) })
		proofs[i] = <-codes
	}
	if challenges[0] == challenges[1] {
		t.Fatal("signup challenges shared a token")
	}
	var rows int
	if err := db.QueryRow(ctx, "SELECT count(*) FROM users WHERE username=$1 OR email=ANY($2::text[])", legacyName, addresses[:]).Scan(&rows); err != nil || rows != 0 {
		t.Fatal("account persisted before successful verification", rows, err)
	}
	startRace := make(chan struct{})
	results := make(chan struct {
		i int
		w *httptest.ResponseRecorder
	}, 2)
	for i := range challenges {
		go func() {
			<-startRace
			w := httptest.NewRecorder()
			s.registerVerify(w, httptest.NewRequest(http.MethodPost, legacyVerify, strings.NewReader(fmt.Sprintf(`{"token":%q,"code":%q}`, challenges[i], proofs[i]))))
			results <- struct {
				i int
				w *httptest.ResponseRecorder
			}{i, w}
		}()
	}
	close(startRace)
	var responses [2]*httptest.ResponseRecorder
	for range challenges {
		result := <-results
		responses[result.i] = result.w
	}
	winner, conflicts := -1, 0
	for i, response := range responses {
		switch response.Code {
		case http.StatusCreated:
			if winner != -1 {
				t.Fatal("both legacy challenges created accounts")
			}
			winner = i
			v := checkSuccess(response, addresses[winner])
			var storedHash string
			if v.User.Username != legacyName || v.User.DisplayName != fmt.Sprintf("Legacy fixture %d", winner) {
				t.Fatal("wrong verified signup identity")
			}
			if err := db.QueryRow(ctx, "SELECT password_hash FROM users WHERE id=$1", v.User.ID).Scan(&storedHash); err != nil ||
				bcrypt.CompareHashAndPassword([]byte(storedHash), []byte(fmt.Sprintf("fixture-password-%d", winner))) != nil {
				t.Fatal("verified account lost winning password")
			}
		case http.StatusConflict:
			conflicts++
			noCredentials(response)
		default:
			t.Fatalf("unexpected legacy verification status %d", response.Code)
		}
	}
	if winner < 0 || conflicts != 1 {
		t.Fatal("expected exactly one verified identity and one conflict")
	}
	if err := db.QueryRow(ctx, "SELECT count(*) FROM users WHERE username=$1 OR email=ANY($2::text[])", legacyName, addresses[:]).Scan(&rows); err != nil || rows != 1 {
		t.Fatal("duplicate identity persisted", rows, err)
	}
	for i := range challenges {
		noCredentials(call(s.registerVerify, legacyVerify, fmt.Sprintf(`{"token":%q,"code":%q}`, challenges[i], proofs[i]), http.StatusGone))
	}

	// A rejected mail must leave no initial challenge or account. Resend
	// failures must retain the existing OTP attempt budget and permit recovery.
	address := suffix + "-mail-fault@example.invalid"
	defer db.Exec(ctx, "DELETE FROM users WHERE email=$1", address)
	rejectMail.Store(true)
	noCredentials(call(s.registerStart, "/api/auth/email/start", fmt.Sprintf(`{"email":%q}`, address), http.StatusBadGateway))
	failed := <-failedMail
	key, ok := strings.CutPrefix(failed.key, "chatnet-signup-otp-")
	if !ok || len(key) <= 17 || key[len(key)-17] != '-' {
		t.Fatal("invalid synthetic mail idempotency key")
	}
	tokenPart := key[:len(key)-17]
	if !tokenRE.MatchString(tokenPart) || !codeRE.MatchString(failed.code) {
		t.Fatal("invalid synthetic mail idempotency key")
	}
	t.Cleanup(func() { _ = s.clearPending(ctx, tokenPart) })
	if n, err := rdb.Exists(ctx, signupPendingKey(tokenPart), signupAttemptsKey(tokenPart)).Result(); err != nil || n != 0 {
		t.Fatal("failed initial email left a challenge", n, err)
	}
	noCredentials(verify(tokenPart, failed.code, http.StatusGone))
	if err := db.QueryRow(ctx, "SELECT count(*) FROM users WHERE email=$1", address).Scan(&rows); err != nil || rows != 0 {
		t.Fatal("failed mail persisted account", rows, err)
	}
	rejectMail.Store(false)
	fresh, proof := start(address)
	if fresh == tokenPart {
		t.Fatal("fresh signup reused failed challenge")
	}
	wrong = "000000"
	if proof == wrong {
		wrong = "111111"
	}
	noCredentials(verify(fresh, wrong, http.StatusUnauthorized))
	rejectMail.Store(true)
	noCredentials(call(s.registerResend, "/api/auth/email/resend", fmt.Sprintf(`{"token":%q}`, fresh), http.StatusBadGateway))
	failed = <-failedMail
	if !strings.HasPrefix(failed.key, "chatnet-signup-otp-"+fresh+"-") {
		t.Fatal("failed resend used wrong challenge")
	}
	if attempts := rdb.Get(ctx, signupAttemptsKey(fresh)).Val(); attempts != "1" {
		t.Fatal("mail failure reset OTP attempt budget")
	}
	rejectMail.Store(false)
	call(s.registerResend, "/api/auth/email/resend", fmt.Sprintf(`{"token":%q}`, fresh), http.StatusOK)
	recovered := <-codes
	if attempts := rdb.Get(ctx, signupAttemptsKey(fresh)).Val(); attempts != "1" {
		t.Fatal("successful retry reset OTP attempt budget")
	}
	checkSuccess(verify(fresh, recovered, 200), address)
	noCredentials(verify(fresh, recovered, http.StatusGone))

	// A pending OTP survives a planned pepper rotation only during its
	// configured grace window. The actual Redis script consumes it once.
	graceAddress := suffix + "-rotation-grace@example.invalid"
	expiredAddress := suffix + "-rotation-expired@example.invalid"
	for _, address := range []string{graceAddress, expiredAddress} {
		defer db.Exec(ctx, "DELETE FROM users WHERE email=$1", address)
	}
	graceToken, graceCode := start(graceAddress)
	expiredToken, expiredCode := start(expiredAddress)
	rotated := *s
	rotated.otpPepper = "rotated-fixture-pepper"
	rotated.otpRotation = authx.NewSecretRotation([]string{s.otpPepper}, time.Now().Add(time.Hour))
	rotatedVerify := func(token, code string, status int) *httptest.ResponseRecorder {
		t.Helper()
		return call(rotated.registerVerify, "/api/auth/email/verify", fmt.Sprintf(`{"token":%q,"code":%q}`, token, code), status)
	}
	checkSuccess(rotatedVerify(graceToken, graceCode, 200), graceAddress)
	noCredentials(rotatedVerify(graceToken, graceCode, http.StatusGone))
	noCredentials(verify(graceToken, graceCode, http.StatusGone))
	if n, err := rdb.Exists(ctx, signupPendingKey(graceToken), signupAttemptsKey(graceToken)).Result(); err != nil || n != 0 {
		t.Fatal("rotated OTP was not consumed", n, err)
	}
	rotated.otpRotation = authx.NewSecretRotation([]string{s.otpPepper}, time.Now().Add(-time.Second))
	for i := 1; i <= maxOTPAttempts; i++ {
		want := http.StatusUnauthorized
		if i == maxOTPAttempts {
			want = http.StatusGone
		}
		noCredentials(rotatedVerify(expiredToken, expiredCode, want))
		if i < maxOTPAttempts && rdb.Get(ctx, signupAttemptsKey(expiredToken)).Val() != fmt.Sprint(i) {
			t.Fatal("retired-key rejection did not consume attempt budget")
		}
	}
	noCredentials(rotatedVerify(expiredToken, expiredCode, http.StatusGone))
	if n, err := rdb.Exists(ctx, signupPendingKey(expiredToken), signupAttemptsKey(expiredToken)).Result(); err != nil || n != 0 {
		t.Fatal("exhausted retired OTP keys remained", n, err)
	}
	if err := db.QueryRow(ctx, "SELECT count(*) FROM users WHERE email=$1", expiredAddress).Scan(&rows); err != nil || rows != 0 {
		t.Fatal("retired OTP created account past grace window", rows, err)
	}
	// Recovery uses a newly issued challenge with the current pepper.
	w := call(rotated.registerStart, "/api/auth/email/start", fmt.Sprintf(`{"email":%q}`, expiredAddress), http.StatusAccepted)
	var rotatedChallenge struct{ VerificationToken string }
	if err := json.Unmarshal(w.Body.Bytes(), &rotatedChallenge); err != nil || rotatedChallenge.VerificationToken == "" || rotatedChallenge.VerificationToken == expiredToken {
		t.Fatal("missing fresh rotated challenge", err)
	}
	t.Cleanup(func() { _ = rotated.clearPending(ctx, rotatedChallenge.VerificationToken) })
	proof = <-codes
	checkSuccess(rotatedVerify(rotatedChallenge.VerificationToken, proof, 200), expiredAddress)
	noCredentials(rotatedVerify(rotatedChallenge.VerificationToken, proof, http.StatusGone))
}

func TestRegisterRejectsPasswordBeyondBcryptLimit(t *testing.T) {
	for _, password := range []string{strings.Repeat("a", 73), strings.Repeat("é", 37)} {
		body := `{"email":"test@example.com","username":"tester","displayName":"Test","password":"` + password + `"}`
		request := httptest.NewRequest(http.MethodPost, "/api/auth/register/start", strings.NewReader(body))
		response := httptest.NewRecorder()
		// Invalid passwords must fail before accessing Redis, the DB, or the mail provider.
		(&server{}).registerStart(response, request)
		if response.Code != http.StatusBadRequest || !strings.Contains(response.Body.String(), "8-72 bytes") {
			t.Fatalf("unexpected response: %d %s", response.Code, response.Body.String())
		}
	}
}

func TestNewOTPIsSixDigits(t *testing.T) {
	pattern := regexp.MustCompile(`^[0-9]{6}$`)
	for i := 0; i < 20; i++ {
		code, err := newOTP()
		if err != nil {
			t.Fatal(err)
		}
		if !pattern.MatchString(code) {
			t.Fatalf("unexpected OTP: %q", code)
		}
	}
}

func TestOTPHashBindsTokenAndCode(t *testing.T) {
	s := &server{otpPepper: "test-pepper"}
	first := s.otpHash("token-one", "123456")
	if first == s.otpHash("token-one", "654321") {
		t.Fatal("OTP hash must change with code")
	}
	if first == s.otpHash("token-two", "123456") {
		t.Fatal("OTP hash must change with verification token")
	}
}

func TestMaskEmail(t *testing.T) {
	if got := maskEmail("someone@example.com"); got != "s******@example.com" {
		t.Fatalf("maskEmail()=%q", got)
	}
}

func TestValidUsername(t *testing.T) {
	for _, value := range []string{"mongdev", "mong.dev", "mong_dev", "mong-dev", "abc123"} {
		if !validUsername(value) {
			t.Fatalf("expected valid username %q", value)
		}
	}
	for _, value := range []string{"mong dev", "mong@", "MONG"} {
		if validUsername(value) {
			t.Fatalf("expected invalid username %q", value)
		}
	}
}
