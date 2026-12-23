package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestRoutesRequireSession(t *testing.T) {
	mux := (&server{jwtSecret: "routes-test-secret"}).routes()
	for _, route := range []struct{ method, path string }{
		{http.MethodPost, "/api/calls"},
		{http.MethodGet, "/api/calls/current"},
		{http.MethodGet, "/api/calls/history"},
		{http.MethodGet, "/api/calls/call_1"},
		{http.MethodGet, "/api/calls/call_1/participants"},
		{http.MethodPost, "/api/calls/call_1/join"},
		{http.MethodGet, "/api/calls/translation/languages"},
		{http.MethodGet, "/api/calls/call_1/translation-consent"},
		{http.MethodPost, "/api/calls/call_1/translation-consent"},
		{http.MethodPost, "/api/calls/call_1/translation-session"},
		{http.MethodPost, "/api/calls/interpretation/session"},
		{http.MethodPost, "/api/calls/call_1/decline"},
		{http.MethodPost, "/api/calls/call_1/leave"},
		{http.MethodPost, "/api/calls/call_1/end"},
		{http.MethodPost, "/api/calls/call_1/e2ee/public-key"},
		{http.MethodGet, "/api/calls/call_1/e2ee/public-keys"},
		{http.MethodPost, "/api/calls/call_1/e2ee/envelopes"},
		{http.MethodGet, "/api/calls/call_1/e2ee/envelope"},
	} {
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, httptest.NewRequest(route.method, route.path, nil))
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s without a session = %d, want 401", route.method, route.path, rec.Code)
		}
	}
}

func TestServiceRoutesDoNotConflict(t *testing.T) {
	// Register the actual service mux, including routes constructed in loops.
	mux := (&server{}).routes()
	_, pattern := mux.Handler(httptest.NewRequest(http.MethodGet, "/health", nil))
	if pattern != "GET /health" {
		t.Fatalf("health route missing: %q", pattern)
	}
}
