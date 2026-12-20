package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const sessionTTL = 90 * 24 * time.Hour

func sessionHash(token string) string {
	hash := sha256.Sum256([]byte("chatnet-session-v1\x00" + token))
	return hex.EncodeToString(hash[:])
}

func readRefreshToken(w http.ResponseWriter, r *http.Request) (string, bool) {
	var body struct {
		RefreshToken string `json:"refreshToken"`
	}
	w.Header().Set("Cache-Control", "no-store")
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF ||
		(body.RefreshToken != "" && (len(body.RefreshToken) != 43 || !tokenRE.MatchString(body.RefreshToken))) {
		httpx.Error(w, http.StatusBadRequest, "invalid refresh token")
		return "", false
	}
	return body.RefreshToken, true
}

func (s *server) startSession(w http.ResponseWriter, r *http.Request, u user, status int) {
	w.Header().Set("Cache-Control", "no-store")
	refresh, err := randomURL(32)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create session")
		return
	}
	sessionID, err := s.sessions().create(r.Context(), u.ID, sessionHash(refresh), time.Now().Add(sessionTTL), r.UserAgent())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save session")
		return
	}
	access, err := authx.Sign(s.jwtSecret, u.ID, u.Username, u.DisplayName, sessionID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create token")
		return
	}
	httpx.JSON(w, status, map[string]any{"token": access, "refreshToken": refresh, "user": u})
}

func (s *server) refresh(w http.ResponseWriter, r *http.Request) {
	refresh, ok := readRefreshToken(w, r)
	if !ok {
		return
	}
	if refresh == "" {
		// Do not mint new refresh credentials from a long-lived access token:
		// otherwise logging out would be reversible while that JWT is valid.
		httpx.Error(w, http.StatusUnauthorized, "session expired; please sign in again")
		return
	}
	u, sessionID, err := s.sessions().refresh(r.Context(), sessionHash(refresh))
	if err != nil {
		sessionError(w, err)
		return
	}
	access, err := authx.Sign(s.jwtSecret, u.ID, u.Username, u.DisplayName, sessionID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create token")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"token": access, "refreshToken": refresh, "user": u})
}

func sessionError(w http.ResponseWriter, err error) {
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusUnauthorized, "session expired")
	} else {
		httpx.Error(w, http.StatusServiceUnavailable, "session unavailable")
	}
}

func (s *server) logout(w http.ResponseWriter, r *http.Request) {
	refresh, ok := readRefreshToken(w, r)
	if !ok {
		return
	}
	if refresh != "" {
		userID, sessionID, err := s.sessions().revokeByToken(r.Context(), sessionHash(refresh))
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot revoke session")
			return
		}
		if err == nil {
			s.notifySessionRevoked(r.Context(), userID, sessionID)
		}
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) notifySessionRevoked(ctx context.Context, userID int64, sessionIDs ...string) {
	if s.redis == nil || userID <= 0 {
		return
	}
	// PostgreSQL is authoritative. Invalidate positive caches before notifying clients.
	// If Redis disconnects during a revocation, HTTP guards use PostgreSQL and
	// any remaining positive cache entry expires within ten seconds.
	if err := authx.InvalidateSessions(ctx, s.redis, userID, sessionIDs...); err != nil {
		log.Printf("session revocation cache invalidation failed: %v", err)
	}
	if err := s.redis.Publish(ctx, authx.UserChannel(userID), authx.SessionRevocationSignal).Err(); err != nil {
		log.Printf("session revocation notification failed: %v", err)
	}
}
