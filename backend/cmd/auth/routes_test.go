package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestServiceRoutesDoNotConflict(t *testing.T) {
	// Register the actual service mux, including routes constructed in loops.
	mux := (&server{}).routes()
	_, pattern := mux.Handler(httptest.NewRequest(http.MethodGet, "/health", nil))
	if pattern != "GET /health" {
		t.Fatalf("health route missing: %q", pattern)
	}
}
