package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

// The core feed APIs need a session; this pins that while handlers move
// between files.
func TestRoutesRequireSession(t *testing.T) {
	mux := (&server{jwtSecret: "routes-test-secret"}).routes()
	for _, route := range []struct{ method, path string }{
		{http.MethodPost, "/api/posts/nearby"},
		{http.MethodPut, "/api/feed/topics/merge"},
		{http.MethodGet, "/api/feed/topics"},
		{http.MethodGet, "/api/feed/topics/onboarding"},
		{http.MethodPut, "/api/feed/topics/onboarding"},
		{http.MethodPut, "/api/feed/topics/preference"},
		{http.MethodDelete, "/api/feed/topics/preference"},
		{http.MethodGet, "/api/posts"},
		{http.MethodGet, "/api/posts/1"},
		{http.MethodPatch, "/api/posts/1"},
		{http.MethodDelete, "/api/posts/1"},
		{http.MethodPost, "/api/posts/1/save"},
		{http.MethodPatch, "/api/posts/1/comments/1"},
		{http.MethodDelete, "/api/posts/1/comments/1"},
		{http.MethodPost, "/api/feed/reports"},
		{http.MethodGet, "/api/feed/moderation/me"},
		{http.MethodGet, "/api/feed/moderation/reports"},
		{http.MethodPatch, "/api/feed/moderation/reports/1"},
		{http.MethodPost, "/api/posts/1/repost"},
		{http.MethodDelete, "/api/posts/1/repost"},
		{http.MethodPost, "/api/posts"},
		{http.MethodGet, "/api/feed/mentions"},
		{http.MethodPost, "/api/feed/mentions/1/read"},
		{http.MethodPost, "/api/feed/mentions/read-all"},
		{http.MethodPost, "/api/posts/1/like"},
		{http.MethodPost, "/api/posts/1/reactions"},
		{http.MethodGet, "/api/posts/1/reactions"},
		{http.MethodGet, "/api/posts/1/comments"},
		{http.MethodPost, "/api/posts/1/comments"},
		{http.MethodGet, "/api/posts/1/comments/1/reactions"},
		{http.MethodPut, "/api/posts/1/comments/1/like"},
		{http.MethodDelete, "/api/posts/1/comments/1/like"},
		{http.MethodGet, "/api/stories"},
		{http.MethodGet, "/api/stories/references"},
		{http.MethodPost, "/api/stories"},
		{http.MethodDelete, "/api/stories/1"},
		{http.MethodGet, "/api/stories/1/like"},
		{http.MethodPut, "/api/stories/1/like"},
		{http.MethodDelete, "/api/stories/1/like"},
		{http.MethodPut, "/api/stories/1/view"},
		{http.MethodGet, "/api/stories/1/views"},
		{http.MethodGet, "/api/stories/highlights"},
		{http.MethodPut, "/api/stories/1/highlight"},
		{http.MethodDelete, "/api/stories/1/highlight"},
		{http.MethodPost, "/api/feed/mentions/1/unread"},
		{http.MethodPost, "/api/feed/mentions/1/hide"},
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
