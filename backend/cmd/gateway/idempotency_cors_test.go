package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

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
