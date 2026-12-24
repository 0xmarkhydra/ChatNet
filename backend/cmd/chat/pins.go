package main

import (
	"errors"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type pinnedMessage struct {
	Message             message   `json:"message"`
	PinnedAt            time.Time `json:"pinnedAt"`
	PinnedByID          int64     `json:"pinnedById,omitempty"`
	PinnedByUsername    string    `json:"pinnedByUsername,omitempty"`
	PinnedByDisplayName string    `json:"pinnedByDisplayName,omitempty"`
}

type pinRow struct {
	id               int64
	at               time.Time
	actorID          int64
	actorUsername    string
	actorDisplayName string
}

func loadPinnedMessages(pins []pinRow, load func(int64) (message, error)) ([]pinnedMessage, error) {
	items := make([]pinnedMessage, 0, len(pins))
	for _, pin := range pins {
		m, err := load(pin.id)
		// A message can disappear or become blocked after the pins query.
		if errors.Is(err, pgx.ErrNoRows) {
			continue
		}
		if err != nil {
			return nil, err
		}
		if !m.Deleted {
			items = append(items, pinnedMessage{Message: m, PinnedAt: pin.at, PinnedByID: pin.actorID, PinnedByUsername: pin.actorUsername, PinnedByDisplayName: pin.actorDisplayName})
		}
	}
	return items, nil
}

// Conversation pins belong to one user, not the whole group.
func (s *server) setConversationPin(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.isMember(r.Context(), id, claims.UserID) {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}
	if !s.allowDirectConversation(w, r, id, claims.UserID) {
		return
	}

	if s.rejectIfConversationLocked(w, r, id, claims) {
		return
	}
	pinned := r.Method == http.MethodPut
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot change conversation pin")
		return
	}
	defer tx.Rollback(r.Context())
	var pinnedAt *time.Time
	err = tx.QueryRow(r.Context(), `
		UPDATE conversation_members
		SET pinned_at=CASE WHEN $3::boolean THEN COALESCE(pinned_at,NOW()) ELSE NULL END
		WHERE conversation_id=$1 AND user_id=$2
		RETURNING pinned_at`, id, claims.UserID, pinned).Scan(&pinnedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot change conversation pin")
		return
	}
	if pinned {
		if _, err = tx.Exec(r.Context(), "DELETE FROM conversation_archives WHERE conversation_id=$1 AND user_id=$2", id, claims.UserID); err != nil {
			httpx.Error(w, 500, "cannot change conversation pin")
			return
		}
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot change conversation pin")
		return
	}
	s.publishConversationEvent(r.Context(), []int64{claims.UserID}, realtimeEvent{
		Type: "conversation.updated", ConversationID: id,
	})
	httpx.JSON(w, http.StatusOK, map[string]any{"conversationId": id, "pinned": pinnedAt != nil})
}

