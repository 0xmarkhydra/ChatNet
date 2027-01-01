package main

import (
	"context"
	"encoding/json"
	"log"
	"net/http"
	"net/http/httputil"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"time"

	"chatnet/internal/config"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	authURL := config.Env("AUTH_URL", "http://localhost:8081")
	chatURL := config.Env("CHAT_URL", "http://localhost:8082")
	feedURL := config.Env("FEED_URL", "http://localhost:8083")
	translateURL := config.Env("TRANSLATE_URL", "http://localhost:8084")
	callURL := config.Env("CALL_URL", "http://localhost:8085")

	authProxy := mustProxy(authURL)
	chatProxy := mustProxy(chatURL)
	feedProxy := mustProxy(feedURL)
	translateProxy := mustProxy(translateURL)
	callProxy := mustProxy(callURL)

	healthClient := healthProbeClient()
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/health", upstreamHealth(healthClient, map[string]string{
		"auth": authURL + "/health", "chat": chatURL + "/health",
		"feed": feedURL + "/health", "translate": translateURL + "/health",
		"call": callURL + "/health",
	}))
	mux.HandleFunc("GET /ready", upstreamReadiness(healthClient, []string{authURL, chatURL, feedURL, translateURL, callURL}))
	mux.Handle("GET /__chatnet_copy_image", mediax.ClipboardImageHandler(nil))
	mux.Handle("/api/auth/", authProxy)
	mux.Handle("GET /api/link-preview", chatProxy)
	mux.Handle("/api/messages", chatProxy)
	mux.Handle("/api/messages/", chatProxy)
	mux.Handle("/api/events", chatProxy)
	mux.Handle("/api/push/", chatProxy)
	mux.Handle("/api/media/", chatProxy)
	mux.Handle("/api/profile", chatProxy)
	mux.Handle("/api/profile/", chatProxy)
	mux.Handle("/api/users/", chatProxy)
	mux.Handle("/api/users/search", chatProxy)
	mux.Handle("/api/users/suggestions", chatProxy)
	mux.Handle("/api/users/nearby", chatProxy)
	mux.Handle("/api/friends", chatProxy)
	mux.Handle("/api/v1/entities/friends", chatProxy)
	mux.Handle("/api/v1/entities/friends/requests", chatProxy)
	mux.Handle("/api/friends/", chatProxy)
	mux.Handle("/api/contacts", chatProxy)
	mux.Handle("/api/contacts/", chatProxy)
	mux.Handle("/api/privacy", chatProxy)
	mux.Handle("/api/preferences", chatProxy)
	mux.Handle("/api/preferences/", chatProxy)
	mux.Handle("/api/conversation-categories", chatProxy)
	mux.Handle("/api/conversation-categories/", chatProxy)
	mux.Handle("/api/conversations", chatProxy)
	mux.Handle("/api/conversations/", chatProxy)
	mux.Handle("/api/group-invites/", chatProxy)
	mux.Handle("/api/groups/", chatProxy)
	mux.Handle("/api/chat/", chatProxy)
	mux.Handle("/api/stickers/", chatProxy)
	mux.Handle("/api/chat-lock", chatProxy)
	mux.Handle("/api/chat-lock/", chatProxy)
	mux.Handle("/api/places/saved", chatProxy)
	mux.Handle("/api/places/saved/", chatProxy)
	mux.Handle("/api/calls", callProxy)
	mux.Handle("/api/calls/", callProxy)
	mux.Handle("/api/translate", translateProxy)
	mux.Handle("/api/translate/history", translateProxy)
	mux.Handle("/api/translate/history/", translateProxy)
	mux.Handle("/api/i18n/", translateProxy)
	mux.Handle("/api/posts", feedProxy)
	mux.Handle("/api/posts/", feedProxy)
	mux.Handle("/api/feed/", feedProxy)
	mux.Handle("/api/stories", feedProxy)
	mux.Handle("/api/stories/", feedProxy)
	mux.Handle("/api/marketplace/", feedProxy)
	mux.Handle("/api/v1/entities/users/batch", chatProxy)
	mux.Handle("/api/v1/entities/contacts", chatProxy)

	if staticDir := strings.TrimSpace(os.Getenv("STATIC_DIR")); staticDir != "" {
		mux.Handle("/", spaHandler(staticDir))
	}

	port := config.Env("PORT", "8080")
	server := &http.Server{
		Addr:              ":" + port,
		Handler:           httpx.RequestID(securityHeaders(cors(mux))),
		ReadHeaderTimeout: 5 * time.Second,
	}
	log.Printf("gateway listening on :%s", port)
	return httpx.RunServer(server)
}

