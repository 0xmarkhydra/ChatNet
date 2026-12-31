package main

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/ratelimit"

	"github.com/jackc/pgx/v5"
	"golang.org/x/crypto/bcrypt"
)

const (
	chatLockUnlockTTL    = 30 * time.Minute
	chatLockMaxAttempts  = 5
	chatLockMaxBackoff   = 24 * time.Hour
	chatLockMaxBodyBytes = 1024
)

var validChatLockPIN = regexp.MustCompile(`^[0-9]{6}$`)

func chatLockSessionKey(userID int64, sessionID string) string {
	return authx.ChatLockKey(userID, authx.ChatLockSession(sessionID))
}

func (s *server) chatLockPepper() []byte {
	if pepper := os.Getenv("CHAT_LOCK_PEPPER"); pepper != "" {
		return []byte(pepper)
	}
	return []byte(s.jwtSecret)
}

func hashChatLockPIN(pepper []byte, userID int64, pin string) (string, error) {
	mac := hmac.New(sha256.New, pepper)
	mac.Write([]byte(strconv.FormatInt(userID, 10) + ":" + pin))
	digest := hex.EncodeToString(mac.Sum(nil))
	raw, err := bcrypt.GenerateFromPassword([]byte(digest), bcrypt.DefaultCost)
	if err != nil {
		return "", err
	}
	return string(raw), nil
}

func verifyChatLockPIN(pepper []byte, userID int64, pin, encodedHash string) bool {
	mac := hmac.New(sha256.New, pepper)
	mac.Write([]byte(strconv.FormatInt(userID, 10) + ":" + pin))
	digest := hex.EncodeToString(mac.Sum(nil))
	return bcrypt.CompareHashAndPassword([]byte(encodedHash), []byte(digest)) == nil
}

func chatLockBackoffDuration(failedAttempts int) time.Duration {
	if failedAttempts < chatLockMaxAttempts {
		return 0
	}
	shift := failedAttempts - chatLockMaxAttempts
	if shift > 11 {
		shift = 11
	}
	d := time.Minute * time.Duration(1<<shift)
	if d > chatLockMaxBackoff {
		return chatLockMaxBackoff
	}
	return d
}

func (s *server) isChatLockUnlocked(ctx context.Context, claims *authx.Claims) bool {
	return claims != nil && authx.ChatLockUnlocked(ctx, s.redis, claims.UserID, authx.ChatLockSession(claims.SessionID))
}

// conversationLocked reports whether this session must enter the PIN before it
// may see the conversation. Non-members are left to the membership checks.
func (s *server) conversationLocked(ctx context.Context, conversationID int64, claims *authx.Claims) (bool, error) {
	// Check the session first: turning the PIN off unlocks the rows before it
	// ends the session's unlock, so the other order could refuse an open chat.
	if s.isChatLockUnlocked(ctx, claims) {
		return false, nil
	}
	var locked bool
	err := s.db.QueryRow(ctx, `
		SELECT locked_at IS NOT NULL FROM conversation_members WHERE conversation_id=$1 AND user_id=$2
	`, conversationID, claims.UserID).Scan(&locked)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return locked, err
}

func (s *server) rejectIfConversationLocked(w http.ResponseWriter, r *http.Request, conversationID int64, claims *authx.Claims) bool {
	locked, err := s.conversationLocked(r.Context(), conversationID, claims)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify chat lock")
		return true
	}
	if locked {
		httpx.JSON(w, http.StatusLocked, map[string]any{"error": "chat_locked"})
		return true
	}
	return false
}

// requireUnlockedConversation answers 423 before h runs when this session has
// not entered the PIN for the conversation named by the {id} path value.
func (s *server) requireUnlockedConversation(h http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		claims, ok := authx.ClaimsFromContext(r.Context())
		id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
		if ok && err == nil && id > 0 && s.rejectIfConversationLocked(w, r, id, claims) {
			return
		}
		h(w, r)
	}
}

