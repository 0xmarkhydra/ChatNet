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
	"slices"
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

func TestPasswordChangeProofValidation(t *testing.T) {
	p := "old-password"
	token := strings.Repeat("a", 43)
	code := "123456"
	short := "x"
	for _, tc := range []struct {
		req  passwordChangeRequest
		want bool
	}{
		{passwordChangeRequest{NewPassword: strings.Repeat("a", 8), CurrentPassword: &p}, true},
		{passwordChangeRequest{NewPassword: strings.Repeat("a", 72), Token: &token, Code: &code}, true},
		{passwordChangeRequest{NewPassword: strings.Repeat("界", 24), CurrentPassword: &p}, true},
		{passwordChangeRequest{NewPassword: strings.Repeat("界", 25), CurrentPassword: &p}, false},
		{passwordChangeRequest{NewPassword: "short", CurrentPassword: &p}, false},
		{passwordChangeRequest{NewPassword: "new-password", Token: &token}, false},
		{passwordChangeRequest{NewPassword: "new-password", Token: &short, Code: &code}, false},
		{passwordChangeRequest{NewPassword: "new-password", CurrentPassword: &p, Token: &token, Code: &code}, false},
		{passwordChangeRequest{NewPassword: "new-password"}, false},
	} {
		if tc.req.validProof() != tc.want {
			t.Fatal("invalid proof validation")
		}
	}
	s := &server{otpPepper: "synthetic"}
	if passwordPendingKey(1, token) == passwordPendingKey(2, token) || passwordPendingKey(1, token) == signupPendingKey(token) || s.passwordCodeHash(token, code) == s.otpHash(token, code) {
		t.Fatal("verification purposes or accounts not isolated")
	}
}

