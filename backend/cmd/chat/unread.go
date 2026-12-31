package main

import (
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

// A bounded response for native badges; never infer a total from a paginated list.
// Visibility matches listConversations: membership, direct blocks, and blocked senders in groups.
func (s *server) unreadSummary(w http.ResponseWriter, r *http.Request) {
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, http.StatusUnauthorized, "authentication required")
		return
	}
	chatLockUnlocked := s.isChatLockUnlocked(r.Context(), claims)
	var count int64
	err := s.db.QueryRow(r.Context(), `
		-- Compute visibility and cursors once per room/channel.
		WITH blocked_users AS MATERIALIZED (
		  SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$1
		  UNION SELECT blocker_id AS id FROM user_blocks WHERE blocked_id=$1
		), rooms AS MATERIALIZED (
		  SELECT cm.conversation_id,cm.last_read_message_id,cm.cleared_through_message_id,c.type
		  FROM conversation_members cm JOIN conversations c ON c.id=cm.conversation_id
		  WHERE cm.user_id=$1
		    AND NOT EXISTS(SELECT 1 FROM conversation_archives a WHERE a.conversation_id=cm.conversation_id AND a.user_id=cm.user_id)
		    AND (cm.locked_at IS NULL OR $2::boolean)
		    AND (c.type<>'direct' OR NOT EXISTS(
		      SELECT 1 FROM conversation_members other JOIN blocked_users b ON b.id=other.user_id
		      WHERE other.conversation_id=c.id AND other.user_id<>$1
		    ))
		), visible_reads AS MATERIALIZED (
		  SELECT r.conversation_id,ch.id,
		    GREATEST(r.cleared_through_message_id,COALESCE(gcr.last_read_message_id,r.last_read_message_id)) AS last_read
		  FROM rooms r
		  CROSS JOIN LATERAL (
		    SELECT 0::bigint AS id
		    UNION ALL SELECT gc.id FROM group_channels gc
		      WHERE gc.conversation_id=r.conversation_id AND gc.id<>0
		        AND chat_channel_visible(r.conversation_id,gc.id,$1)
		  ) ch
		  LEFT JOIN group_channel_reads gcr ON r.type='group'
		    AND gcr.conversation_id=r.conversation_id AND gcr.user_id=$1 AND gcr.channel_id=ch.id
		)
		-- Separate NULL and explicit channel IDs to use the channel index.
		SELECT COUNT(*) FROM (
		  SELECT m.user_id FROM visible_reads v
		  JOIN active_chat_messages m ON m.conversation_id=v.conversation_id
		    AND m.channel_id=v.id AND m.id>v.last_read
		  UNION ALL
		  SELECT m.user_id FROM visible_reads v
		  JOIN active_chat_messages m ON m.conversation_id=v.conversation_id
		    AND m.channel_id IS NULL AND m.id>v.last_read
		  WHERE v.id=0
		) m
		WHERE m.user_id<>$1
		  AND NOT EXISTS(SELECT 1 FROM blocked_users b WHERE b.id=m.user_id)`, claims.UserID, chatLockUnlocked).Scan(&count)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load unread count")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]int64{"unreadCount": count})
}
