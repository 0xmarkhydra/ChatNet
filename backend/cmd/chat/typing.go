package main

import (
	"fmt"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

const typingRateWindow = time.Second

func (s *server) registerTyping(mux *http.ServeMux) {
	mux.Handle("POST /api/conversations/{id}/typing", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.sendTyping)))
}

func (s *server) sendTyping(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var isMember bool
	if err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2)`, id, claims.UserID).Scan(&isMember); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot check membership")
		return
	}
	if !isMember {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}
	// Rate-limit ephemeral typing events to at most 1 per user/conversation/second.
	if s.redis != nil {
		rateKey := fmt.Sprintf("chatnet:typing:%d:%d", id, claims.UserID)
		allowed, err := s.redis.SetNX(r.Context(), rateKey, "1", typingRateWindow).Result()
		if err == nil && !allowed {
			w.WriteHeader(http.StatusNoContent)
			return
		}
	}
	members := s.memberIDs(r.Context(), id)
	recipients := make([]int64, 0, len(members))
	for _, uid := range members {
		if uid != claims.UserID {
			recipients = append(recipients, uid)
		}
	}
	if len(recipients) > 0 {
		name := claims.DisplayName
		if name == "" {
			name = claims.Username
		}
		s.publishConversationEvent(r.Context(), recipients, realtimeEvent{
			Type:           "conversation.typing",
			ConversationID: id,
			SenderID:       claims.UserID,
			DisplayName:    name,
		})
	}
	w.WriteHeader(http.StatusNoContent)
}