func (s *server) registerChatLock(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("GET /api/chat-lock", wrap(s.getChatLockStatus))
	mux.Handle("PUT /api/chat-lock/pin", wrap(s.setChatLockPIN))
	mux.Handle("DELETE /api/chat-lock/pin", wrap(s.deleteChatLockPIN))
	mux.Handle("POST /api/chat-lock/unlock", wrap(s.unlockChatLock))
	mux.Handle("POST /api/chat-lock/lock", wrap(s.lockChatLock))
	mux.Handle("PUT /api/conversations/{id}/lock", wrap(s.setConversationLock))
	mux.Handle("DELETE /api/conversations/{id}/lock", wrap(s.setConversationLock))
}

// Password recovery has a separate account limit so a locked PIN can still be reset.
func (s *server) chatLockPasswordStatus(ctx context.Context, userID int64, passwordHash, password string) int {
	if password == "" {
		return http.StatusForbidden
	}
	if s.redis == nil {
		return http.StatusServiceUnavailable
	}
	allowed, _, err := (ratelimit.Limiter{Redis: s.redis}).Allow(ctx, "chat-lock-password", strconv.FormatInt(userID, 10), 5, 10*time.Minute)
	if err != nil {
		return http.StatusServiceUnavailable
	}
	if !allowed {
		return http.StatusTooManyRequests
	}
	if bcrypt.CompareHashAndPassword([]byte(passwordHash), []byte(password)) != nil {
		return http.StatusForbidden
	}
	return http.StatusOK
}

// All PIN verification paths use this row lock and persist the same attempt counter.
// Callers must commit even on incorrect PINs, before returning the response.
func (s *server) checkChatLockPIN(ctx context.Context, tx pgx.Tx, userID int64, pin string) (int, int, error) {
	var pinHash string
	var failed int
	var lockedUntil *time.Time
	err := tx.QueryRow(ctx, `
		SELECT pin_hash,failed_attempts,locked_until FROM user_chat_locks WHERE user_id=$1 FOR UPDATE
	`, userID).Scan(&pinHash, &failed, &lockedUntil)
	if errors.Is(err, pgx.ErrNoRows) {
		return http.StatusNotFound, 0, nil
	}
	if err != nil {
		return 0, 0, err
	}
	now := time.Now()
	if lockedUntil != nil && now.Before(*lockedUntil) {
		return http.StatusTooManyRequests, max(1, int(lockedUntil.Sub(now).Seconds())), nil
	}
	if !validChatLockPIN.MatchString(pin) || !verifyChatLockPIN(s.chatLockPepper(), userID, pin, pinHash) {
		failed++
		var nextUntil *time.Time
		backoff := chatLockBackoffDuration(failed)
		if backoff > 0 {
			u := now.Add(backoff)
			nextUntil = &u
		}
		_, err := tx.Exec(ctx, `UPDATE user_chat_locks SET failed_attempts=$2,locked_until=$3,updated_at=NOW() WHERE user_id=$1`, userID, failed, nextUntil)
		if err != nil {
			return 0, 0, err
		}
		if nextUntil != nil {
			return http.StatusTooManyRequests, int(backoff.Seconds()), nil
		}
		return http.StatusForbidden, 0, nil
	}
	_, err = tx.Exec(ctx, `UPDATE user_chat_locks SET failed_attempts=0,locked_until=NULL,updated_at=NOW() WHERE user_id=$1`, userID)
	return http.StatusOK, 0, err
}

func respondChatLockPINFailure(w http.ResponseWriter, status, retryAfter int) {
	if status == http.StatusTooManyRequests {
		w.Header().Set("Retry-After", strconv.Itoa(retryAfter))
		httpx.JSON(w, status, map[string]any{"error": "too many failed pin attempts", "retryAfter": retryAfter})
		return
	}
	if status == http.StatusNotFound {
		httpx.Error(w, status, "chat lock is not enabled")
		return
	}
	httpx.Error(w, status, "invalid pin")
}

func respondChatLockPasswordFailure(w http.ResponseWriter, status int) {
	switch status {
	case http.StatusTooManyRequests:
		w.Header().Set("Retry-After", "600")
		httpx.Error(w, status, "too many password attempts")
	case http.StatusServiceUnavailable:
		httpx.Error(w, status, "password verification unavailable")
	default:
		httpx.Error(w, status, "invalid account password")
	}
}

