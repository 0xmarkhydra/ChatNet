package main

import (
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

func (s *server) editMessage(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	messageID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}

	var body struct {
		Text string `json:"text"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	body.Text = strings.TrimSpace(body.Text)
	if body.Text == "" || len(body.Text) > 4000 {
		httpx.Error(w, http.StatusBadRequest, "text must be between 1 and 4000 characters")
		return
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify message encryption status")
		return
	}
	defer tx.Rollback(r.Context())
	var conversationID int64
	if err := tx.QueryRow(r.Context(), `
		SELECT conversation_id FROM active_chat_messages
		WHERE id=$1 AND user_id=$2 AND deleted_at IS NULL AND chat_channel_visible(conversation_id,channel_id,$2)
	`, messageID, claims.UserID).Scan(&conversationID); err != nil {
		httpx.Error(w, http.StatusNotFound, "message not found or cannot be edited")
		return
	}
	if s.rejectIfConversationLocked(w, r, conversationID, claims) || !s.allowDirectConversation(w, r, conversationID, claims.UserID) {
		return
	}
	// An edit puts new words in front of the other person, so a direct block
	// stops it like a new message. Recall stays available.
	if !s.allowDirectConversation(w, r, conversationID, claims.UserID) {
		return
	}
	if !s.guardPlaintextDuringMLS(w, r, tx, conversationID) {
		return
	}
	var membership int64
	if err := tx.QueryRow(r.Context(), `
		SELECT conversation_id FROM conversation_members
		WHERE conversation_id=$1 AND user_id=$2 FOR SHARE
	`, conversationID, claims.UserID).Scan(&membership); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusForbidden, "not a conversation member")
		} else {
			httpx.Error(w, http.StatusInternalServerError, "cannot verify conversation membership")
		}
		return
	}
	allowed, err := groupSendAllowed(r.Context(), tx, conversationID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot verify send permission")
		return
	}
	if !allowed {
		httpx.Error(w, http.StatusForbidden, "group send permission required")
		return
	}
	if err := tx.QueryRow(r.Context(), `
		UPDATE messages m
		SET text=$1,edited_at=NOW()
		WHERE m.id=$2 AND m.user_id=$3 AND m.deleted_at IS NULL AND chat_channel_visible(m.conversation_id,m.channel_id,$3) AND (m.expires_at IS NULL OR m.expires_at>statement_timestamp())
		  AND EXISTS (
			SELECT 1 FROM conversation_members cm
			WHERE cm.conversation_id=m.conversation_id AND cm.user_id=$3
			FOR SHARE
		  )
		RETURNING m.conversation_id`, body.Text, messageID, claims.UserID).Scan(&conversationID); err != nil {
		httpx.Error(w, http.StatusNotFound, "message not found or cannot be edited")
		return
	}
	if _, err := tx.Exec(r.Context(), `DELETE FROM message_translations WHERE message_id=$1`, messageID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot clear message translation")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save updated message")
		return
	}

	m, err := s.loadMessage(r.Context(), messageID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load edited message")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{
		Type: "message.updated", ConversationID: conversationID, Message: &m,
	})
	httpx.JSON(w, http.StatusOK, m)
}

func (s *server) deleteMessage(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	messageID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}

	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot recall message")
		return
	}
	defer tx.Rollback(ctx)
	var conversationID int64
	var expiresAt *time.Time
	if err := tx.QueryRow(ctx, `
		UPDATE messages m
		SET text='',deleted_at=NOW(),edited_at=NULL
		WHERE m.id=$1 AND m.user_id=$2 AND m.deleted_at IS NULL AND chat_channel_visible(m.conversation_id,m.channel_id,$2) AND (m.expires_at IS NULL OR m.expires_at>statement_timestamp())
		  AND EXISTS (
			SELECT 1 FROM conversation_members cm
			WHERE cm.conversation_id=m.conversation_id AND cm.user_id=$2
			FOR SHARE
		  )
		RETURNING m.conversation_id,m.expires_at`, messageID, claims.UserID).Scan(&conversationID, &expiresAt); err != nil {
		httpx.Error(w, http.StatusNotFound, "message not found or cannot be recalled")
		return
	}
	if s.rejectIfConversationLocked(w, r, conversationID, claims) {
		return
	}
	if expiresAt != nil {
		if err = enqueueExpiredMedia(ctx, tx, messageID, claims.UserID); err != nil {
			httpx.Error(w, 503, "cannot queue expired media")
			return
		}
	}
	for _, q := range []string{"DELETE FROM message_pins WHERE message_id=$1", "DELETE FROM message_attachments WHERE message_id=$1", "DELETE FROM message_translations WHERE message_id=$1"} {
		if _, err = tx.Exec(ctx, q, messageID); err != nil {
			httpx.Error(w, 503, "cannot recall message")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "cannot recall message")
		return
	}

	m, err := s.loadMessage(r.Context(), messageID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load recalled message")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{
		Type: "message.updated", ConversationID: conversationID, Message: &m,
	})
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{
		Type: "pins.updated", ConversationID: conversationID, MessageID: messageID,
	})
	httpx.JSON(w, http.StatusOK, m)
}

func (s *server) toggleMessageReaction(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	messageID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}

	var body struct {
		Emoji string `json:"emoji"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	if !validChatReactionEmoji(body.Emoji) {
		httpx.Error(w, http.StatusBadRequest, "unsupported reaction")
		return
	}

	var conversationID int64
	if err := s.db.QueryRow(r.Context(), `
		SELECT m.conversation_id FROM active_chat_messages m WHERE m.id=$1 AND m.deleted_at IS NULL AND chat_channel_visible(m.conversation_id,m.channel_id,$2)
		  AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		    (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))
	`, messageID, claims.UserID).Scan(&conversationID); err != nil {
		httpx.Error(w, http.StatusNotFound, "message not found")
		return
	}
	if !s.isMember(r.Context(), conversationID, claims.UserID) {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}
	if s.rejectIfConversationLocked(w, r, conversationID, claims) {
		return
	}

	if !s.allowDirectConversation(w, r, conversationID, claims.UserID) {
		return
	}

	// Serialize changes to the same message, including requests from multiple tabs.
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot update reaction")
		return
	}
	defer tx.Rollback(r.Context())

	var lockedID int64
	if err := tx.QueryRow(r.Context(), `
		SELECT id FROM active_chat_messages WHERE id=$1 AND deleted_at IS NULL AND chat_channel_visible(conversation_id,channel_id,$2) FOR UPDATE
	`, messageID, claims.UserID).Scan(&lockedID); err != nil {
		httpx.Error(w, http.StatusNotFound, "message not found")
		return
	}
	var previous string
	err = tx.QueryRow(r.Context(), `
		SELECT emoji FROM message_reactions
		WHERE message_id=$1 AND user_id=$2 ORDER BY created_at DESC, emoji DESC LIMIT 1
	`, messageID, claims.UserID).Scan(&previous)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusInternalServerError, "cannot read reaction")
		return
	}
	// Also works before the one-per-user index is installed, during a rolling deploy.
	if _, err := tx.Exec(r.Context(), `
		DELETE FROM message_reactions WHERE message_id=$1 AND user_id=$2
	`, messageID, claims.UserID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update reaction")
		return
	}
	if previous != body.Emoji {
		if _, err := tx.Exec(r.Context(), `
			INSERT INTO message_reactions(message_id,user_id,emoji) VALUES($1,$2,$3)
		`, messageID, claims.UserID, body.Emoji); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot save reaction")
			return
		}
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save reaction")
		return
	}

	m, err := s.loadMessage(r.Context(), messageID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load reaction")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{
		Type: "message.updated", ConversationID: conversationID, Message: &m,
	})
	httpx.JSON(w, http.StatusOK, m)
}
