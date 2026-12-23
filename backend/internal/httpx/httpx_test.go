package httpx

import (
	"encoding/hex"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestRequestID(t *testing.T) {
	for _, input := range []string{"", "secret\nforged", strings.Repeat("z", 32), strings.Repeat("a", 32)} {
		t.Run(input, func(t *testing.T) {
			var forwarded string
			handler := RequestID(http.HandlerFunc(func(_ http.ResponseWriter, r *http.Request) {
				forwarded = r.Header.Get("X-Request-ID")
			}))
			request := httptest.NewRequest(http.MethodGet, "/", nil)
			request.Header.Set("X-Request-ID", input)
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if _, err := hex.DecodeString(forwarded); err != nil || len(forwarded) != 32 {
				t.Fatalf("invalid request ID %q", forwarded)
			}
			if response.Header().Get("X-Request-ID") != forwarded {
				t.Fatal("response and forwarded request IDs differ")
			}
			if (input == strings.Repeat("a", 32)) != (forwarded == input) {
				t.Fatal("unexpected request ID reuse")
			}
		})
	}
}

func TestCORSPreflight(t *testing.T) {
	for _, method := range []string{http.MethodPut, http.MethodDelete, http.MethodPost} {
		t.Run(method, func(t *testing.T) {
			called := false
			handler := CORS(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
				called = true
			}))
			request := httptest.NewRequest(http.MethodOptions, "/api/push/subscription", nil)
			request.Header.Set("Origin", "https://chat.example.com")
			request.Header.Set("Access-Control-Request-Method", method)
			request.Header.Set("Access-Control-Request-Headers", "authorization,content-type,idempotency-key,if-none-match")
			response := httptest.NewRecorder()
			handler.ServeHTTP(response, request)
			if called || response.Code != http.StatusNoContent {
				t.Fatalf("preflight reached handler or failed: called=%v status=%d", called, response.Code)
			}
			if !strings.Contains(strings.ToLower(response.Header().Get("Access-Control-Allow-Headers")), "if-none-match") || !strings.Contains(response.Header().Get("Access-Control-Expose-Headers"), "ETag") || !strings.Contains(response.Header().Get("Access-Control-Expose-Headers"), "X-Offline-Expires-At") {
				t.Fatal("missing offline cache CORS headers")
			}
			if !strings.Contains(strings.ToLower(response.Header().Get("Access-Control-Allow-Headers")), "idempotency-key") {
				t.Fatal("missing Idempotency-Key preflight allowance")
			}
			if !strings.Contains(response.Header().Get("Access-Control-Allow-Methods"), method) {
				t.Fatalf("missing allowed method %s", method)
			}
		})
	}
}
