package main

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"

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
	return fmt.Sprintf("chatnet:chatlock:%d:%s", userID, sessionID)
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
	if s.redis == nil || claims == nil || claims.SessionID == "" {
		return false
	}
	val, err := s.redis.Get(ctx, chatLockSessionKey(claims.UserID, claims.SessionID)).Result()
	return err == nil && val == "1"
}

func (s *server) rejectIfConversationLocked(w http.ResponseWriter, r *http.Request, conversationID int64, claims *authx.Claims) bool {
	if s.isChatLockUnlocked(r.Context(), claims) {
		return false
	}
	var locked bool
	err := s.db.QueryRow(r.Context(), `
		SELECT locked_at IS NOT NULL FROM conversation_members WHERE conversation_id=$1 AND user_id=$2
	`, conversationID, claims.UserID).Scan(&locked)
	if err == nil && locked {
		httpx.JSON(w, http.StatusLocked, map[string]any{"error": "chat_locked"})
		return true
	}
	return false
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

func (s *server) verifyAccountPassword(ctx context.Context, userID int64, password string) (bool, error) {
	if password == "" {
		return false, nil
	}
	var passwordHash string
	err := s.db.QueryRow(ctx, `SELECT password_hash FROM users WHERE id=$1`, userID).Scan(&passwordHash)
	if err != nil {
		return false, err
	}
	return bcrypt.CompareHashAndPassword([]byte(passwordHash), []byte(password)) == nil, nil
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
	var existingHash string
	err := s.db.QueryRow(r.Context(), `SELECT pin_hash FROM user_chat_locks WHERE user_id=$1`, claims.UserID).Scan(&existingHash)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	if errors.Is(err, pgx.ErrNoRows) {
		ok, pwErr := s.verifyAccountPassword(r.Context(), claims.UserID, input.Password)
		if pwErr != nil || !ok {
			httpx.Error(w, http.StatusForbidden, "invalid account password")
			return
		}
	} else {
		if !verifyChatLockPIN(s.chatLockPepper(), claims.UserID, input.CurrentPIN, existingHash) {
			ok, pwErr := s.verifyAccountPassword(r.Context(), claims.UserID, input.Password)
			if pwErr != nil || !ok {
				httpx.Error(w, http.StatusForbidden, "invalid current pin or password")
				return
			}
		}
	}
	newHash, err := hashChatLockPIN(s.chatLockPepper(), claims.UserID, input.PIN)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot store pin")
		return
	}
	_, err = s.db.Exec(r.Context(), `
		INSERT INTO user_chat_locks (user_id, pin_hash, failed_attempts, locked_until, updated_at)
		VALUES ($1, $2, 0, NULL, NOW())
		ON CONFLICT (user_id) DO UPDATE
		SET pin_hash = EXCLUDED.pin_hash, failed_attempts = 0, locked_until = NULL, updated_at = NOW()
	`, claims.UserID, newHash)
	if err != nil {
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
	ok, err := s.verifyAccountPassword(r.Context(), claims.UserID, input.Password)
	if err != nil || !ok {
		httpx.Error(w, http.StatusForbidden, "invalid account password")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot disable chat lock")
		return
	}
	defer tx.Rollback(r.Context())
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
	var pinHash string
	var failed int
	var lockedUntil *time.Time
	err := s.db.QueryRow(r.Context(), `
		SELECT pin_hash, failed_attempts, locked_until FROM user_chat_locks WHERE user_id=$1
	`, claims.UserID).Scan(&pinHash, &failed, &lockedUntil)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "chat lock is not enabled")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read chat lock state")
		return
	}
	now := time.Now()
	if lockedUntil != nil && now.Before(*lockedUntil) {
		retryAfter := int(lockedUntil.Sub(now).Seconds())
		if retryAfter < 1 {
			retryAfter = 1
		}
		w.Header().Set("Retry-After", strconv.Itoa(retryAfter))
		httpx.JSON(w, http.StatusTooManyRequests, map[string]any{
			"error":      "too many failed pin attempts",
			"retryAfter": retryAfter,
		})
		return
	}
	if !verifyChatLockPIN(s.chatLockPepper(), claims.UserID, input.PIN, pinHash) {
		nextFailed := failed + 1
		var nextUntil *time.Time
		if backoff := chatLockBackoffDuration(nextFailed); backoff > 0 {
			u := now.Add(backoff)
			nextUntil = &u
		}
		_, _ = s.db.Exec(r.Context(), `
			UPDATE user_chat_locks SET failed_attempts=$2, locked_until=$3, updated_at=NOW() WHERE user_id=$1
		`, claims.UserID, nextFailed, nextUntil)
		if nextUntil != nil {
			retryAfter := int(nextUntil.Sub(now).Seconds())
			w.Header().Set("Retry-After", strconv.Itoa(retryAfter))
			httpx.JSON(w, http.StatusTooManyRequests, map[string]any{
				"error":      "too many failed pin attempts",
				"retryAfter": retryAfter,
			})
			return
		}
		httpx.Error(w, http.StatusForbidden, "invalid pin")
		return
	}
	_, _ = s.db.Exec(r.Context(), `UPDATE user_chat_locks SET failed_attempts=0, locked_until=NULL, updated_at=NOW() WHERE user_id=$1`, claims.UserID)
	exp := now.Add(chatLockUnlockTTL).UTC()
	if s.redis != nil && claims.SessionID != "" {
		_ = s.redis.Set(r.Context(), chatLockSessionKey(claims.UserID, claims.SessionID), "1", chatLockUnlockTTL).Err()
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"unlocked": true, "unlockExpiresAt": exp})
}

func (s *server) lockChatLock(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if s.redis != nil && claims.SessionID != "" {
		_ = s.redis.Del(r.Context(), chatLockSessionKey(claims.UserID, claims.SessionID)).Err()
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