func (s *server) getChatLockStatus(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var exists bool
	if err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM user_chat_locks WHERE user_id=$1)`, claims.UserID).Scan(&exists); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	unlocked := exists && s.isChatLockUnlocked(r.Context(), claims)
	var expiresAt *time.Time
	lockedIDs := []int64{}
	if unlocked && s.redis != nil && claims.SessionID != "" {
		if ttl, err := s.redis.TTL(r.Context(), chatLockSessionKey(claims.UserID, claims.SessionID)).Result(); err == nil && ttl > 0 {
			exp := time.Now().Add(ttl).UTC()
			expiresAt = &exp
		}
		rows, err := s.db.Query(r.Context(), `SELECT conversation_id FROM conversation_members WHERE user_id=$1 AND locked_at IS NOT NULL ORDER BY locked_at DESC`, claims.UserID)
		if err == nil {
			defer rows.Close()
			for rows.Next() {
				var cid int64
				if rows.Scan(&cid) == nil {
					lockedIDs = append(lockedIDs, cid)
				}
			}
		}
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]any{
		"enabled":               exists,
		"unlocked":              unlocked,
		"unlockExpiresAt":       expiresAt,
		"lockedConversationIds": lockedIDs,
	})
}

func (s *server) setChatLockPIN(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var input struct {
		PIN        string `json:"pin"`
		Password   string `json:"password"`
		CurrentPIN string `json:"currentPin"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, chatLockMaxBodyBytes)).Decode(&input); err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid request body")
		return
	}
	if !validChatLockPIN.MatchString(input.PIN) {
		httpx.Error(w, http.StatusBadRequest, "pin must be 6 digits")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	defer tx.Rollback(r.Context())
	// Lock the account even before a PIN row exists; serialize setup/recovery.
	var passwordHash string
	if err := tx.QueryRow(r.Context(), `SELECT password_hash FROM users WHERE id=$1 FOR NO KEY UPDATE`, claims.UserID).Scan(&passwordHash); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	var enabled bool
	if err := tx.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM user_chat_locks WHERE user_id=$1)`, claims.UserID).Scan(&enabled); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	status, retryAfter := http.StatusForbidden, 0
	if enabled && (input.CurrentPIN != "" || input.Password == "") {
		status, retryAfter, err = s.checkChatLockPIN(r.Context(), tx, claims.UserID, input.CurrentPIN)
		if err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot verify chat lock pin")
			return
		}
	}
	if status != http.StatusOK && (input.Password != "" || !enabled) {
		status = s.chatLockPasswordStatus(r.Context(), claims.UserID, passwordHash, input.Password)
		if status != http.StatusOK {
			if tx.Commit(r.Context()) != nil {
				httpx.Error(w, http.StatusServiceUnavailable, "cannot save chat lock state")
				return
			}
			respondChatLockPasswordFailure(w, status)
			return
		}
	}
	if status != http.StatusOK {
		if tx.Commit(r.Context()) != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot save chat lock state")
			return
		}
		respondChatLockPINFailure(w, status, retryAfter)
		return
	}
	newHash, err := hashChatLockPIN(s.chatLockPepper(), claims.UserID, input.PIN)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot store pin")
		return
	}
	_, err = tx.Exec(r.Context(), `
		INSERT INTO user_chat_locks (user_id, pin_hash, failed_attempts, locked_until, updated_at)
		VALUES ($1, $2, 0, NULL, NOW())
		ON CONFLICT (user_id) DO UPDATE
		SET pin_hash = EXCLUDED.pin_hash, failed_attempts = 0, locked_until = NULL, updated_at = NOW()
	`, claims.UserID, newHash)
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save chat lock pin")
		return
	}
	if s.redis != nil && claims.SessionID != "" {
		_ = s.redis.Set(r.Context(), chatLockSessionKey(claims.UserID, claims.SessionID), "1", chatLockUnlockTTL).Err()
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"enabled": true, "unlocked": true})
}

func (s *server) deleteChatLockPIN(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var input struct {
		Password string `json:"password"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, chatLockMaxBodyBytes)).Decode(&input); err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid request body")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot disable chat lock")
		return
	}
	defer tx.Rollback(r.Context())
	var passwordHash string
	if err := tx.QueryRow(r.Context(), `SELECT password_hash FROM users WHERE id=$1 FOR NO KEY UPDATE`, claims.UserID).Scan(&passwordHash); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	if status := s.chatLockPasswordStatus(r.Context(), claims.UserID, passwordHash, input.Password); status != http.StatusOK {
		respondChatLockPasswordFailure(w, status)
		return
	}
	if _, err = tx.Exec(r.Context(), `DELETE FROM user_chat_locks WHERE user_id=$1`, claims.UserID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot disable chat lock")
		return
	}
	if _, err = tx.Exec(r.Context(), `UPDATE conversation_members SET locked_at=NULL WHERE user_id=$1`, claims.UserID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot clear locked conversations")
		return
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot disable chat lock")
		return
	}
	if s.redis != nil && claims.SessionID != "" {
		_ = s.redis.Del(r.Context(), chatLockSessionKey(claims.UserID, claims.SessionID)).Err()
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"enabled": false, "unlocked": false})
}

