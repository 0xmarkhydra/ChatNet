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
	if !s.allow(w, r, "login-ip", clientIP(r), 40, 10*time.Minute) {
		return
	}

	var u user
	var hash string
	err := s.db.QueryRow(r.Context(), `
		SELECT id,email,username,display_name,password_hash,created_at
		FROM users WHERE email=$1`, email,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &hash, &u.CreatedAt)
	if err != nil || bcrypt.CompareHashAndPassword([]byte(hash), []byte(body.Password)) != nil {
		httpx.Error(w, http.StatusUnauthorized, "invalid email or password")
		return
	}

	s.startSession(w, r, u, http.StatusOK)
}

func (s *server) me(w http.ResponseWriter, r *http.Request) {
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, http.StatusUnauthorized, "unauthorized")
		return
	}
	var u user
	if err := s.db.QueryRow(r.Context(), `
		SELECT id,email,username,display_name,created_at FROM users WHERE id=$1`,
		claims.UserID,
	).Scan(&u.ID, &u.Email, &u.Username, &u.DisplayName, &u.CreatedAt); err != nil {
		httpx.Error(w, http.StatusNotFound, "user not found")
		return
	}
	httpx.JSON(w, http.StatusOK, u)
}
