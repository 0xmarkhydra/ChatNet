package main

import (
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"golang.org/x/crypto/bcrypt"
)

func (s *server) login(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Email    string `json:"email"`
		Password string `json:"password"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}

	email := strings.ToLower(strings.TrimSpace(body.Email))
	if !validEmail(email) || len(body.Password) > maxPasswordLength {
		httpx.Error(w, http.StatusUnauthorized, "invalid email or password")
		return
	}
	if !s.allow(w, r, "login-email", email, 12, 10*time.Minute) {
		return
	}
	if !s.allow(w, r, "login-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}

	u, hash, err := s.accounts().passwordAccount(r.Context(), email)
	if err != nil || bcrypt.CompareHashAndPassword([]byte(hash), []byte(body.Password)) != nil {
		httpx.Error(w, http.StatusUnauthorized, "invalid email or password")
		return
	}

	s.startSession(w, r, u, http.StatusOK, hash)
}

func (s *server) me(w http.ResponseWriter, r *http.Request) {
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	u, err := s.accounts().userByID(r.Context(), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusNotFound, "user not found")
		return
	}
	httpx.JSON(w, http.StatusOK, u)
}
