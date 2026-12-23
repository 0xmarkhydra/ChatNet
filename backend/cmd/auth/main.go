package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"math/big"
	"net/http"
	"net/netip"
	"regexp"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/mailer"
	"chatnet/internal/onesignalx"
	"chatnet/internal/ratelimit"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
	"golang.org/x/crypto/bcrypt"
)

const (
	signupTTL         = 10 * time.Minute
	maxOTPAttempts    = 5
	maxPasswordLength = 72 // bcrypt accepts at most 72 bytes, not 72 Unicode characters.
)

var (
	emailRE = regexp.MustCompile(`^[^\s@]+@[^\s@]+\.[^\s@]+$`)
	codeRE  = regexp.MustCompile(`^[0-9]{6}$`)
	tokenRE = regexp.MustCompile(`^[A-Za-z0-9_-]{24,128}$`)
)

type server struct {
	db             *pgxpool.Pool
	redis          *redis.Client
	limiter        ratelimit.Limiter
	jwtSecret      string
	totpKey        []byte
	otpPepper      string
	emailFrom      string
	resendKey      string
	resendBase     string
	trustedProxies []netip.Prefix
	push           *onesignalx.Client
}

type user struct {
	ID          int64     `json:"id"`
	Email       string    `json:"email"`
	Username    string    `json:"username"`
	DisplayName string    `json:"displayName"`
	CreatedAt   time.Time `json:"createdAt"`
}

type pendingSignup struct {
	EmailOnly      bool   `json:"emailOnly,omitempty"`
	Email          string `json:"email"`
	Username       string `json:"username"`
	DisplayName    string `json:"displayName"`
	PasswordHash   string `json:"passwordHash"`
	CodeHash       string `json:"codeHash"`
	VerificationAt int64  `json:"verificationAt"`
}

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	ctx := context.Background()
	trustedProxies, err := parseTrustedProxies(config.Env("AUTH_TRUSTED_PROXY_CIDRS", ""))
	if err != nil {
		return err
	}
	db, err := database.Open(ctx, config.Env("DATABASE_URL", "postgres://chatnet:chatnet@localhost:5432/chatnet?sslmode=disable"))
	if err != nil {
		return err
	}
	defer db.Close()

	if err := database.Migrate(ctx, db); err != nil {
		return err
	}

	rdb, err := redisx.Open(ctx)
	if err != nil {
		return err
	}
	defer rdb.Close()

	jwtSecret := config.Env("JWT_SECRET", "dev-secret-change-me")
	localMail := localMailEnv()
	s := &server{
		db:             db,
		redis:          rdb,
		limiter:        ratelimit.Limiter{Redis: rdb},
		jwtSecret:      jwtSecret,
		totpKey:        parseTwoFactorKey(config.Env("CHATNET_TOTP_ENCRYPTION_KEY", "")),
		otpPepper:      config.Env("OTP_PEPPER", jwtSecret),
		emailFrom:      config.Env("CHATNET_EMAIL_FROM", localMail["CHATNET_EMAIL_FROM"]),
		resendKey:      config.Env("RESEND_API_KEY", localMail["RESEND_API_KEY"]),
		resendBase:     config.Env("RESEND_API_BASE_URL", localMail["RESEND_API_BASE_URL"]),
		trustedProxies: trustedProxies,
		push:           onesignalx.New(config.Env("ONESIGNAL_APP_ID", ""), config.Env("ONESIGNAL_REST_API_KEY", "")),
	}

	workerCtx, stopWorker := context.WithCancel(ctx)
	workerDone := make(chan struct{})
	go func() { defer close(workerDone); s.runSecurityHistoryCleanup(workerCtx) }()
	defer func() { stopWorker(); <-workerDone }()
	mux := s.routes()

	port := config.Env("PORT", "8081")
	log.Printf("auth service listening on :%s", port)
	return httpx.RunServer(&http.Server{Addr: ":" + port, Handler: mux})
}