func (s *server) unlockChatLock(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var input struct {
		PIN string `json:"pin"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, chatLockMaxBodyBytes)).Decode(&input); err != nil || !validChatLockPIN.MatchString(input.PIN) {
		httpx.Error(w, http.StatusBadRequest, "pin must be 6 digits")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	defer tx.Rollback(r.Context())
	status, retryAfter, err := s.checkChatLockPIN(r.Context(), tx, claims.UserID, input.PIN)
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save chat lock state")
		return
	}
	if status != http.StatusOK {
		respondChatLockPINFailure(w, status, retryAfter)
		return
	}
	exp := time.Now().Add(chatLockUnlockTTL).UTC()
	if s.redis != nil && claims.SessionID != "" {
		_ = s.redis.Set(r.Context(), chatLockSessionKey(claims.UserID, claims.SessionID), "1", chatLockUnlockTTL).Err()
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"unlocked": true, "unlockExpiresAt": exp})
}

func (s *server) lockChatLock(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if s.redis != nil && claims.SessionID != "" {
		if s.redis.Del(r.Context(), chatLockSessionKey(claims.UserID, claims.SessionID)).Err() != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot lock chats")
			return
		}
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"unlocked": false})
}

func (s *server) setConversationLock(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	locking := r.Method == http.MethodPut
	if locking {
		var enabled bool
		if err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM user_chat_locks WHERE user_id=$1)`, claims.UserID).Scan(&enabled); err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
			return
		}
		if !enabled {
			httpx.Error(w, http.StatusPreconditionRequired, "chat lock pin required")
			return
		}
		res, err := s.db.Exec(r.Context(), `UPDATE conversation_members SET locked_at=COALESCE(locked_at, NOW()) WHERE conversation_id=$1 AND user_id=$2`, id, claims.UserID)
		if err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot lock conversation")
			return
		}
		if res.RowsAffected() == 0 {
			httpx.Error(w, http.StatusForbidden, "not a conversation member")
			return
		}
	} else {
		if !s.isChatLockUnlocked(r.Context(), claims) {
			httpx.JSON(w, http.StatusLocked, map[string]any{"error": "chat_locked"})
			return
		}
		res, err := s.db.Exec(r.Context(), `UPDATE conversation_members SET locked_at=NULL WHERE conversation_id=$1 AND user_id=$2`, id, claims.UserID)
		if err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot unlock conversation")
			return
		}
		if res.RowsAffected() == 0 {
			httpx.Error(w, http.StatusForbidden, "not a conversation member")
			return
		}
	}
	s.publishConversationEvent(r.Context(), []int64{claims.UserID}, realtimeEvent{Type: "conversation.updated", ConversationID: id})
	httpx.JSON(w, http.StatusOK, map[string]any{"conversationId": id, "locked": locking})
}