func TestPasswordChangeIntegration(t *testing.T) {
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
	codes := make(chan string, 16)
	var notices atomic.Int32
	var failNotice atomic.Bool
	var failCodeFor atomic.Int64
	var rejectedCodes atomic.Int32
	mail := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		var b struct{ Subject, Text string }
		if json.NewDecoder(r.Body).Decode(&b) != nil {
			w.WriteHeader(400)
			return
		}
		code := regexp.MustCompile(`[0-9]{6}`).FindString(b.Text)
		if code != "" {
			if id := failCodeFor.Load(); id != 0 {
				keys, err := rdb.Keys(r.Context(), fmt.Sprintf("chatnet:password-change:%d:*", id)).Result()
				if err != nil || len(keys) != 1 {
					t.Error("expected a single pending password challenge when attempting delivery")
					w.WriteHeader(500)
					return
				}
				// Simulate a verification attempt while delivery is in flight.
				if err := rdb.Set(r.Context(), keys[0]+":attempts", 1, signupTTL).Err(); err != nil {
					t.Error("cannot create fixture attempt")
					w.WriteHeader(500)
					return
				}
				rejectedCodes.Add(1)
				w.WriteHeader(503)
				return
			}
			codes <- code
		} else {
			notices.Add(1)
			if failNotice.Load() {
				w.WriteHeader(500)
				return
			}
		}
		w.WriteHeader(200)
	}))
	defer mail.Close()
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, jwtSecret: "synthetic-test", otpPepper: "synthetic-pepper", totpKey: bytes.Repeat([]byte{3}, 32), resendKey: "synthetic", emailFrom: "test@example.invalid", resendBase: mail.URL}
	mux := http.NewServeMux()
	mux.HandleFunc("POST /api/auth/login", s.login)
	mux.HandleFunc("POST /api/auth/refresh", s.refresh)
	mux.HandleFunc("POST /api/auth/email/verify", s.registerVerify)
	mux.HandleFunc("POST /api/auth/2fa/verify", s.twoFactorVerify)
	for path, h := range map[string]http.HandlerFunc{"GET /api/auth/password": s.getPasswordStatus, "POST /api/auth/password/code": s.sendPasswordChangeCode, "PUT /api/auth/password": s.putPassword,
		"POST /api/auth/2fa/setup": s.twoFactorSetup, "POST /api/auth/2fa/enable": s.twoFactorEnable} {
		mux.Handle(path, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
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
		if n, e := rdb.Exists(ctx, fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, bucket, subject)).Result(); e != nil || n != 0 {
			t.Fatal("password fixture rate keys occupied", e)
		}
		rateBuckets[id] = bucket
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 5*time.Second)
		defer stop()
		var keys []string
		for id, start := range rateBuckets {
			for b := start; b <= time.Now().Unix()/id.window; b++ {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", id.scope, b, id.subject))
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
			t.Error("password fixture rate keys remain", err)
		}
	}()
	var cleanup []int64
	sessionKeys := map[string]struct{}{}
	defer func() {
		ctx, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		keys := make([]string, 0, len(sessionKeys))
		for k := range sessionKeys {
			keys = append(keys, k)
		}
		if len(keys) > 0 {
			if err := rdb.Del(ctx, keys...).Err(); err != nil {
				t.Error("clean password change fixture session keys failed")
			}
		}
	}()
	defer func() {
		for _, id := range cleanup {
			db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		}
	}()
	create := func(emailOnly bool) user {
		t.Helper()
		n := fmt.Sprintf("pwdtest_%d", time.Now().UnixNano())
		hash := "!"
		if !emailOnly {
			h, e := bcrypt.GenerateFromPassword([]byte("old-password"), bcrypt.MinCost)
			if e != nil {
				t.Fatal(e)
			}
			hash = string(h)
		}
		var u user
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,$3,$2) RETURNING id,email,username,display_name,created_at`, n+"@example.invalid", n, hash).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt); err != nil {
			t.Fatal(err)
		}
		cleanup = append(cleanup, u.ID)
		ownRate("login-email", strings.ToLower(u.Email), 10*time.Minute)
		for _, scope := range []string{"2fa-account", "2fa-setup", "password-change-account", "password-code-account"} {
			ownRate(scope, fmt.Sprint(u.ID), 10*time.Minute)
		}
		return u
	}
	type reply struct {
		Access      string     `json:"token"`
		Refresh     string     `json:"refreshToken"`
		HasPassword bool       `json:"hasPassword"`
		ChangedAt   *time.Time `json:"changedAt"`
		Ticket      string     `json:"ticket"`
		Required    bool       `json:"twoFactorRequired"`
		Encoded     string     `json:"secret"`
		Recovery    []string   `json:"recoveryCodes"`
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
		// A password proof token is not a session; require the refresh pair.
		if v.Refresh != "" && v.Access != "" {
			claims, err := authx.Parse(s.jwtSecret, v.Access)
			if err != nil || claims.SessionID == "" {
				t.Fatal("invalid issued password fixture session")
			}
			owned := false
			for _, id := range cleanup {
				if id == claims.UserID {
					owned = true
					break
				}
			}
			if !owned {
				t.Fatal("issued session does not belong to password fixture")
			}
			for _, state := range []string{"active", "revoked"} {
				sessionKeys[fmt.Sprintf("chatnet:auth:session:%s:%d:%s", state, claims.UserID, claims.SessionID)] = struct{}{}
			}
		}
		return v
	}
	stamp := uint64(time.Now().UnixNano())
	remote := fmt.Sprintf("[2001:db8:%x:%x:%x:%x::1]:1234", stamp>>48, stamp>>32&65535, stamp>>16&65535, stamp&65535)
	ip := clientIP(&http.Request{RemoteAddr: remote}, nil)
	firstBucket := time.Now().Unix() / 600
	ipScopes := []string{"login-ip", "password-code-ip", "password-change-ip", "signup-verify-ip", "2fa-manage-ip", "2fa-verify-ip"}
	var initialKeys []string
	for _, scope := range ipScopes {
		initialKeys = append(initialKeys, fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, firstBucket, ip))
	}
	if n, err := rdb.Exists(ctx, initialKeys...).Result(); err != nil || n != 0 {
		t.Fatal("password fixture IP rate keys not empty", err)
	}
	defer func() {
		cleanup, done := context.WithTimeout(context.Background(), 5*time.Second)
		defer done()
		var keys []string
		for b := firstBucket; b <= time.Now().Unix()/600; b++ {
			for _, scope := range ipScopes {
				keys = append(keys, fmt.Sprintf("chatnet:rate:%s:%d:%s", scope, b, ip))
			}
		}
		if err := rdb.Del(cleanup, keys...).Err(); err != nil {
			t.Error("clean password fixture IP rate keys failed", err)
		}
	}()
	req := func(method, path, body, access string, want int) *httptest.ResponseRecorder {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.RemoteAddr = remote
		if access != "" {
			r.Header.Set("Authorization", "Bearer "+access)
		}
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != want {
			t.Fatalf("%s %s status %d wanted %d", method, path, w.Code, want)
		}
		return w
	}
	login := func(u user, password string, want int) *httptest.ResponseRecorder {
		w := req("POST", "/api/auth/login", fmt.Sprintf(`{"email":%q,"password":%q}`, u.Email, password), "", want)
		if want == 200 {
			decode(w)
		}
		return w
	}
	base := "/api/auth/password"
	getCode := func(access string) (string, string) {
		t.Helper()
		v := decode(req("POST", base+"/code", "{}", access, 200))
		select {
		case c := <-codes:
			return v.Access, c
		case <-time.After(time.Second):
			t.Fatal("code email not sent")
		}
		return "", ""
	}
	emailProof := func(token, code, password string) string {
		return fmt.Sprintf(`{"newPassword":%q,"token":%q,"code":%q}`, password, token, code)
	}
	currentProof := func(old, next string) string {
		return fmt.Sprintf(`{"currentPassword":%q,"newPassword":%q}`, old, next)
	}
	u := create(false)
	first := decode(login(u, "old-password", 200))
	other := decode(login(u, "old-password", 200))
	req("GET", base, "", "", 401)
	req("POST", base+"/code", "{}", "", 401)
	req("PUT", base, currentProof("old-password", "new-password"), "", 401)
	status := decode(req("GET", base, "", first.Access, 200))
	if !status.HasPassword || status.ChangedAt != nil {
		t.Fatal("initial status invalid")
	}
	// Prime positive cache on the other session before revocation.
	req("GET", base, "", other.Access, 200)
	req("PUT", base, currentProof("bad-password", "new-password"), first.Access, 401)
	req("PUT", base, currentProof("old-password", "short"), first.Access, 400)
	changed := decode(req("PUT", base, currentProof("old-password", "new-password"), first.Access, 200))
	if !changed.HasPassword || changed.ChangedAt == nil || notices.Load() != 1 {
		t.Fatal("password change or notice missing")
	}
	login(u, "old-password", 401)
	login(u, "new-password", 200)
	req("GET", base, "", first.Access, 200)
	req("GET", base, "", other.Access, 401)
	req("POST", "/api/auth/refresh", fmt.Sprintf(`{"refreshToken":%q}`, other.Refresh), "", 401)
	req("POST", "/api/auth/refresh", fmt.Sprintf(`{"refreshToken":%q}`, first.Refresh), "", 200)
	// First password for account using only verified email.
	v := create(true)
	w := httptest.NewRecorder()
	s.startSession(w, httptest.NewRequest("POST", "/", nil), v, 200)
	vAccess := decode(w).Access
	if status := decode(req("GET", base, "", vAccess, 200)); status.HasPassword || status.ChangedAt != nil {
		t.Fatal("email-only password status incorrect")
	}
	// A transport failure must not leave a usable proof or attempt counter.
	failCodeFor.Store(v.ID)
	unavailable := req("POST", base+"/code", "{}", vAccess, 502)
	failCodeFor.Store(0)
	if rejectedCodes.Load() != 1 || decode(unavailable).Access != "" || unavailable.Header().Get("Cache-Control") != "no-store" {
		t.Fatal("failed code delivery returned invalid response")
	}
	if keys, err := rdb.Keys(ctx, fmt.Sprintf("chatnet:password-change:%d:*", v.ID)).Result(); err != nil || len(keys) != 0 {
		t.Fatal("failed delivery left a password challenge or attempt counter")
	}
	if status := decode(req("GET", base, "", vAccess, 200)); status.HasPassword || status.ChangedAt != nil {
		t.Fatal("failed email delivery changed password state")
	}
	token, code := getCode(vAccess)
	req("PUT", base, emailProof(token, code, "new-pass-other"), first.Access, 401)
	signToken, _ := randomURL(32)
	signCode := "654321"
	if err := s.savePending(ctx, signToken, pendingSignup{CodeHash: s.otpHash(signToken, signCode)}, signupTTL); err != nil {
		t.Fatal(err)
	}
	req("PUT", base, emailProof(signToken, signCode, "first-password"), vAccess, 401)
	if ok := rdb.Exists(ctx, signupPendingKey(signToken)).Val(); ok != 1 {
		t.Fatal("password API consumed signup code")
	}
	_ = s.clearPending(ctx, signToken)
	req("PUT", base, emailProof(token, code, "first-password"), vAccess, 200)
	login(v, "first-password", 200)
	req("PUT", base, emailProof(token, code, "replayed-password"), vAccess, 401)
	token, code = getCode(vAccess)
	wrong := "000000"
	if code == wrong {
		wrong = "111111"
	}
	for range 5 {
		req("PUT", base, emailProof(token, wrong, "wrong-password"), vAccess, 401)
	}
	req("PUT", base, emailProof(token, code, "wrong-password"), vAccess, 401)
	login(v, "first-password", 200)
	// Email proof expires and the original email login remains supported.
	expired, expiredCode := getCode(first.Access)
	if ttl := rdb.TTL(ctx, passwordPendingKey(u.ID, expired)).Val(); ttl <= 0 || ttl > signupTTL {
		t.Fatal("incorrect password code expiry")
	}
	if err := rdb.Del(ctx, passwordPendingKey(u.ID, expired)).Err(); err != nil {
		t.Fatal(err)
	}
	req("PUT", base, emailProof(expired, expiredCode, "expired-password"), first.Access, 401)
	emailToken, _ := randomURL(32)
	ownRate("signup-verify-token", emailToken, 10*time.Minute)
	emailCode := "234567"
	if err := s.savePending(ctx, emailToken, pendingSignup{EmailOnly: true, Email: u.Email, Username: u.Username, DisplayName: u.DisplayName, PasswordHash: "!", CodeHash: s.otpHash(emailToken, emailCode)}, signupTTL); err != nil {
		t.Fatal(err)
	}
	if out := decode(req("POST", "/api/auth/email/verify", fmt.Sprintf(`{"token":%q,"code":%q}`, emailToken, emailCode), "", 200)); out.Access == "" {
		t.Fatal("email login stopped working")
	}
	// Existing TOTP account requires an extra one-time code; password replacement invalidates pending tickets.
	m := create(false)
	active := decode(login(m, "old-password", 200)).Access
	setup := decode(req("POST", "/api/auth/2fa/setup", "{}", active, 200))
	plain, err := base32.StdEncoding.WithPadding(base32.NoPadding).DecodeString(setup.Encoded)
	if err != nil {
		t.Fatal(err)
	}
	enabled := decode(req("POST", "/api/auth/2fa/enable", fmt.Sprintf(`{"code":%q}`, totpCode(plain, time.Now().Unix()/30, 6)), active, 200))
	if len(enabled.Recovery) != 10 {
		t.Fatal("2FA enrollment failed")
	}
	pending := decode(login(m, "old-password", 200))
	if !pending.Required || pending.Ticket == "" {
		t.Fatal("2FA not gated")
	}
	req("PUT", base, currentProof("old-password", "new-password"), active, 401)
	failNotice.Store(true)
	withMFA := func(old, next, code string) string {
		return fmt.Sprintf(`{"currentPassword":%q,"newPassword":%q,"twoFactorCode":%q}`, old, next, code)
	}
	req("PUT", base, withMFA("old-password", "new-password", enabled.Recovery[0]), active, 200)
	req("POST", "/api/auth/2fa/verify", fmt.Sprintf(`{"ticket":%q,"code":%q}`, pending.Ticket, enabled.Recovery[1]), "", 410)
	req("PUT", base, withMFA("new-password", "other-password", enabled.Recovery[0]), active, 401)
	login(m, "old-password", 401)
	got := decode(login(m, "new-password", 200))
	if !got.Required {
		t.Fatal("password change disabled 2FA")
	}
	req("GET", base, "", active, 200)
	claims, err := authx.Parse(s.jwtSecret, other.Access)
	if err != nil {
		t.Fatal("invalid revoked fixture session")
	}
	if ttl, err := rdb.TTL(ctx, fmt.Sprintf("chatnet:auth:session:revoked:%d:%s", claims.UserID, claims.SessionID)).Result(); err != nil || ttl < 24*time.Hour || ttl > 25*time.Hour {
		t.Fatal("password change marker must outlive access token", err)
	}
	t.Run("two MFA sessions contend to change one password", func(t *testing.T) {
		// Reuse the enrolled account. A distinct recovery code creates the
		// second session before both request different new passwords.
		second := decode(req("POST", "/api/auth/2fa/verify", fmt.Sprintf(`{"ticket":%q,"code":%q}`, got.Ticket, enabled.Recovery[1]), "", 200))
		if second.Access == "" || second.Refresh == "" {
			t.Fatal("second session missing")
		}
		pending := decode(login(m, "new-password", 200))
		if !pending.Required || pending.Ticket == "" {
			t.Fatal("pending login missing")
		}
		var hashes []string
		var step int64
		if err := db.QueryRow(ctx, "SELECT recovery_hashes,last_totp_step FROM user_two_factor WHERE user_id=$1 AND enabled", m.ID).Scan(&hashes, &step); err != nil || len(hashes) != 8 {
			t.Fatal("unexpected pre-race recovery state", err)
		}
		var auditBefore int
		if err := db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='password_changed'", m.ID).Scan(&auditBefore); err != nil {
			t.Fatal(err)
		}
		failNotice.Store(false)
		beforeNotice := notices.Load()
		access := [2]string{active, second.Access}
		passwords := [2]string{"concurrent-pass-a", "concurrent-pass-b"}
		proofs := [2]string{enabled.Recovery[2], enabled.Recovery[3]}
		var claims [2]*authx.Claims
		for i := range claims {
			claims[i], err = authx.Parse(s.jwtSecret, access[i])
			if err != nil || claims[i].UserID != m.ID {
				t.Fatal("invalid race session")
			}
			req("GET", base, "", access[i], 200)
		}
		if claims[0].SessionID == claims[1].SessionID {
			t.Fatal("fixture sessions identical")
		}
		wait, stop := context.WithTimeout(ctx, 10*time.Second)
		defer stop()
		holder, err := db.Begin(wait)
		if err != nil {
			t.Fatal(err)
		}
		defer holder.Rollback(context.Background())
		var locked int64
		if err := holder.QueryRow(wait, "SELECT id FROM users WHERE id=$1 FOR UPDATE", m.ID).Scan(&locked); err != nil || locked != m.ID {
			t.Fatal("could not hold account row", err)
		}
		var pid int
		if err := holder.QueryRow(wait, "SELECT pg_backend_pid()").Scan(&pid); err != nil {
			t.Fatal(err)
		}
		type result struct {
			index int
			w     *httptest.ResponseRecorder
		}
		results := make(chan result, 2)
		for i := range access {
			go func(i int) {
				r := httptest.NewRequest("PUT", base, strings.NewReader(withMFA("new-password", passwords[i], proofs[i]))).WithContext(wait)
				r.RemoteAddr = remote
				r.Header.Set("Authorization", "Bearer "+access[i])
				w := httptest.NewRecorder()
				mux.ServeHTTP(w, r)
				results <- result{i, w}
			}(i)
		}
		observed := false
		for wait.Err() == nil {
			var count, direct int
			err = db.QueryRow(wait, `SELECT count(*),count(*) FILTER(WHERE $1::int=ANY(pg_blocking_pids(pid)))
				FROM pg_stat_activity WHERE datname=current_database() AND wait_event_type='Lock'
				AND query LIKE '%FROM users WHERE id=$1 FOR UPDATE%'`, pid).Scan(&count, &direct)
			if err != nil {
				break
			}
			if count >= 2 && direct >= 1 {
				observed = true
				break
			}
			time.Sleep(5 * time.Millisecond)
		}
		if observed && err == nil {
			err = holder.Commit(wait)
		} else {
			_ = holder.Rollback(context.Background())
		}
		var replies [2]*httptest.ResponseRecorder
		for range replies {
			select {
			case res := <-results:
				replies[res.index] = res.w
			case <-wait.Done():
				t.Fatal("password changes did not finish")
			}
		}
		if !observed || err != nil {
			t.Fatal("did not observe both account-lock waits", err)
		}
		winner := -1
		for i, w := range replies {
			switch w.Code {
			case 200:
				if winner != -1 {
					t.Fatal("both password changes succeeded")
				}
				winner = i
			case 401:
				if w.Header().Get("Cache-Control") != "no-store" || decode(w).Access != "" {
					t.Fatal("denial exposed credentials")
				}
			default:
				t.Fatal("unexpected password race response", w.Code)
			}
		}
		if winner < 0 {
			t.Fatal("no password change succeeded")
		}
		loser := 1 - winner
		var hash string
		if err := db.QueryRow(ctx, "SELECT password_hash FROM users WHERE id=$1", m.ID).Scan(&hash); err != nil || bcrypt.CompareHashAndPassword([]byte(hash), []byte(passwords[winner])) != nil || bcrypt.CompareHashAndPassword([]byte(hash), []byte(passwords[loser])) == nil {
			t.Fatal("password does not match winning request")
		}
		var after []string
		var afterStep int64
		consumed := twoFactorHash("recovery", proofs[winner])
		want := slices.DeleteFunc(slices.Clone(hashes), func(v string) bool { return v == consumed })
		if err := db.QueryRow(ctx, "SELECT recovery_hashes,last_totp_step FROM user_two_factor WHERE user_id=$1 AND enabled", m.ID).Scan(&after, &afterStep); err != nil || len(want) != len(hashes)-1 || !slices.Equal(after, want) || afterStep != step {
			t.Fatal("losing recovery proof consumed or 2FA state changed", err)
		}
		var sessions, audits int
		var remaining string
		if err := db.QueryRow(ctx, "SELECT count(*),COALESCE(min(session_id::text),'') FROM auth_sessions WHERE user_id=$1", m.ID).Scan(&sessions, &remaining); err != nil || sessions != 1 || remaining != claims[winner].SessionID {
			t.Fatal("winning session not exclusively preserved", err)
		}
		if err := db.QueryRow(ctx, "SELECT count(*) FROM account_security_events WHERE user_id=$1 AND kind='password_changed'", m.ID).Scan(&audits); err != nil || audits != auditBefore+1 || notices.Load() != beforeNotice+1 {
			t.Fatal("password race created missing or duplicate audit/notice", err)
		}
		req("GET", base, "", access[winner], 200)
		req("GET", base, "", access[loser], 401)
		req("POST", "/api/auth/2fa/verify", fmt.Sprintf(`{"ticket":%q,"code":%q}`, pending.Ticket, enabled.Recovery[4]), "", 410)
		login(m, "new-password", 401)
		login(m, passwords[loser], 401)
		if reply := decode(login(m, passwords[winner], 200)); !reply.Required || reply.Access != "" {
			t.Fatal("winner bypassed 2FA")
		}
	})
}
