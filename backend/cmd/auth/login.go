package main

import (
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"golang.org/x/crypto/bcrypt"
)

func (s *server) login(w http.ResponseWriter, r *http.Request) {
	var body struct {
		Email      string  `json:"email"`
		Identifier *string `json:"identifier"`
		Password   string  `json:"password"`
	}
	if !decodeAuthBody(w, r, &body) {
		return
	}
	email := strings.ToLower(strings.TrimSpace(body.Email))
	identifier := email
	if body.Identifier != nil {
		identifier = strings.ToLower(strings.TrimSpace(*body.Identifier))
		if email != "" && email != identifier {
			httpx.Error(w, http.StatusUnauthorized, "invalid email or password")
			return
		}
	}
	byEmail := strings.Contains(identifier, "@")
	valid := validEmail(identifier)
	if !byEmail && body.Identifier != nil {
		valid = len(identifier) >= 3 && len(identifier) <= 64 && validUsername(identifier)
	}
	if !valid || len(body.Password) > maxPasswordLength {
		httpx.Error(w, http.StatusUnauthorized, "invalid email or password")
		return
	}
	if !s.allow(w, r, "login-ip", clientIP(r, s.trustedProxies), 40, 10*time.Minute) {
		return
	}

	lookup := s.accounts().passwordAccount
	if !byEmail {
		lookup = s.accounts().passwordAccountByUsername
	}
	u, hash, err := lookup(r.Context(), identifier)
	subject := identifier
	if err == nil {
		// Keep the existing email bucket for legacy clients and use it for both aliases.
		subject = strings.ToLower(u.Email)
	}
	if !s.allow(w, r, "login-email", subject, 12, 10*time.Minute) {
		return
	}
	if err != nil || bcrypt.CompareHashAndPassword([]byte(hash), []byte(body.Password)) != nil {
		if err == nil {
			// A wrong password on a real account goes into its security history.
			if e := recordSecurityFailure(r.Context(), s.db, u.ID, s.requestSecurityInfo(r)); e != nil {
				log.Print("security history failed login recording unavailable")
			}
		}
		httpx.Error(w, http.StatusUnauthorized, "invalid email or password")
		return
	}

	s.startSession(w, r, u, http.StatusOK, hash)
}

func (s *server) usernameAvailable(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	username := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("username")))
	if len(username) < 3 || len(username) > 64 || !validUsername(username) {
		httpx.Error(w, http.StatusBadRequest, "invalid username")
		return
	}
	if !s.allow(w, r, "username-available-ip", clientIP(r, s.trustedProxies), 30, time.Minute) {
		return
	}
	exists, err := s.accounts().usernameExists(r.Context(), username)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "username availability unavailable")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]bool{"available": !exists})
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
