package main

import (
	"context"
	"encoding/json"
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type server struct {
	db        *pgxpool.Pool
	ai        openAIProvider
	jwtSecret string
	redis     *redis.Client
}

func main() {
	ctx := context.Background()

	db, err := database.Open(ctx, config.Env("DATABASE_URL", "postgres://chatnet:chatnet@localhost:5432/chatnet?sslmode=disable"))
	if err != nil {
		log.Fatal(err)
	}
	defer db.Close()

	var cache *redis.Client
	candidate, err := redisx.Open(ctx)
	if err != nil {
		log.Printf("translation cache disabled: %v", err)
	} else {
		cache = candidate
		defer cache.Close()
	}

	s := &server{
		db: db,
		ai: openAIProvider{
			apiKey:     config.Env("AI_API_KEY", ""),
			baseURL:    strings.TrimRight(config.Env("AI_BASE_URL", ""), "/"),
			model:      config.Env("AI_MODEL", ""),
			apiStyle:   strings.ToLower(firstEnvDefault("auto", "AI_API_STYLE")),
			provider:   firstEnvDefault("custom", "AI_PROVIDER"),
			authHeader: firstEnvDefault("Authorization", "AI_AUTH_HEADER"),
			authScheme: firstEnvDefault("Bearer", "AI_AUTH_SCHEME"),
			client:     &http.Client{Timeout: 30 * time.Second},
		},
		jwtSecret: config.Env("JWT_SECRET", "dev-secret-change-me"),
		redis:     cache,
	}
	if _, err := authx.InstallJWTRotationFromEnv(config.Env, s.jwtSecret, log.Printf); err != nil {
		log.Fatalf("jwt rotation: %v", err)
	}

	switch s.ai.apiStyle {
	case "auto", "responses", "chat_completions":
	default:
		log.Printf("invalid AI_API_STYLE=%q; falling back to auto", s.ai.apiStyle)
		s.ai.apiStyle = "auto"
	}

	port := config.Env("PORT", "8084")
	log.Printf("translate service listening on :%s provider=%s model=%s style=%s", port, s.ai.provider, s.ai.model, s.ai.apiStyle)
	log.Fatal(http.ListenAndServe(":"+port, s.routes()))
}

// routes maps every endpoint. /health/provider makes a real provider call and
// is not exposed by the gateway; keep it internal.
func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		status := "ok"
		if !s.ai.info().configured {
			status = "missing_ai_config"
		}
		httpx.JSON(w, http.StatusOK, map[string]string{
			"status":   status,
			"service":  "translate",
			"provider": s.ai.provider,
			"model":    s.ai.model,
			"apiStyle": s.ai.apiStyle,
		})
	})
	mux.HandleFunc("GET /health/provider", s.providerHealth)
	mux.Handle("POST /api/translate", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.translate)))
	mux.Handle("POST /api/i18n/bundle", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.translateUIBundle)))
	return mux
}

// translationRetryAfter is the Retry-After hint for 429 answers, matching
// the one-minute quota window.
const translationRetryAfter = "60"

func translationErrorStatus(err error) int {
	switch err {
	case errMessageNotFound:
		return http.StatusNotFound
	case errTranslationNotConfigured, errTranslationQuotaDown:
		return http.StatusServiceUnavailable
	case errTranslationProvider:
		return http.StatusBadGateway
	case errTranslationRateLimited, errProviderRateLimited:
		return http.StatusTooManyRequests
	}
	return http.StatusBadRequest
}

func writeTranslationError(w http.ResponseWriter, err error) {
	status := translationErrorStatus(err)
	if status == http.StatusTooManyRequests {
		w.Header().Set("Retry-After", translationRetryAfter)
	}
	httpx.Error(w, status, err.Error())
}

func (s *server) providerHealth(w http.ResponseWriter, r *http.Request) {
	if !s.ai.info().configured {
		httpx.JSON(w, http.StatusServiceUnavailable, map[string]string{
			"status":   "missing_ai_config",
			"provider": s.ai.provider,
			"model":    s.ai.model,
		})
		return
	}

	value, style, err := completeTranslation(r.Context(), &s.ai, "Hello", "vi")
	if err != nil {
		log.Printf("provider health failed provider=%s model=%s: %v", s.ai.provider, s.ai.model, err)
		httpx.JSON(w, http.StatusBadGateway, map[string]string{
			"status":   "error",
			"provider": s.ai.provider,
			"model":    s.ai.model,
			"apiStyle": style,
		})
		return
	}

	if strings.TrimSpace(value) == "" {
		httpx.JSON(w, http.StatusBadGateway, map[string]string{
			"status":   "empty_response",
			"provider": s.ai.provider,
			"model":    s.ai.model,
			"apiStyle": style,
		})
		return
	}

	httpx.JSON(w, http.StatusOK, map[string]string{
		"status":   "ok",
		"provider": s.ai.provider,
		"model":    s.ai.model,
		"apiStyle": style,
	})
}

func (s *server) translate(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())

	var body translateInput
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	result, err := s.translation().translate(r.Context(), claims.UserID, body)
	if err != nil {
		writeTranslationError(w, err)
		return
	}

	payload := map[string]string{
		"translatedText": result.text,
		"provider":       result.provider,
		"model":          result.model,
		"cache":          result.cache,
	}
	if result.cache == "miss" {
		payload["apiStyle"] = result.style
	}
	httpx.JSON(w, http.StatusOK, payload)
}

func firstEnv(keys ...string) string {
	for _, key := range keys {
		if value := strings.TrimSpace(config.Env(key, "")); value != "" {
			return value
		}
	}
	return ""
}

func firstEnvDefault(fallback string, keys ...string) string {
	if value := firstEnv(keys...); value != "" {
		return value
	}
	return fallback
}
