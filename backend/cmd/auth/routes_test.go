package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
)

func TestRoutesProtectSessionEndpoints(t *testing.T) {
	mux := (&server{jwtSecret: "routes-test-secret"}).routes()
	for _, route := range []struct{ method, path string }{
		{http.MethodPost, "/api/auth/e2ee/challenge"},
		{http.MethodPost, "/api/auth/e2ee/devices"},
		{http.MethodPost, "/api/auth/e2ee/devices/7/revoke"},
		{http.MethodGet, "/api/auth/e2ee/devices"},
		{http.MethodPost, "/api/auth/e2ee/key-packages"},
		{http.MethodPost, "/api/auth/e2ee/key-packages/claim"},
		{http.MethodGet, "/api/auth/e2ee/users/7/devices"},
		{http.MethodGet, "/api/auth/me"},
		{http.MethodGet, "/api/auth/session/status"},
	} {
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, httptest.NewRequest(route.method, route.path, nil))
		if rec.Code != http.StatusUnauthorized {
			t.Errorf("%s %s without a session = %d, want 401", route.method, route.path, rec.Code)
		}
	}
}

func TestRoutesRegisterPublicEndpoints(t *testing.T) {
	mux := (&server{}).routes()
	for _, pattern := range []string{
		"GET /health",
		"POST /api/auth/register/start", "POST /api/auth/register/verify", "POST /api/auth/register/resend",
		"POST /api/auth/email/start", "POST /api/auth/email/verify", "POST /api/auth/email/resend",
		"POST /api/auth/login", "POST /api/auth/refresh", "POST /api/auth/logout",
		"POST /api/auth/sessions/list", "POST /api/auth/sessions/revoke", "POST /api/auth/sessions/revoke-others",
	} {
		req := httptest.NewRequest(http.MethodGet, "/", nil)
		req.Method, req.URL.Path, _ = strings.Cut(pattern, " ")
		if _, matched := mux.Handler(req); matched != pattern {
			t.Errorf("route %q matched %q", pattern, matched)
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