func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /ready", httpx.Ready(s.db, s.redis))
	mux.HandleFunc("GET /health", s.health)
	mux.HandleFunc("POST /api/auth/register/start", s.registerStart)
	mux.HandleFunc("POST /api/auth/register/verify", s.registerVerify)
	mux.HandleFunc("POST /api/auth/register/resend", s.registerResend)
	mux.HandleFunc("POST /api/auth/email/start", s.registerStart)
	mux.HandleFunc("POST /api/auth/email/verify", s.registerVerify)
	mux.HandleFunc("POST /api/auth/email/resend", s.registerResend)
	mux.HandleFunc("POST /api/auth/login", s.login)
	s.registerQRLogin(mux)
	mux.HandleFunc("POST /api/auth/2fa/verify", s.twoFactorVerify)
	mux.Handle("GET /api/auth/2fa", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.twoFactorStatus)))
	mux.HandleFunc("GET /api/auth/username-available", s.usernameAvailable)
	mux.HandleFunc("POST /api/auth/password/forgot", s.forgotPassword)
	mux.HandleFunc("POST /api/auth/password/reset", s.resetPassword)
	mux.Handle("GET /api/auth/password", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getPasswordStatus)))
	mux.Handle("POST /api/auth/password/code", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.sendPasswordChangeCode)))
	mux.Handle("PUT /api/auth/password", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.putPassword)))
	mux.Handle("POST /api/auth/2fa/setup", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.twoFactorSetup)))
	mux.Handle("POST /api/auth/2fa/enable", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.twoFactorEnable)))
	mux.Handle("POST /api/auth/2fa/recovery-codes", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.twoFactorRecovery)))
	mux.Handle("POST /api/auth/2fa/disable", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.twoFactorDisable)))
	mux.HandleFunc("POST /api/auth/refresh", s.refresh)
	mux.HandleFunc("POST /api/auth/logout", s.logout)
	mux.HandleFunc("POST /api/auth/sessions/list", s.listSessions)
	mux.HandleFunc("POST /api/auth/sessions/revoke", s.revokeSession)
	mux.HandleFunc("POST /api/auth/sessions/revoke-others", s.revokeOtherSessions)
	mux.Handle("GET /api/auth/security/history", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.securityHistory)))
	mux.Handle("POST /api/auth/e2ee/challenge", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.newE2EEChallenge)))
	mux.Handle("POST /api/auth/e2ee/devices", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.registerE2EEDevice)))
	mux.Handle("POST /api/auth/e2ee/devices/{deviceId}/revoke", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.revokeE2EEDevice)))
	mux.Handle("GET /api/auth/e2ee/devices", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listE2EEDevices)))
	mux.Handle("POST /api/auth/e2ee/key-packages", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.publishE2EEKeyPackage)))
	mux.Handle("POST /api/auth/e2ee/key-packages/claim", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.claimE2EEKeyPackage)))
	mux.Handle("GET /api/auth/e2ee/users/{userId}/devices", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listE2EEDevices)))
	mux.Handle("GET /api/auth/me", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.me)))
	// Lightweight auth check: the middleware validates sid via Redis without
	// reloading the user profile or rotating a refresh token.
	mux.Handle("GET /api/auth/session/status", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis,
		http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			w.Header().Set("Cache-Control", "no-store")
			w.WriteHeader(http.StatusNoContent)
		})))

	return mux
}

func (s *server) health(w http.ResponseWriter, _ *http.Request) {
	mailStatus := "ok"
	if s.resendKey == "" || s.emailFrom == "" {
		mailStatus = "missing_email_config"
	}
	httpx.JSON(w, http.StatusOK, map[string]string{
		"status": "ok", "service": "auth", "email": mailStatus,
	})
}

// Auth credentials and OTP bodies are always small. Reject oversized, malformed,
// ambiguous or multi-value JSON before touching Redis, PostgreSQL or email APIs.
func decodeAuthBody(w http.ResponseWriter, r *http.Request, value any) bool {
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	decoder.DisallowUnknownFields()
	if decoder.Decode(value) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return false
	}
	return true
}

