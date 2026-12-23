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

// The valid refresh credential is the authority for session administration.
// Never trust a caller-supplied userId, and never expose refresh-token hashes.
func (s *server) sessionOwner(r *http.Request, refreshToken string) (int64, string, error) {
	var userID int64
	var currentID string
	err := s.db.QueryRow(r.Context(), `
		SELECT user_id,session_id::text
		FROM auth_sessions
		WHERE token_hash=$1 AND expires_at>NOW()
	`, sessionHash(refreshToken)).Scan(&userID, &currentID)
	return userID, currentID, err
}

func (s *server) listSessions(w http.ResponseWriter, r *http.Request) {
	request, ok := readSessionManagementRequest(w, r, false)
	if !ok {
		return
	}
	userID, currentID, err := s.sessionOwner(r, request.RefreshToken)
	if err != nil {
		sessionError(w, err)
		return
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT session_id::text,user_agent,created_at,last_seen_at,expires_at
		FROM auth_sessions
		WHERE user_id=$1 AND expires_at>NOW()
		ORDER BY last_seen_at DESC,created_at DESC
		LIMIT 100
	`, userID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load sessions")
		return
	}
	defer rows.Close()
	items := []managedSession{}
	for rows.Next() {
		var item managedSession
		if err := rows.Scan(&item.ID, &item.UserAgent, &item.CreatedAt, &item.LastSeenAt, &item.ExpiresAt); err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot load sessions")
			return
		}
		item.Current = item.ID == currentID
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load sessions")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) revokeSession(w http.ResponseWriter, r *http.Request) {
	request, ok := readSessionManagementRequest(w, r, true)
	if !ok {
		return
	}
	// One statement binds the target to the owner of the active refresh token.
	// A leaked session ID alone never grants permission to revoke another user.
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot revoke session")
		return
	}
	defer tx.Rollback(r.Context())
	// Match password/2FA lock ordering: account first, sessions second.
	var ownerID int64
	if err = tx.QueryRow(r.Context(), "SELECT user_id FROM auth_sessions WHERE token_hash=$1 AND expires_at>NOW()", sessionHash(request.RefreshToken)).Scan(&ownerID); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "session not found")
		} else {
			httpx.Error(w, 503, "cannot revoke session")
		}
		return
	}
	if _, _, err = lockTwoFactorUser(r.Context(), tx, ownerID); err != nil {
		httpx.Error(w, 503, "cannot revoke session")
		return
	}
	var userID int64
	var sessionID string
	var other bool
	err = tx.QueryRow(r.Context(), `
		DELETE FROM auth_sessions
		WHERE session_id=$2::uuid
		  AND user_id=(
		    SELECT user_id FROM auth_sessions
		    WHERE token_hash=$1 AND expires_at>NOW()
		  )
		RETURNING user_id,session_id::text,token_hash<>$1
	`, sessionHash(request.RefreshToken), request.SessionID).Scan(&userID, &sessionID, &other)
	if errors.Is(err, pgx.ErrNoRows) {
		// Do not leak whether the target exists on another account.
		httpx.Error(w, http.StatusNotFound, "session not found")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot revoke session")
		return
	}
	if other {
		err = recordSecurityAction(r.Context(), tx, userID, "other_session_revoked", s.requestSecurityInfo(r))
	}
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "cannot revoke session")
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
	userID, _, err := s.sessionOwner(r, request.RefreshToken)
	if err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusUnauthorized, "session expired")
		} else {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot verify session")
		}
		return
	}
	// Keep current session even if an old tab races another revocation.
	// RETURNING gives Redis the exact revoked sessions instead of flushing every
	// other device's positive cache (or invalidating this device).
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot revoke other sessions")
		return
	}
	defer tx.Rollback(r.Context())
	if _, _, err = lockTwoFactorUser(r.Context(), tx, userID); err != nil {
		httpx.Error(w, 503, "cannot revoke other sessions")
		return
	}
	rows, err := tx.Query(r.Context(), `
		DELETE FROM auth_sessions
		WHERE user_id=$1 AND token_hash<>$2
		  AND EXISTS(
		    SELECT 1 FROM auth_sessions
		    WHERE token_hash=$2 AND user_id=$1 AND expires_at>NOW()
		  )
		RETURNING session_id::text
	`, userID, sessionHash(request.RefreshToken))
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot revoke other sessions")
		return
	}
	var sessionIDs []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			httpx.Error(w, http.StatusServiceUnavailable, "cannot revoke other sessions")
			return
		}
		sessionIDs = append(sessionIDs, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot revoke other sessions")
		return
	}
	if len(sessionIDs) > 0 {
		err = recordSecurityAction(r.Context(), tx, userID, "other_session_revoked", s.requestSecurityInfo(r))
	}
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "cannot revoke other sessions")
		return
	}
	if len(sessionIDs) > 0 {
		s.notifySessionRevoked(r.Context(), userID, sessionIDs...)
	}
	w.WriteHeader(http.StatusNoContent)
}