// Only current members see shared pins. Blocked senders' messages are never returned.
func (s *server) listPinnedMessages(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.isMember(r.Context(), id, claims.UserID) {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}
	if s.rejectIfConversationLocked(w, r, id, claims) {
		return
	}
	if !s.allowDirectConversation(w, r, id, claims.UserID) {
		return
	}

	rows, err := s.db.Query(r.Context(), `
		SELECT mp.message_id,mp.pinned_at,COALESCE(pu.id,0),COALESCE(pu.username,''),COALESCE(pu.display_name,'')
		FROM message_pins mp
		JOIN active_chat_messages m ON m.id=mp.message_id
		LEFT JOIN users pu ON pu.id=mp.pinned_by
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b
		    WHERE (b.blocker_id=$2 AND b.blocked_id=pu.id)
		       OR (b.blocked_id=$2 AND b.blocker_id=pu.id)
		  )
		WHERE m.conversation_id=$1 AND m.deleted_at IS NULL AND chat_channel_visible(m.conversation_id,m.channel_id,$2)
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b
		    WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id)
		       OR (b.blocked_id=$2 AND b.blocker_id=m.user_id)
		  )
		ORDER BY mp.pinned_at DESC, mp.message_id DESC
		LIMIT 100`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load pinned messages")
		return
	}
	pins := []pinRow{}
	for rows.Next() {
		var item pinRow
		if err := rows.Scan(&item.id, &item.at, &item.actorID, &item.actorUsername, &item.actorDisplayName); err != nil {
			rows.Close()
			httpx.Error(w, http.StatusInternalServerError, "cannot load pinned messages")
			return
		}
		pins = append(pins, item)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load pinned messages")
		return
	}
	items, err := loadPinnedMessages(pins, func(id int64) (message, error) {
		return s.loadMessage(r.Context(), id, claims.UserID)
	})
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load pinned messages")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

// A conversation member can change shared message pins regardless of group role.
// Membership is enforced by the conversation_members join in setMessagePin.
func canChangeMessagePin(conversationType string) bool {
	return conversationType == "direct" || conversationType == "group"
}

func (s *server) setMessagePin(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	pinned := r.Method == http.MethodPut
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot change message pin")
		return
	}
	defer tx.Rollback(r.Context())

	var conversationID, senderID int64
	var conversationType string
	var deleted bool
	// Match governance's parent-before-membership lock order.
	var parent int64
	err = tx.QueryRow(r.Context(), `SELECT c.id FROM conversations c
 JOIN active_chat_messages m ON m.conversation_id=c.id WHERE m.id=$1 AND chat_channel_visible(m.conversation_id,m.channel_id,$2) FOR SHARE OF c`, id, claims.UserID).Scan(&parent)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "message unavailable or not a member")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot check message pin permissions")
		return
	}
	err = tx.QueryRow(r.Context(), `
		SELECT m.conversation_id,m.user_id,c.type,m.deleted_at IS NOT NULL
		FROM active_chat_messages m
		JOIN conversations c ON c.id=m.conversation_id
		JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
		WHERE m.id=$1 AND chat_channel_visible(m.conversation_id,m.channel_id,$2)
		FOR SHARE OF m,cm`, id, claims.UserID).
		Scan(&conversationID, &senderID, &conversationType, &deleted)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusForbidden, "message unavailable or not a member")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot check message pin permissions")
		return
	}
	if s.rejectIfConversationLocked(w, r, conversationID, claims) {
		return
	}
	if !canChangeMessagePin(conversationType) {
		httpx.Error(w, http.StatusForbidden, "unsupported conversation type")
		return
	}
	if conversationType == "group" {
		// The parent is already locked; re-read the current settings.
		role, cfg, err := groupGovernanceTx(r.Context(), tx, conversationID, claims.UserID, false)
		if err != nil || !groupPermission(role, cfg, "pin") {
			httpx.Error(w, 403, "group pin permission required")
			return
		}
	}
	if deleted && pinned {
		httpx.Error(w, http.StatusConflict, "cannot pin a recalled message")
		return
	}
	if !s.allowDirectConversation(w, r, conversationID, claims.UserID) {
		return
	}
	blocked, err := s.blockedPair(r.Context(), claims.UserID, senderID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot check message permissions")
		return
	}
	if blocked {
		httpx.Error(w, http.StatusForbidden, "message unavailable")
		return
	}

	var changed bool
	if pinned {
		tag, execErr := tx.Exec(r.Context(), `
			INSERT INTO message_pins(message_id,pinned_by) VALUES($1,$2)
			ON CONFLICT(message_id) DO NOTHING`, id, claims.UserID)
		err = execErr
		changed = err == nil && tag.RowsAffected() > 0
	} else {
		tag, execErr := tx.Exec(r.Context(), `DELETE FROM message_pins WHERE message_id=$1`, id)
		err = execErr
		changed = err == nil && tag.RowsAffected() > 0
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot change message pin")
		return
	}
	if changed && conversationType == "group" {
		action := "message.unpinned"
		if pinned {
			action = "message.pinned"
		}
		if err := writeGroupAudit(r.Context(), tx, conversationID, claims.UserID,
			action, nil, map[string]any{"messageId": id}); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot record message pin action")
			return
		}
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot change message pin")
		return
	}
	if changed {
		s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{
			Type: "pins.updated", ConversationID: conversationID, MessageID: id,
		})
	}
	httpx.JSON(w, http.StatusOK, map[string]any{
		"conversationId": conversationID, "messageId": id, "pinned": pinned,
	})
}