func (s *server) registerStart(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Email       string `json:"email"`
		Username    string `json:"username"`
		Password    string `json:"password"`
		DisplayName string `json:"displayName"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}

	email := strings.ToLower(strings.TrimSpace(body.Email))
	username := strings.ToLower(strings.TrimSpace(body.Username))
	displayName := strings.TrimSpace(body.DisplayName)

	if !validEmail(email) {
		httpx.Error(w, http.StatusBadRequest, "enter a valid email address")
		return
	}
	emailOnly := r.URL.Path == "/api/auth/email/start" ||
		(body.Username == "" && body.DisplayName == "" && body.Password == "")
	if emailOnly {
		generated, err := newUsername()
		if err != nil {
			httpx.Error(w, http.StatusInternalServerError, "unable to create username")
			return
		}
		username, displayName = generated, generated
	}
	if len(username) < 3 || len(username) > 64 || !validUsername(username) {
		httpx.Error(w, http.StatusBadRequest, "username must be 3-64 characters using letters, numbers, dot, underscore or hyphen")
		return
	}
	if displayName == "" || len(displayName) > 100 {
		httpx.Error(w, http.StatusBadRequest, "displayName is required and must be <= 100 characters")
		return
	}
	if !emailOnly && (len(body.Password) < 8 || len(body.Password) > maxPasswordLength) {
		httpx.Error(w, http.StatusBadRequest, "password must be 8-72 bytes in UTF-8")
		return
	}

	// Fail before consuming rate limits or creating a pending verification token
	// when the email provider cannot possibly send the OTP.
	if strings.TrimSpace(s.resendKey) == "" || strings.TrimSpace(s.emailFrom) == "" {
		log.Printf("signup email unavailable: RESEND_API_KEY or CHATNET_EMAIL_FROM is not configured")
		httpx.Error(w, http.StatusServiceUnavailable, "Dịch vụ gửi mã OTP chưa được cấu hình. Vui lòng liên hệ quản trị viên.")
		return
	}

	if !s.allow(w, r, "signup-email", email, 4, time.Hour) {
		return
	}
	if !s.allow(w, r, "signup-ip", clientIP(r, s.trustedProxies), 20, time.Hour) {
		return
	}

	// Email-only requests reveal account existence only after mailbox verification.
	if !emailOnly {
		var exists bool
		if err := s.db.QueryRow(r.Context(), `
		SELECT EXISTS(SELECT 1 FROM users WHERE email=$1 OR username=$2)`,
			email, username,
		).Scan(&exists); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "unable to check account")
			return
		}
		if exists {
			httpx.Error(w, http.StatusConflict, "email or username already registered")
			return
		}
	}

	// ponytail: OTP-only accounts cannot use password login; add password enrollment when needed.
	passwordHash := "!"
	if !emailOnly {
		hash, err := bcrypt.GenerateFromPassword([]byte(body.Password), bcrypt.DefaultCost)
		if err != nil {
			httpx.Error(w, http.StatusInternalServerError, "unable to secure password")
			return
		}
		passwordHash = string(hash)
	}

	token, err := randomURL(32)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to create verification request")
		return
	}
	code, err := newOTP()
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to create verification code")
		return
	}

	pending := pendingSignup{
		EmailOnly: emailOnly,
		Email:     email, Username: username, DisplayName: displayName,
		PasswordHash:   passwordHash,
		CodeHash:       s.otpHash(token, code),
		VerificationAt: time.Now().UnixMilli(),
	}
	if err := s.savePending(r.Context(), token, pending, signupTTL); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to start email verification")
		return
	}

	if err := s.sendOTP(r.Context(), pending.Email, token, code); err != nil {
		_ = s.clearPending(r.Context(), token)
		log.Printf("signup email failed: %v", err)
		httpx.Error(w, http.StatusBadGateway, "we could not send the verification email")
		return
	}

	httpx.JSON(w, http.StatusAccepted, map[string]any{
		"verificationToken": token,
		"emailMasked":       maskEmail(email),
		"expiresInSeconds":  int(signupTTL.Seconds()),
	})
}

func (s *server) registerVerify(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Token string `json:"token"`
		Code  string `json:"code"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}

	token := strings.TrimSpace(body.Token)
	code := strings.TrimSpace(body.Code)
	if !tokenRE.MatchString(token) || !codeRE.MatchString(code) {
		httpx.Error(w, http.StatusBadRequest, "invalid verification token or code")
		return
	}

	if !s.allow(w, r, "signup-verify-token", token, 12, 10*time.Minute) {
		return
	}
	if !s.allow(w, r, "signup-verify-ip", clientIP(r, s.trustedProxies), 60, 10*time.Minute) {
		return
	}

	pending, attemptsLeft, err := s.consumeOTP(r.Context(), token, code)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "verification unavailable")
		return
	}
	if attemptsLeft == -1 {
		httpx.Error(w, http.StatusGone, "verification request expired")
		return
	}

	if attemptsLeft >= 0 {
		if attemptsLeft == 0 {
			httpx.Error(w, http.StatusGone, "too many incorrect codes; request a new code")
			return
		}
		httpx.Error(w, http.StatusUnauthorized, fmt.Sprintf("verification code is incorrect (%d attempts left)", attemptsLeft))
		return
	}

	var u user
	query := `
		INSERT INTO users(email,username,password_hash,display_name,email_verified_at)
		VALUES($1,$2,$3,$4,NOW())`
	if pending.EmailOnly {
		query += ` ON CONFLICT (email) DO UPDATE SET email_verified_at=NOW()`
	}
	query += ` RETURNING id,email,username,display_name,created_at`
	err = s.db.QueryRow(r.Context(), query,
		pending.Email, pending.Username, pending.PasswordHash, pending.DisplayName,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			httpx.Error(w, http.StatusConflict, "email or username already registered; request a new code")
		} else {
			httpx.Error(w, http.StatusInternalServerError, "unable to complete verification; request a new code")
		}
		return
	}

	status := http.StatusCreated
	if pending.EmailOnly {
		status = http.StatusOK
	}
	s.startSession(w, r, u, status)
}

