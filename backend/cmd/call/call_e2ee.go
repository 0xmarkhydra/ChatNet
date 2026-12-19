package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/redis/go-redis/v9"
)

type publicJWK struct {
	Kty string `json:"kty"`
	Crv string `json:"crv"`
	X   string `json:"x"`
	Y   string `json:"y"`
}

type publicKeyRecord struct {
	UserID    int64     `json:"userId"`
	PublicKey publicJWK `json:"publicKey"`
	UpdatedAt time.Time `json:"updatedAt"`
}

type keyEnvelope struct {
	SenderUserID    int64     `json:"senderUserId"`
	RecipientUserID int64     `json:"recipientUserId"`
	Generation      string    `json:"generation"`
	IV              string    `json:"iv"`
	Ciphertext      string    `json:"ciphertext"`
	UpdatedAt       time.Time `json:"updatedAt"`
}

func (s *server) putPublicKey(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "call-key", claims.UserID, 120, time.Minute) {
		return
	}
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	var body struct {
		PublicKey publicJWK `json:"publicKey"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4<<10))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || !validP256PublicJWK(body.PublicKey) {
		httpx.Error(w, http.StatusBadRequest, "invalid P-256 public key")
		return
	}
	record := publicKeyRecord{UserID: claims.UserID, PublicKey: body.PublicKey, UpdatedAt: time.Now().UTC()}
	raw, _ := json.Marshal(record)
	if err := s.redis.Set(r.Context(), publicKeyRedisKey(call.ID, claims.UserID), raw, cryptoRelayTTL).Err(); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "key relay unavailable")
		return
	}
	_ = s.redis.Del(r.Context(), envelopeRedisKey(call.ID, claims.UserID)).Err()
	s.publishRawEvent(r.Context(), []int64{call.CreatedBy}, callEvent{Type: "call.e2ee.key-request", ConversationID: call.ConversationID, CallID: call.ID})
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true, "expiresInSeconds": int(cryptoRelayTTL.Seconds())})
}

func (s *server) listPublicKeys(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	items := []publicKeyRecord{}
	ids, err := s.joinedCallUserIDs(r.Context(), call.ID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot check joined participants")
		return
	}
	for _, userID := range ids {
		raw, err := s.redis.Get(r.Context(), publicKeyRedisKey(call.ID, userID)).Bytes()
		if err != nil {
			continue
		}
		blocked, err := s.blockedPair(r.Context(), claims.UserID, userID)
		if err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
			return
		}
		if blocked {
			continue
		}
		var record publicKeyRecord
		if json.Unmarshal(raw, &record) == nil && validP256PublicJWK(record.PublicKey) {
			items = append(items, record)
		}
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) putEnvelope(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "call-envelope", claims.UserID, 300, time.Minute) {
		return
	}
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	if claims.UserID != call.CreatedBy {
		httpx.Error(w, http.StatusForbidden, "only the call creator can wrap encryption keys")
		return
	}
	var body struct {
		RecipientUserID int64  `json:"recipientUserId"`
		Generation      string `json:"generation"`
		IV              string `json:"iv"`
		Ciphertext      string `json:"ciphertext"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8<<10))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || body.RecipientUserID <= 0 || !validGeneration(body.Generation) || !validEnvelope(body.IV, body.Ciphertext) {
		httpx.Error(w, http.StatusBadRequest, "invalid encrypted key envelope")
		return
	}
	joined, err := s.joinedCallParticipant(r.Context(), call.ID, body.RecipientUserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify recipient membership")
		return
	}
	if !joined {
		httpx.Error(w, http.StatusForbidden, "recipient has not joined the call")
		return
	}
	blocked, err := s.blockedPair(r.Context(), claims.UserID, body.RecipientUserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if blocked {
		httpx.Error(w, http.StatusForbidden, "cannot exchange keys with blocked participant")
		return
	}
	envelope := keyEnvelope{
		SenderUserID: claims.UserID, RecipientUserID: body.RecipientUserID,
		Generation: body.Generation, IV: body.IV, Ciphertext: body.Ciphertext, UpdatedAt: time.Now().UTC(),
	}
	raw, _ := json.Marshal(envelope)
	if err := s.redis.Set(r.Context(), envelopeRedisKey(call.ID, body.RecipientUserID), raw, cryptoRelayTTL).Err(); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "key relay unavailable")
		return
	}
	s.publishRawEvent(r.Context(), []int64{body.RecipientUserID}, callEvent{Type: "call.e2ee.updated", ConversationID: call.ConversationID, CallID: call.ID})
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *server) getEnvelope(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, _, err := s.authorizedActiveCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to exchange call keys")
		return
	}
	raw, err := s.redis.Get(r.Context(), envelopeRedisKey(call.ID, claims.UserID)).Bytes()
	if errors.Is(err, redis.Nil) {
		httpx.JSON(w, http.StatusOK, map[string]any{"envelope": nil})
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "key relay unavailable")
		return
	}
	var envelope keyEnvelope
	if json.Unmarshal(raw, &envelope) != nil || envelope.RecipientUserID != claims.UserID {
		httpx.Error(w, http.StatusServiceUnavailable, "invalid key relay state")
		return
	}
	blocked, err := s.blockedPair(r.Context(), claims.UserID, envelope.SenderUserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if blocked {
		httpx.Error(w, http.StatusForbidden, "cannot exchange keys with blocked participant")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"envelope": envelope})
}

func (s *server) cleanupCallCrypto(ctx context.Context, callID string, userIDs []int64) error {
	keys := make([]string, 0, len(userIDs)*2)
	for _, id := range userIDs {
		keys = append(keys, publicKeyRedisKey(callID, id), envelopeRedisKey(callID, id))
	}
	if len(keys) > 0 {
		if s.redis == nil {
			return errors.New("redis is not configured")
		}
		if err := s.redis.Del(ctx, keys...).Err(); err != nil {
			log.Printf("call crypto cleanup failed call=%s code=%s", callID, safeCallErrorCode(err))
			return err
		}
	}
	return nil
}

func publicKeyRedisKey(callID string, userID int64) string {
	return fmt.Sprintf("chatnet:call:%s:e2ee:pub:%d", callID, userID)
}

func envelopeRedisKey(callID string, userID int64) string {
	return fmt.Sprintf("chatnet:call:%s:e2ee:env:%d", callID, userID)
}

func validP256PublicJWK(key publicJWK) bool {
	if key.Kty != "EC" || key.Crv != "P-256" || len(key.X) < 40 || len(key.X) > 64 || len(key.Y) < 40 || len(key.Y) > 64 {
		return false
	}
	x, errX := base64.RawURLEncoding.DecodeString(key.X)
	y, errY := base64.RawURLEncoding.DecodeString(key.Y)
	return errX == nil && errY == nil && len(x) == 32 && len(y) == 32
}

func validEnvelope(iv, ciphertext string) bool {
	ivRaw, errIV := base64.RawURLEncoding.DecodeString(iv)
	cipherRaw, errCipher := base64.RawURLEncoding.DecodeString(ciphertext)
	return errIV == nil && errCipher == nil && len(ivRaw) == 12 && len(cipherRaw) >= 16 && len(cipherRaw) <= 2048
}

func validGeneration(value string) bool {
	if len(value) < 8 || len(value) > 80 {
		return false
	}
	for _, r := range value {
		if !(r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z' || r >= '0' && r <= '9' || r == '-' || r == '_') {
			return false
		}
	}
	return true
}
