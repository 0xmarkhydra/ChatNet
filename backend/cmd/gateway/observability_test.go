package main

import (
	"bytes"
	"log"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"chatnet/internal/httpx"
)

func TestProxyRequestIDAndSafeFailure(t *testing.T) {
	const id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-Request-ID") != id {
			t.Error("request ID was not forwarded")
		}
		w.Header().Set("X-Request-ID", "upstream-id")
		w.WriteHeader(http.StatusNoContent)
	}))
	proxy := httpx.RequestID(cors(mustProxy(upstream.URL)))
	request := httptest.NewRequest(http.MethodGet, "/api/test", nil)
	request.Header.Set("X-Request-ID", id)
	response := httptest.NewRecorder()
	proxy.ServeHTTP(response, request)
	upstream.Close()
	if response.Code != http.StatusNoContent || len(response.Header().Values("X-Request-ID")) != 1 || response.Header().Get("X-Request-ID") != id {
		t.Fatalf("unexpected response: %d %v", response.Code, response.Header())
	}

	var logs bytes.Buffer
	previous := log.Writer()
	log.SetOutput(&logs)
	defer log.SetOutput(previous)
	request = httptest.NewRequest(http.MethodGet, "/api/test?token=secret", nil)
	request.Header.Set("X-Request-ID", id)
	response = httptest.NewRecorder()
	proxy.ServeHTTP(response, request)
	if response.Code != http.StatusBadGateway || !strings.Contains(response.Body.String(), "service unavailable") {
		t.Fatalf("unexpected failure: %d %s", response.Code, response.Body.String())
	}
	if !strings.Contains(logs.String(), id) || strings.Contains(logs.String(), "secret") || strings.Contains(logs.String(), upstream.URL) {
		t.Fatalf("unsafe or missing correlation log: %s", logs.String())
	}
}

func TestProxyLogsUpstreamFailureWithoutRequestData(t *testing.T) {
	var logs bytes.Buffer
	previous := log.Writer()
	log.SetOutput(&logs)
	defer log.SetOutput(previous)
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer upstream.Close()
	const id = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	request := httptest.NewRequest(http.MethodGet, "/api/test?token=secret", nil)
	request.Header.Set("X-Request-ID", id)
	response := httptest.NewRecorder()
	httpx.RequestID(mustProxy(upstream.URL)).ServeHTTP(response, request)
	if response.Code != http.StatusInternalServerError || !strings.Contains(logs.String(), id) || !strings.Contains(logs.String(), "500") || strings.Contains(logs.String(), "secret") {
		t.Fatalf("unexpected response or log: %d %s", response.Code, logs.String())
	}
}