func (s *server) registerResend(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Token string `json:"token"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	token := strings.TrimSpace(body.Token)
	if !tokenRE.MatchString(token) {
		httpx.Error(w, http.StatusBadRequest, "invalid verification token")
		return
	}
	if strings.TrimSpace(s.resendKey) == "" || strings.TrimSpace(s.emailFrom) == "" {
		log.Printf("resend signup email unavailable: RESEND_API_KEY or CHATNET_EMAIL_FROM is not configured")
		httpx.Error(w, http.StatusServiceUnavailable, "Dịch vụ gửi mã OTP chưa được cấu hình. Vui lòng liên hệ quản trị viên.")
		return
	}
	if !s.allow(w, r, "signup-resend-token", token, 3, 10*time.Minute) {
		return
	}
	if !s.allow(w, r, "signup-resend-ip", clientIP(r, s.trustedProxies), 10, 10*time.Minute) {
		return
	}

	pending, _, ok, err := s.loadPending(r.Context(), token)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "verification unavailable")
		return
	}
	if !ok {
		httpx.Error(w, http.StatusGone, "verification request expired")
		return
	}

	code, err := newOTP()
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "unable to create verification code")
		return
	}
	oldHash := pending.CodeHash
	pending.CodeHash = s.otpHash(token, code)
	pending.VerificationAt = time.Now().UnixMilli()
	ok, err = s.replacePending(r.Context(), token, oldHash, pending)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "verification unavailable")
		return
	}
	if !ok {
		httpx.Error(w, http.StatusGone, "verification request expired or changed")
		return
	}

	if err := s.sendOTP(r.Context(), pending.Email, token, code); err != nil {
		log.Printf("resend signup email failed: %v", err)
		httpx.Error(w, http.StatusBadGateway, "we could not resend the verification email")
		return
	}

	httpx.JSON(w, http.StatusOK, map[string]any{
		"verificationToken": token,
		"emailMasked":       maskEmail(pending.Email),
		"expiresInSeconds":  int(signupTTL.Seconds()),
	})
}

func (s *server) login(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Email      string  `json:"email"`
		Identifier *string `json:"identifier"`
		Password   string  `json:"password"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	email := strings.ToLower(strings.TrimSpace(body.Email))
	identifier := email
	if body.Identifier != nil {
		identifier = strings.ToLower(strings.TrimSpace(*body.Identifier))
		if email != "" && email != identifier {
			httpx.Error(w, 401, "invalid email or password")
			return
		}
	}
	byEmail := strings.Contains(identifier, "@")
	valid := validEmail(identifier)
	if !byEmail && body.Identifier != nil {
		valid = len(identifier) >= 3 && len(identifier) <= 64 && validUsername(identifier)
	}
	if !valid || len(body.Password) > maxPasswordLength {
		httpx.Error(w, 401, "invalid email or password")
		return
	}
	if !s.allow(w, r, "login-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}
	var u user
	var hash string
	const fields = `SELECT id,email,username,display_name,password_hash,created_at FROM users `
	query := fields + `WHERE email=$1`
	if !byEmail {
		// Refuse ambiguous case-insensitive legacy names rather than selecting an arbitrary account.
		query = fields + `WHERE lower(username)=$1 AND (SELECT count(*) FROM users WHERE lower(username)=$1)=1`
	}
	err := s.db.QueryRow(r.Context(), query, identifier).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &hash, &u.CreatedAt)
	subject := identifier
	if err == nil {
		// Keep the existing email bucket for legacy clients and use it for both aliases.
		subject = strings.ToLower(u.Email)
	}
	if !s.allow(w, r, "login-email", subject, 12, 10*time.Minute) {
		return
	}
	if err != nil || bcrypt.CompareHashAndPassword([]byte(hash), []byte(body.Password)) != nil {
		if err == nil {
			if e := recordSecurityFailure(r.Context(), s.db, u.ID, s.requestSecurityInfo(r)); e != nil {
				log.Print("security history failed login recording unavailable")
			}
		}
		httpx.Error(w, 401, "invalid email or password")
		return
	}
	s.startSession(w, r, u, http.StatusOK, hash)
}

