package main

import (
	"context"
	"errors"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

func (s *server) setConversationArchive(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 500, "cannot change archive")
		return
	}
	defer tx.Rollback(ctx)
	var locked bool
	err = tx.QueryRow(ctx, `SELECT locked_at IS NOT NULL FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 FOR UPDATE`, room, claims.UserID).Scan(&locked)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot change archive")
		return
	}
	if locked && !s.isChatLockUnlocked(ctx, claims) {
		httpx.JSON(w, http.StatusLocked, map[string]any{"error": "chat_locked"})
		return
	}
	archived := r.Method == http.MethodPut
	if archived {
		_, err = tx.Exec(ctx, "UPDATE conversation_members SET pinned_at=NULL WHERE conversation_id=$1 AND user_id=$2", room, claims.UserID)
		if err == nil {
			_, err = tx.Exec(ctx, `INSERT INTO conversation_archives(conversation_id,user_id) VALUES($1,$2)
 ON CONFLICT(conversation_id,user_id) DO NOTHING`, room, claims.UserID)
		}
	} else {
		_, err = tx.Exec(ctx, "DELETE FROM conversation_archives WHERE conversation_id=$1 AND user_id=$2", room, claims.UserID)
	}
	if err != nil {
		httpx.Error(w, 500, "cannot change archive")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 500, "cannot change archive")
		return
	}
	s.publishConversationEvent(ctx, []int64{claims.UserID}, realtimeEvent{Type: "conversation.updated", ConversationID: room})
	httpx.JSON(w, 200, map[string]any{"conversationId": room, "archived": archived})
}

// New accepted messages clear only the archive rows for eligible viewers. A
// separate table avoids upgrading the sender/recipient membership locks in
// concurrent sends. Lock archive rows in a stable order before deleting them.
func unarchiveForMessage(ctx context.Context, tx pgx.Tx, room, sender, channelID int64) ([]int64, error) {
	rows, err := tx.Query(ctx, `WITH eligible AS (
 SELECT a.user_id FROM conversation_archives a
 WHERE a.conversation_id=$1 AND chat_channel_visible($1,$3,a.user_id)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
  (b.blocker_id=a.user_id AND b.blocked_id=$2) OR (b.blocked_id=a.user_id AND b.blocker_id=$2))
 AND NOT EXISTS(SELECT 1 FROM group_notification_preferences p WHERE p.conversation_id=$1 AND p.user_id=a.user_id
  AND (NOT p.message_notifications OR COALESCE(p.muted_until>NOW(),FALSE)))
 AND NOT EXISTS(SELECT 1 FROM group_channel_notification_preferences p WHERE p.conversation_id=$1 AND p.user_id=a.user_id
  AND p.channel_id=$3 AND p.muted)
 ORDER BY a.user_id FOR UPDATE OF a)
 DELETE FROM conversation_archives a USING eligible e WHERE a.conversation_id=$1 AND chat_channel_visible($1,$3,a.user_id) AND a.user_id=e.user_id RETURNING a.user_id`, room, sender, channelID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (s *server) notifyUnarchived(ctx context.Context, room int64, ids []int64) {
	if len(ids) > 0 && s.redis != nil {
		s.publishConversationEvent(ctx, ids, realtimeEvent{Type: "conversation.updated", ConversationID: room})
	}
}
