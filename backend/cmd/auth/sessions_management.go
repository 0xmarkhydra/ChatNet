package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"regexp"
	"time"

	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

var sessionIDPattern = regexp.MustCompile(`^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$`)

type sessionManagementRequest struct {
	RefreshToken string `json:"refreshToken"`
	SessionID    string `json:"sessionId,omitempty"`
}

type managedSession struct {
	ID         string    `json:"id"`
	UserAgent  string    `json:"userAgent"`
	CreatedAt  time.Time `json:"createdAt"`
	LastSeenAt time.Time `json:"lastSeenAt"`
	ExpiresAt  time.Time `json:"expiresAt"`
	Current    bool      `json:"current"`
}

func readSessionManagementRequest(w http.ResponseWriter, r *http.Request, requireID bool) (sessionManagementRequest, bool) {
	w.Header().Set("Cache-Control", "no-store")
	var body sessionManagementRequest
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF ||
		len(body.RefreshToken) != 43 || !tokenRE.MatchString(body.RefreshToken) ||
		(requireID && !sessionIDPattern.MatchString(body.SessionID)) ||
		(!requireID && body.SessionID != "") {
		httpx.Error(w, http.StatusBadRequest, "invalid session request")
		return sessionManagementRequest{}, false
	}
	return body, true
}

func (s *server) listSessions(w http.ResponseWriter, r *http.Request) {
	request, ok := readSessionManagementRequest(w, r, false)
	if !ok {
		return
	}
	userID, currentID, err := s.sessions().owner(r.Context(), sessionHash(request.RefreshToken))
	if err != nil {
		sessionError(w, err)
		return
	}
	items, err := s.sessions().listActive(r.Context(), userID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load sessions")
		return
	}
	for i := range items {
		items[i].Current = items[i].ID == currentID
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) revokeSession(w http.ResponseWriter, r *http.Request) {
	request, ok := readSessionManagementRequest(w, r, true)
	if !ok {
		return
	}
	userID, sessionID, err := s.sessions().revokeOwned(r.Context(), sessionHash(request.RefreshToken), request.SessionID, s.requestSecurityInfo(r))
	if errors.Is(err, pgx.ErrNoRows) {
		// Do not leak whether the target exists on another account.
		httpx.Error(w, http.StatusNotFound, "session not found")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot revoke session")
		return
	}
	s.notifySessionRevoked(r.Context(), userID, sessionID)
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) revokeOtherSessions(w http.ResponseWriter, r *http.Request) {
	request, ok := readSessionManagementRequest(w, r, false)
	if !ok {
		return
	}
	userID, _, err := s.sessions().owner(r.Context(), sessionHash(request.RefreshToken))
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusUnauthorized, "session expired")
		} else {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot verify session")
		}
		return
	}
	sessionIDs, err := s.sessions().revokeOthers(r.Context(), userID, sessionHash(request.RefreshToken), s.requestSecurityInfo(r))
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot revoke other sessions")
		return
	}
	if len(sessionIDs) > 0 {
		s.notifySessionRevoked(r.Context(), userID, sessionIDs...)
	}
	w.WriteHeader(http.StatusNoContent)
}