func (s *server) usernameAvailable(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	username := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("username")))
	if len(username) < 3 || len(username) > 64 || !validUsername(username) {
		httpx.Error(w, 400, "invalid username")
		return
	}
	if !s.allow(w, r, "username-available-ip", clientIP(r, s.trustedProxies), 30, time.Minute) {
		return
	}
	var exists bool
	if err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM users WHERE lower(username)=$1)`, username).Scan(&exists); err != nil {
		httpx.Error(w, 503, "username availability unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]bool{"available": !exists})
}

func (s *server) me(w http.ResponseWriter, r *http.Request) {
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	var u user
	if err := s.db.QueryRow(r.Context(), `
		SELECT id,email,username,display_name,created_at FROM users WHERE id=$1`,
		claims.UserID,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt); err != nil {
		httpx.Error(w, http.StatusNotFound, "user not found")
		return
	}
	httpx.JSON(w, http.StatusOK, u)
}

func (s *server) allow(w http.ResponseWriter, r *http.Request, scope,
	subject string, limit int64, window time.Duration) bool {
	ok, _, err := s.limiter.Allow(r.Context(), scope, subject, limit, window)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "rate limiter unavailable")
		return false
	}
	if !ok {
		httpx.Error(w, http.StatusTooManyRequests, "too many attempts; try again later")
		return false
	}
	return true
}

func (s *server) savePending(ctx context.Context, token string, pending pendingSignup, ttl time.Duration) error {
	raw, err := json.Marshal(pending)
	if err != nil {
		return err
	}
	return s.redis.Set(ctx, signupPendingKey(token), raw, ttl).Err()
}

// Comparison, attempt accounting and consumption are atomic, including concurrent resend/verify.
var consumeOTPScript = redis.NewScript(`
local raw = redis.call('GET', KEYS[1])
if not raw then return '-1' end
local pending = cjson.decode(raw)
if pending.codeHash ~= ARGV[1] then
	local attempts = redis.call('INCR', KEYS[2])
	redis.call('PEXPIRE', KEYS[2], redis.call('PTTL', KEYS[1]))
	local remaining = tonumber(ARGV[2]) - attempts
	if remaining <= 0 then
		redis.call('DEL', KEYS[1], KEYS[2])
		return '0'
	end
	return tostring(remaining)
end
redis.call('DEL', KEYS[1], KEYS[2])
return raw
`)

func (s *server) consumeOTP(ctx context.Context, token, code string) (pendingSignup, int, error) {
	result, err := consumeOTPScript.Run(ctx, s.redis,
		[]string{signupPendingKey(token), signupAttemptsKey(token)},
		s.otpHash(token, code), maxOTPAttempts).Text()
	if err != nil {
		return pendingSignup{}, -1, err
	}
	if result == "-1" {
		return pendingSignup{}, -1, nil
	}
	if len(result) == 1 && result[0] >= '0' && result[0] <= '4' {
		return pendingSignup{}, int(result[0] - '0'), nil
	}
	var pending pendingSignup
	err = json.Unmarshal([]byte(result), &pending)
	return pending, -2, err
}

var replacePendingScript = redis.NewScript(`
local raw = redis.call('GET', KEYS[1])
if not raw or cjson.decode(raw).codeHash ~= ARGV[1] then return 0 end
redis.call('SET', KEYS[1], ARGV[2], 'PX', ARGV[3])
if redis.call('EXISTS', KEYS[2]) == 1 then
	redis.call('PEXPIRE', KEYS[2], ARGV[3])
