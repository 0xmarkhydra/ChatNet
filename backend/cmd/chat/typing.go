package main

import (
	"encoding/json"
	"fmt"
	"io"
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
	if !s.allowDirectConversation(w, r, id, claims.UserID) {
		return
	}
	activity := "typing"
	var body struct {
		Activity  json.RawMessage `json:"activity"`
		ChannelID int64           `json:"channelId,omitempty"`
	}
	if r.Body != nil {
		decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
		if err := decoder.Decode(&body); err != io.EOF {
			if err != nil || decoder.Decode(new(any)) != io.EOF {
				httpx.Error(w, http.StatusBadRequest, "invalid typing request")
				return
			}
		}
	}
	if body.ChannelID < 0 {
		httpx.Error(w, 400, "invalid channel")
		return
	}
	if body.ChannelID > 0 && !s.groupChannelVisible(r.Context(), id, body.ChannelID, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	if body.Activity != nil {
		activity = ""
		if json.Unmarshal(body.Activity, &activity) != nil {
			httpx.Error(w, http.StatusBadRequest, "invalid activity")
			return
		}
	}
	switch activity {
	case "typing", "recording", "uploading":
	default:
		httpx.Error(w, http.StatusBadRequest, "invalid activity")
		return
	}
	// All activity types share the same rate budget. Fail closed if the
	// ephemeral rate limiter is unavailable rather than broadcasting a flood.
	if s.redis == nil {
		httpx.Error(w, http.StatusServiceUnavailable, "activity service unavailable")
		return
	}
	rateKey := fmt.Sprintf("chatnet:typing:%d:%d", id, claims.UserID)
	allowed, err := s.redis.SetNX(r.Context(), rateKey, "1", typingRateWindow).Result()
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "activity service unavailable")
		return
	}
	if !allowed {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	members := s.channelRecipients(r.Context(), id, body.ChannelID, s.memberIDs(r.Context(), id))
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
			Activity:       activity, ChannelID: body.ChannelID,
		})
	}
	w.WriteHeader(http.StatusNoContent)
}