func healthProbeClient() *http.Client {
	return &http.Client{
		Timeout: 1200 * time.Millisecond,
		// Probe the configured service itself, not a redirect destination.
		CheckRedirect: func(*http.Request, []*http.Request) error {
			return http.ErrUseLastResponse
		},
	}
}

func upstreamReadiness(client *http.Client, upstreams []string) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		ctx, cancel := context.WithTimeout(r.Context(), time.Second)
		defer cancel()
		for _, base := range upstreams {
			req, err := http.NewRequestWithContext(ctx, http.MethodGet, strings.TrimRight(base, "/")+"/ready", nil)
			if err != nil {
				httpx.JSON(w, 503, map[string]string{"status": "unavailable"})
				return
			}
			resp, err := client.Do(req)
			if err != nil {
				httpx.JSON(w, 503, map[string]string{"status": "unavailable"})
				return
			}
			resp.Body.Close()
			if resp.StatusCode != 200 {
				httpx.JSON(w, 503, map[string]string{"status": "unavailable"})
				return
			}
		}
		httpx.JSON(w, 200, map[string]string{"status": "ready"})
	}
}

func upstreamHealth(client *http.Client, endpoints map[string]string) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		type result struct {
			name string
			ok   bool
		}
		// There are five configured upstreams. Start each probe once and collect
		// all outcomes, so independently slow components do not extend one another.
		results := make(chan result, len(endpoints))
		for name, endpoint := range endpoints {
			go func() {
				results <- result{name: name, ok: healthy(r.Context(), client, endpoint)}
			}()
		}
		components := make(map[string]bool, len(endpoints))
		status, code := "ok", http.StatusOK
		for range endpoints {
			outcome := <-results
			components[outcome.name] = outcome.ok
			if !outcome.ok {
				status, code = "degraded", http.StatusServiceUnavailable
			}
		}
		writeJSON(w, code, map[string]any{
			"status": status, "service": "backend", "components": components,
		})
	}
}

func healthy(ctx context.Context, client *http.Client, endpoint string) bool {
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, endpoint, nil)
	if err != nil {
		return false
	}
	resp, err := client.Do(req)
	if err != nil {
		return false
	}
	defer resp.Body.Close()
	return resp.StatusCode >= 200 && resp.StatusCode < 300
}

func mustProxy(rawURL string) *httputil.ReverseProxy {
	target, err := url.Parse(rawURL)
	if err != nil {
		log.Fatal("invalid upstream URL")
	}
	proxy := httputil.NewSingleHostReverseProxy(target)
	proxy.FlushInterval = -1
	proxy.ModifyResponse = func(response *http.Response) error {
		response.Header.Del("X-Request-ID")
		if response.StatusCode >= 500 && response.Request != nil {
			log.Printf("upstream failure status=%d request_id=%s", response.StatusCode, response.Request.Header.Get("X-Request-ID"))
		}
		return nil
	}
	proxy.ErrorHandler = func(w http.ResponseWriter, r *http.Request, _ error) {
		log.Printf("upstream unavailable request_id=%s", r.Header.Get("X-Request-ID"))
		writeJSON(w, http.StatusBadGateway, map[string]string{"error": "service unavailable"})
	}
	return proxy
}

func spaHandler(staticDir string) http.Handler {
	fileServer := http.FileServer(http.Dir(staticDir))
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		requested := strings.TrimPrefix(filepath.Clean(r.URL.Path), string(filepath.Separator))
		candidate := filepath.Join(staticDir, requested)
		if info, err := os.Stat(candidate); err == nil && !info.IsDir() {
			fileServer.ServeHTTP(w, r)
			return
		}
		http.ServeFile(w, r, filepath.Join(staticDir, "index.html"))
	})
}

func cors(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Access-Control-Allow-Origin", "*")
		w.Header().Set("Access-Control-Allow-Headers", "Authorization, Content-Type, X-ChatNet-Relay-Token, Idempotency-Key, X-Request-ID, If-None-Match")
		w.Header().Set("Access-Control-Expose-Headers", "X-Request-ID, ETag, X-Offline-Expires-At")
		w.Header().Set("Access-Control-Allow-Methods", "GET,POST,PUT,PATCH,DELETE,OPTIONS")
		if r.Method == http.MethodOptions {
			w.WriteHeader(http.StatusNoContent)
			return
		}
		next.ServeHTTP(w, r)
	})
}

func writeJSON(w http.ResponseWriter, status int, value any) {
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(value)
}
