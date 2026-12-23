package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestPatchPreflightPreservesOriginPolicy(t *testing.T) {
	for _, origin := range []string{"https://chat.example.com", "https://other.example.org"} {
		t.Run(origin, func(t *testing.T) {
			request := httptest.NewRequest(http.MethodOptions, "/api/posts/1", nil)
			request.Header.Set("Origin", origin)
			request.Header.Set("Access-Control-Request-Method", http.MethodPatch)
			response := httptest.NewRecorder()
			cors(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
				t.Fatal("preflight reached backend")
			})).ServeHTTP(response, request)
			if response.Code != http.StatusNoContent || response.Header().Get("Access-Control-Allow-Origin") != "*" {
				t.Fatalf("origin policy changed: %d %q", response.Code, response.Header().Get("Access-Control-Allow-Origin"))
			}
			if !strings.Contains(","+response.Header().Get("Access-Control-Allow-Methods")+",", ",PATCH,") {
				t.Fatal("PATCH is not allowed")
			}
			if response.Header().Get("Access-Control-Allow-Credentials") != "" {
				t.Fatal("wildcard CORS must not enable credentials")
			}
		})
	}
}

func TestFeedIdempotencyCORS(t *testing.T) {
	called := false
	handler := cors(http.HandlerFunc(func(http.ResponseWriter, *http.Request) {
		called = true
	}))
	request := httptest.NewRequest(http.MethodOptions, "/api/posts", nil)
	request.Header.Set("Origin", "https://chat.example.com")
	request.Header.Set("Access-Control-Request-Method", http.MethodPost)
	request.Header.Set("Access-Control-Request-Headers", "authorization,content-type,idempotency-key,if-none-match")
	response := httptest.NewRecorder()
	handler.ServeHTTP(response, request)
	if called || response.Code != http.StatusNoContent {
		t.Fatalf("unexpected preflight: called=%v status=%d", called, response.Code)
	}
	if !strings.Contains(strings.ToLower(response.Header().Get("Access-Control-Allow-Headers")), "if-none-match") || !strings.Contains(response.Header().Get("Access-Control-Expose-Headers"), "ETag") || !strings.Contains(response.Header().Get("Access-Control-Expose-Headers"), "X-Offline-Expires-At") {
		t.Fatal("missing offline cache CORS headers")
	}
	if !strings.Contains(strings.ToLower(response.Header().Get("Access-Control-Allow-Headers")), "idempotency-key") {
		t.Fatal("missing Idempotency-Key preflight allowance")
	}
}
