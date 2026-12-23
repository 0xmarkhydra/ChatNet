package main

import (
	"net/http"
	"net/http/httptest"
	"testing"
)

func TestChatMediaRejectsMissingOrInvalidTicket(t *testing.T) {
	s := &server{jwtSecret: "fixture-secret"}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/media/chat/{id}", s.serveChatMedia)
	for _, query := range []string{"", "?viewer=2&expires=9999999999&sig=00"} {
		request := httptest.NewRequest(http.MethodGet, "/api/media/chat/1"+query, nil)
		response := httptest.NewRecorder()
		mux.ServeHTTP(response, request)
		if response.Code != http.StatusForbidden {
			t.Errorf("ticket present=%t: got %d, want 403", query != "", response.Code)
		}
	}
}