end
return 1
`)

func (s *server) replacePending(ctx context.Context, token, oldHash string, pending pendingSignup) (bool, error) {
	raw, err := json.Marshal(pending)
	if err != nil {
		return false, err
	}
	result, err := replacePendingScript.Run(ctx, s.redis,
		[]string{signupPendingKey(token), signupAttemptsKey(token)},
		oldHash, raw, signupTTL.Milliseconds()).Int()
	return result == 1, err
}

func (s *server) loadPending(ctx context.Context, token string) (pendingSignup, time.Duration, bool, error) {
	if !tokenRE.MatchString(token) {
		return pendingSignup{}, 0, false, nil
	}
	raw, err := s.redis.Get(ctx, signupPendingKey(token)).Bytes()
	if errors.Is(err, redis.Nil) {
		return pendingSignup{}, 0, false, nil
	}
	if err != nil {
		return pendingSignup{}, 0, false, err
	}

	var pending pendingSignup
	if err := json.Unmarshal(raw, &pending); err != nil {
		_ = s.clearPending(ctx, token)
		return pendingSignup{}, 0, false, nil
	}
	ttl, err := s.redis.TTL(ctx, signupPendingKey(token)).Result()
	if err != nil || ttl <= 0 {
		_ = s.clearPending(ctx, token)
		return pendingSignup{}, 0, false, err
	}
	return pending, ttl, true, nil
}

func (s *server) clearPending(ctx context.Context, token string) error {
	return s.redis.Del(ctx, signupPendingKey(token), signupAttemptsKey(token)).Err()
}

func (s *server) sendOTP(ctx context.Context, email, token, code string) error {
	client, err := mailer.New(s.resendKey, s.emailFrom, s.resendBase)
	if err != nil {
		return err
	}

	subject := "Mã xác minh ChatNet của bạn"
	text := "Mã xác minh ChatNet của bạn là " + code + ". Mã hết hạn sau 10 phút. Nếu bạn không yêu cầu mã này, hãy bỏ qua email."
	html := `<div style="font-family:-apple-system,BlinkMacSystemFont,Segoe UI,sans-serif;max-width:520px;margin:auto;padding:32px;color:#172238">` +
		`<div style="font-size:13px;font-weight:800;color:#4b7600">CHATNET</div>` +
		`<h2 style="margin:12px 0">Xác minh email của bạn</h2>` +
		`<p style="color:#667085">Nhập mã 6 chữ số bên dưới để vào tài khoản ChatNet.</p>` +
		`<div style="font-size:36px;font-weight:800;letter-spacing:9px;margin:28px 0;color:#4b7600">` + code + `</div>` +
		`<p style="color:#8a94a6;font-size:14px">Mã hết hạn sau 10 phút. Nếu bạn không yêu cầu mã này, bạn có thể bỏ qua email.</p></div>`

	idempotency := "chatnet-signup-otp-" + token + "-" + s.otpHash(token, code)[:16]
	return client.Send(ctx, mailer.Message{
		To: email, Subject: subject, HTML: html, Text: text,
	}, idempotency)
}

func (s *server) otpHash(token, code string) string {
	sum := sha256.Sum256([]byte(s.otpPepper + "\x00chatnet-signup-email-otp-v1\x00" + token + "\x00" + code))
	return hex.EncodeToString(sum[:])
}

func newOTP() (string, error) {
	value, err := rand.Int(rand.Reader, big.NewInt(1_000_000))
	if err != nil {
		return "", err
	}
	return fmt.Sprintf("%06d", value.Int64()), nil
}

func newUsername() (string, error) {
	var buf [8]byte
	if _, err := rand.Read(buf[:]); err != nil {
		return "", err
	}
	return "user_" + hex.EncodeToString(buf[:]), nil
}

func randomURL(size int) (string, error) {
	buf := make([]byte, size)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return base64.RawURLEncoding.EncodeToString(buf), nil
}

func signupPendingKey(token string) string {
	return "chatnet:signup-verification:" + token
}

func signupAttemptsKey(token string) string {
	return "chatnet:signup-verification-attempts:" + token
}

func validEmail(value string) bool {
	return len(value) <= 254 && emailRE.MatchString(value)
}

func validUsername(value string) bool {
	for _, r := range value {
		switch {
		case r >= 'a' && r <= 'z':
		case r >= '0' && r <= '9':
		case r == '.', r == '_', r == '-':
		default:
			return false
		}
	}
	return true
}

func maskEmail(email string) string {
	parts := strings.SplitN(email, "@", 2)
	if len(parts) != 2 || parts[0] == "" {
		return email
	}
	local := parts[0]
	if len(local) == 1 {
		local = local[:1] + "***"
	} else {
		maskLen := len(local) - 1
		if maskLen > 6 {
			maskLen = 6
		}
		local = local[:1] + strings.Repeat("*", maskLen)
	}
	return local + "@" + parts[1]
}
