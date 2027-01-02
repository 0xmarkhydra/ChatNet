package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"log"
	"net/http"
	"net/netip"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"chatnet/internal/ratelimit"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type server struct {
	db        *pgxpool.Pool
	redis     *redis.Client
	limiter   ratelimit.Limiter
	jwtSecret string
	totpKey   []byte
	otpPepper string
	// otpRotation keeps codes sent before an OTP_PEPPER rotation verifiable.
	otpRotation    authx.SecretRotation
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
	jwtRotation, err := authx.InstallJWTRotationFromEnv(config.Env, s.jwtSecret, log.Printf)
	if err != nil {
		return fmt.Errorf("jwt rotation: %w", err)
	}
	if s.otpRotation, err = otpPepperRotation(config.Env, jwtRotation); err != nil {
		return fmt.Errorf("otp pepper rotation: %w", err)
	}

	workerCtx, stopWorker := context.WithCancel(ctx)
	workerDone := make(chan struct{})
	go func() { defer close(workerDone); s.runSecurityHistoryCleanup(workerCtx) }()
	defer func() { stopWorker(); <-workerDone }()

	port := config.Env("PORT", "8081")
	log.Printf("auth service listening on :%s", port)
	return httpx.RunServer(&http.Server{Addr: ":" + port, Handler: s.routes()}, database.ObservePool("auth", db), redisx.ObservePool("auth", "regular", rdb))
}

// routes maps every public auth endpoint; session-protected ones validate the
// cached session before the handler runs.
func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	session := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.HandleFunc("GET /ready", httpx.Ready(s.db, s.redis))
	mux.HandleFunc("GET /health", s.health)
	mux.HandleFunc("POST /api/auth/testflight", s.inviteTester)
	mux.HandleFunc("POST /api/auth/register/start", s.registerStart)
	mux.HandleFunc("POST /api/auth/register/verify", s.registerVerify)
	mux.HandleFunc("POST /api/auth/register/resend", s.registerResend)
	mux.HandleFunc("POST /api/auth/email/start", s.registerStart)
	mux.HandleFunc("POST /api/auth/email/verify", s.registerVerify)
	mux.HandleFunc("POST /api/auth/email/resend", s.registerResend)
	mux.HandleFunc("POST /api/auth/login", s.login)
	s.registerQRLogin(mux)
	mux.HandleFunc("POST /api/auth/2fa/verify", s.twoFactorVerify)
	mux.Handle("GET /api/auth/2fa", session(s.twoFactorStatus))
	mux.HandleFunc("GET /api/auth/username-available", s.usernameAvailable)
	mux.HandleFunc("POST /api/auth/password/forgot", s.forgotPassword)
	mux.HandleFunc("POST /api/auth/password/reset", s.resetPassword)
	mux.Handle("GET /api/auth/password", session(s.getPasswordStatus))
	mux.Handle("POST /api/auth/password/code", session(s.sendPasswordChangeCode))
	mux.Handle("PUT /api/auth/password", session(s.putPassword))
	mux.Handle("POST /api/auth/2fa/setup", session(s.twoFactorSetup))
	mux.Handle("POST /api/auth/2fa/enable", session(s.twoFactorEnable))
	mux.Handle("POST /api/auth/2fa/recovery-codes", session(s.twoFactorRecovery))
	mux.Handle("POST /api/auth/2fa/disable", session(s.twoFactorDisable))
	mux.HandleFunc("POST /api/auth/refresh", s.refresh)
	mux.HandleFunc("POST /api/auth/logout", s.logout)
	mux.HandleFunc("POST /api/auth/sessions/list", s.listSessions)
	mux.HandleFunc("POST /api/auth/sessions/revoke", s.revokeSession)
	mux.HandleFunc("POST /api/auth/sessions/revoke-others", s.revokeOtherSessions)
	mux.Handle("GET /api/auth/security/history", session(s.securityHistory))
	mux.Handle("POST /api/auth/e2ee/challenge", session(s.newE2EEChallenge))
	mux.Handle("POST /api/auth/e2ee/devices", session(s.registerE2EEDevice))
	mux.Handle("POST /api/auth/e2ee/devices/{deviceId}/revoke", session(s.revokeE2EEDevice))
	mux.Handle("GET /api/auth/e2ee/devices", session(s.listE2EEDevices))
	mux.Handle("POST /api/auth/e2ee/key-packages", session(s.publishE2EEKeyPackage))
	mux.Handle("POST /api/auth/e2ee/key-packages/claim", session(s.claimE2EEKeyPackage))
	mux.Handle("GET /api/auth/e2ee/users/{userId}/devices", session(s.listE2EEDevices))
	mux.Handle("GET /api/auth/me", session(s.me))
	// Lightweight auth check: the middleware validates sid via Redis without
	// reloading the user profile or rotating a refresh token.
	mux.Handle("GET /api/auth/session/status", session(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		w.WriteHeader(http.StatusNoContent)
	}))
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
