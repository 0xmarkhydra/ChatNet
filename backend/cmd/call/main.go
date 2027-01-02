package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strings"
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

const (
	liveKitTokenTTL = 5 * time.Minute
	cryptoRelayTTL  = 2 * time.Hour
	ringTimeout     = 75 * time.Second
	// Cap simultaneous media participants to bound fan-out and E2EE key distribution.
	// Larger groups can still invite all eligible members; the first 32 may join.
	maxCallParticipants = 32
)

type server struct {
	db               *pgxpool.Pool
	redis            *redis.Client
	jwtSecret        string
	liveKitURL       string
	liveKitAPIKey    string
	liveKitAPISecret string
	webURL           string
	chatURL          string
	push             *onesignalx.Client
	limiter          ratelimit.Limiter
	// revocations is nil in production; revocationStore() then uses db.
	revocations revocationStore
}

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	ctx := context.Background()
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

	s := &server{
		db:               db,
		redis:            rdb,
		jwtSecret:        config.Env("JWT_SECRET", "dev-secret-change-me"),
		liveKitURL:       strings.TrimSpace(config.Env("LIVEKIT_URL", "")),
		liveKitAPIKey:    strings.TrimSpace(config.Env("LIVEKIT_API_KEY", "")),
		liveKitAPISecret: strings.TrimSpace(config.Env("LIVEKIT_API_SECRET", "")),
		webURL:           strings.TrimRight(config.Env("CHATNET_WEB_URL", "https://chat.codelocal.cloud"), "/"),
		chatURL:          strings.TrimSpace(config.Env("CHAT_URL", "http://127.0.0.1:8082")),
		push:             onesignalx.New(config.Env("ONESIGNAL_APP_ID", ""), config.Env("ONESIGNAL_REST_API_KEY", "")),
	}
	if _, err := authx.InstallJWTRotationFromEnv(config.Env, s.jwtSecret, log.Printf); err != nil {
		return fmt.Errorf("jwt rotation: %w", err)
	}
	s.limiter.Redis = rdb

	port := config.Env("PORT", "8085")
	httpServer := &http.Server{
		Addr:              ":" + port,
		Handler:           s.routes(),
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       15 * time.Second,
		WriteTimeout:      15 * time.Second,
		IdleTimeout:       60 * time.Second,
	}
	log.Printf("call service listening on :%s", port)
	return httpx.RunServer(httpServer, s.reapExpiredCalls, s.runCallbackReminders, s.processCallRevocations, diagnoseGeminiLiveOnBoot, database.ObservePool("call", db), redisx.ObservePool("call", "regular", rdb))
}

// routes maps every endpoint; session-protected ones validate the cached
// session before the handler runs.
func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	session := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.HandleFunc("GET /ready", httpx.Ready(s.db, s.redis))
	mux.HandleFunc("GET /health", s.health)
	mux.Handle("POST /api/calls", session(s.createCall))
	mux.Handle("GET /api/calls/current", session(s.currentCalls))
	mux.Handle("GET /api/calls/history", session(s.callHistory))
	mux.Handle("GET /api/calls/{id}", session(s.getCall))
	mux.Handle("GET /api/calls/{id}/participants", session(s.listParticipants))
	mux.Handle("POST /api/calls/{id}/join", session(s.joinCall))
	mux.Handle("POST /api/calls/{id}/invite", session(s.inviteCall))
	mux.Handle("GET /api/calls/translation/languages", session(s.callTranslationLanguages))
	mux.Handle("GET /api/calls/translation/settings", session(s.getCallTranslationSettings))
	mux.Handle("PUT /api/calls/translation/settings", session(s.putCallTranslationSettings))
	mux.Handle("GET /api/calls/{id}/translation-consent", session(s.getCallTranslationConsent))
	mux.Handle("POST /api/calls/{id}/translation-consent", session(s.setCallTranslationConsent))
	mux.Handle("POST /api/calls/{id}/translation-session", session(s.createCallTranslationSession))
	mux.HandleFunc("GET /api/calls/{id}/translation-stream", s.streamCallTranslation)
	mux.Handle("POST /api/calls/interpretation/session", session(s.createInterpretationSession))
	mux.HandleFunc("GET /api/calls/interpretation/stream", s.streamInterpretation)
	mux.Handle("POST /api/calls/{id}/decline", session(s.declineCall))
	mux.Handle("PUT /api/calls/{id}/reminder", session(s.putCallbackReminder))
	mux.Handle("DELETE /api/calls/{id}/reminder", session(s.deleteCallbackReminder))
	mux.Handle("POST /api/calls/{id}/leave", session(s.leaveCall))
	mux.Handle("POST /api/calls/{id}/end", session(s.endCall))
	mux.Handle("POST /api/calls/{id}/e2ee/public-key", session(s.putPublicKey))
	mux.Handle("GET /api/calls/{id}/e2ee/public-keys", session(s.listPublicKeys))
	mux.Handle("POST /api/calls/{id}/e2ee/envelopes", session(s.putEnvelope))
	mux.Handle("GET /api/calls/{id}/e2ee/envelope", session(s.getEnvelope))
	return mux
}

func (s *server) health(w http.ResponseWriter, _ *http.Request) {
	configured := s.liveKitConfigured()
	httpx.JSON(w, http.StatusOK, map[string]any{
		"status":            "ok",
		"service":           "call",
		"ready":             configured,
		"livekitConfigured": configured,
	})
}

func (s *server) allow(w http.ResponseWriter, r *http.Request, scope string, userID int64, limit int64, window time.Duration) bool {
	allowed, _, err := s.limiter.Allow(r.Context(), scope, fmt.Sprintf("u:%d", userID), limit, window)
	if err != nil {
		log.Printf("call rate limiter failed scope=%s user=%d: %v", scope, userID, err)
		httpx.Error(w, http.StatusServiceUnavailable, "call service temporarily unavailable")
		return false
	}
	if !allowed {
		w.Header().Set("Retry-After", fmt.Sprintf("%d", int(window.Seconds())))
		httpx.Error(w, http.StatusTooManyRequests, "too many call requests")
		return false
	}
	return true
}

func secureID(prefix string, size int) (string, error) {
	if size < 16 {
		return "", errors.New("secure id requires at least 128 bits")
	}
	buf := make([]byte, size)
	if _, err := rand.Read(buf); err != nil {
		return "", err
	}
	return prefix + hex.EncodeToString(buf), nil
}

func validOpaqueID(value, prefix string) bool {
	if !strings.HasPrefix(value, prefix) {
		return false
	}
	raw := strings.TrimPrefix(value, prefix)
	if len(raw) != 32 {
		return false
	}
	_, err := hex.DecodeString(raw)
	return err == nil
}
