package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"encoding/json"
	"errors"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"net/http"
	"strings"
	"time"
)

type groupChannel struct {
	ID                  int64      `json:"id"`
	ConversationID      int64      `json:"conversationId"`
	Name                string     `json:"name"`
	Description         string     `json:"description"`
	UnreadCount         int64      `json:"unreadCount"`
	LastMessage         string     `json:"lastMessage"`
	LastMessageAt       *time.Time `json:"lastMessageAt,omitempty"`
	LastMessageSender   string     `json:"lastMessageSender,omitempty"`
	LastMessageSenderID int64      `json:"lastMessageSenderId,omitempty"`
	AvatarURL           string     `json:"avatarUrl,omitempty"`
	Muted               bool       `json:"muted"`
	Private             bool       `json:"private"`
	OwnerAlwaysVisible  bool       `json:"ownerAlwaysVisible"`
}
type channelFields struct {
	Name        string  `json:"name"`
	Description string  `json:"description"`
	Private     *bool   `json:"private,omitempty"`
	MemberIDs   []int64 `json:"memberIds,omitempty"`
	NotifyGroup *bool   `json:"notifyGroup,omitempty"`
}

func validChannel(v channelFields) bool {
	return len(strings.TrimSpace(v.Name)) > 0 && len([]rune(v.Name)) <= 80 && len([]rune(v.Description)) <= 500
}
func (s *server) listGroupChannels(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if _, err := s.groupRole(r.Context(), id, claims.UserID); err != nil {
		httpx.Error(w, http.StatusForbidden, "not a group member")
		return
	}
	if s.rejectIfConversationLocked(w, r, id, claims) {
		return
	}
	rows, err := s.db.Query(r.Context(), `
WITH blocked_users AS MATERIALIZED (
  SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
  UNION SELECT blocker_id AS id FROM user_blocks WHERE blocked_id=$2
), rooms AS (
  SELECT 0::BIGINT id, $1::BIGINT conversation_id,
    'Thảo luận chung'::TEXT name, 'Kênh mặc định của nhóm'::TEXT description,
    COALESCE(c.group_avatar_ref,'')::TEXT avatar_ref,FALSE AS private FROM conversations c WHERE c.id=$1
  UNION ALL SELECT gc.id,gc.conversation_id,gc.name::TEXT,gc.description::TEXT,gc.avatar_ref::TEXT,gc.private
    FROM group_channels gc WHERE gc.conversation_id=$1 AND chat_channel_visible($1,gc.id,$2)
)
SELECT rooms.id,rooms.conversation_id,rooms.name,rooms.description,rooms.avatar_ref,rooms.private,
  COALESCE((SELECT n.muted FROM group_channel_notification_preferences n
    WHERE n.conversation_id=$1 AND n.user_id=$2 AND n.channel_id=rooms.id),FALSE),
  (SELECT COUNT(*) FROM (
    SELECT m.user_id FROM active_chat_messages m
    WHERE m.conversation_id=$1 AND m.channel_id=rooms.id
      AND m.id>GREATEST(COALESCE(gcr.last_read_message_id,cm.last_read_message_id),cm.cleared_through_message_id)
    UNION ALL
    SELECT m.user_id FROM active_chat_messages m
    WHERE rooms.id=0 AND m.conversation_id=$1 AND m.channel_id IS NULL
      AND m.id>GREATEST(COALESCE(gcr.last_read_message_id,cm.last_read_message_id),cm.cleared_through_message_id)
  ) m
    WHERE m.user_id<>$2 AND NOT EXISTS(SELECT 1 FROM blocked_users b WHERE b.id=m.user_id)
  ) unread_count,
  COALESCE(CASE WHEN latest.kind IN ('sticker','sticker_vi') THEN '[Sticker]' WHEN BTRIM(latest.text)<>'' THEN latest.text
    WHEN EXISTS(SELECT 1 FROM message_attachments ma WHERE ma.message_id=latest.id)
    THEN '[Tệp đính kèm]' ELSE '' END,'') last_message,
  latest.created_at last_message_at,
  COALESCE(NULLIF(BTRIM(sender.display_name),''),sender.username,'') last_message_sender,
  COALESCE(latest.user_id,0) last_message_sender_id
FROM rooms
JOIN conversation_members cm ON cm.conversation_id=$1 AND cm.user_id=$2
LEFT JOIN group_channel_reads gcr ON gcr.conversation_id=$1 AND gcr.user_id=$2 AND gcr.channel_id=rooms.id
LEFT JOIN LATERAL (
  -- Separate the default channel's NULL IDs from explicit channel IDs to use the channel index.
  SELECT candidate.id,candidate.text,candidate.kind,candidate.created_at,candidate.user_id FROM (
    (SELECT m.id,m.text,m.kind,m.created_at,m.user_id
     FROM active_chat_messages m WHERE m.conversation_id=$1 AND m.channel_id=rooms.id
       AND m.id>cm.cleared_through_message_id
       AND NOT EXISTS(SELECT 1 FROM blocked_users b WHERE b.id=m.user_id)
     ORDER BY m.id DESC LIMIT 1)
    UNION ALL
    (SELECT m.id,m.text,m.kind,m.created_at,m.user_id
     FROM active_chat_messages m WHERE rooms.id=0 AND m.conversation_id=$1 AND m.channel_id IS NULL
       AND m.id>cm.cleared_through_message_id
       AND NOT EXISTS(SELECT 1 FROM blocked_users b WHERE b.id=m.user_id)
     ORDER BY m.id DESC LIMIT 1)
  ) candidate ORDER BY candidate.id DESC LIMIT 1
) latest ON TRUE
LEFT JOIN users sender ON sender.id=latest.user_id
ORDER BY rooms.id LIMIT 31
`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 500, "cannot load channels")
		return
	}
	defer rows.Close()
	list := []groupChannel{}
	for rows.Next() {
		var item groupChannel
		var avatarRef string
		if err := rows.Scan(&item.ID, &item.ConversationID, &item.Name, &item.Description, &avatarRef, &item.Private, &item.Muted,
			&item.UnreadCount, &item.LastMessage, &item.LastMessageAt, &item.LastMessageSender, &item.LastMessageSenderID); err != nil {
			httpx.Error(w, 500, "cannot load channels")
			return
		}
		item.OwnerAlwaysVisible = item.Private
		if avatarRef != "" && s.storage != nil && s.storage.Configured() {
			if item.Private {
				item.AvatarURL = s.channelAvatarTicket(r.Context(), item.ID, claims.UserID)
			} else {
				item.AvatarURL, _ = s.storage.SignedGetURL(avatarRef, time.Hour)
			}
		}
		list = append(list, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load channels")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, list)
}

// markGroupChannelRead marks ONLY the selected room. It never advances another
// channel's cursor, and it cannot be used by someone outside the group.
func (s *server) markGroupChannelRead(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var body struct {
		ChannelID int64 `json:"channelId"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 256)).Decode(&body); err != nil || body.ChannelID < 0 {
		httpx.Error(w, 400, "invalid channel id")
		return
	}
	if _, err := s.groupRole(r.Context(), id, claims.UserID); err != nil {
		httpx.Error(w, 403, "not a group member")
		return
	}
	if !s.groupChannelVisible(r.Context(), id, body.ChannelID, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	var lastRead int64
	err := s.db.QueryRow(r.Context(), `
INSERT INTO group_channel_reads(conversation_id,user_id,channel_id,last_read_message_id)
SELECT cm.conversation_id,cm.user_id,$3,
  GREATEST(cm.cleared_through_message_id,COALESCE((
    SELECT MAX(m.id) FROM active_chat_messages m WHERE m.conversation_id=$1
      AND COALESCE(m.channel_id,0)=$3
      AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
        (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR
        (b.blocked_id=$2 AND b.blocker_id=m.user_id))
  ),0))
FROM conversation_members cm WHERE cm.conversation_id=$1 AND cm.user_id=$2 AND chat_channel_visible($1,$3,$2)
ON CONFLICT(conversation_id,user_id,channel_id)
DO UPDATE SET last_read_message_id=GREATEST(group_channel_reads.last_read_message_id,
  EXCLUDED.last_read_message_id),updated_at=NOW()
RETURNING last_read_message_id
`, id, claims.UserID, body.ChannelID).Scan(&lastRead)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot update channel read state")
		return
	}
	if _, err := s.db.Exec(r.Context(), `UPDATE conversation_members SET manual_unread=FALSE WHERE conversation_id=$1 AND user_id=$2 AND manual_unread`, id, claims.UserID); err != nil {
		httpx.Error(w, 500, "cannot clear unread marker")
		return
	}
	// Synchronize channel badges on the member's other logged-in devices.
	s.publishConversationEvent(r.Context(), []int64{claims.UserID}, realtimeEvent{Type: "conversation.updated", ConversationID: id})
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"conversationId": id, "channelId": body.ChannelID, "lastReadMessageId": lastRead})
}
func channelConflict(err error) bool {
	var e *pgconn.PgError
	return errors.As(err, &e) && e.Code == "23505"
}
func (s *server) createGroupChannel(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var body channelFields
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&body) != nil || !validChannel(body) {
		httpx.Error(w, 400, "invalid channel fields")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot create channel")
		return
	}
	defer tx.Rollback(r.Context())
	role, cfg, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || !groupPermission(role, cfg, "channel") {
		httpx.Error(w, 403, "group channel creation permission required")
		return
	}
	var locked int64
	if err = tx.QueryRow(r.Context(), `SELECT id FROM conversations WHERE id=$1 AND type='group' FOR UPDATE`, id).Scan(&locked); err != nil {
		httpx.Error(w, 404, "group not found")
		return
	}
	var count int
	if err = tx.QueryRow(r.Context(), `SELECT COUNT(*) FROM group_channels WHERE conversation_id=$1 AND deleted_at IS NULL`, id).Scan(&count); err != nil {
		httpx.Error(w, 500, "cannot create channel")
		return
	}
	if count >= 30 {
		httpx.Error(w, 409, "maximum 30 channels")
		return
	}
	private := body.Private != nil && *body.Private
	if len(body.MemberIDs) > 500 || (!private && len(body.MemberIDs) > 0) {
		httpx.Error(w, 400, "invalid channel members")
		return
	}
	var c groupChannel
	err = tx.QueryRow(r.Context(), `INSERT INTO group_channels(conversation_id,name,description,created_by,private)
  VALUES($1,$2,$3,$4,$5) RETURNING id,conversation_id,name,description,private`,
		id, strings.TrimSpace(body.Name), strings.TrimSpace(body.Description), claims.UserID, private).Scan(&c.ID, &c.ConversationID, &c.Name, &c.Description, &c.Private)
	if channelConflict(err) {
		httpx.Error(w, 409, "channel name already exists")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot create channel")
		return
	}
	if private {
		seen := map[int64]bool{}
		for _, uid := range append(body.MemberIDs, claims.UserID) {
			if uid <= 0 {
				httpx.Error(w, 400, "invalid channel member")
				return
			}
			if seen[uid] {
				continue
			}
			seen[uid] = true
			tag, e := tx.Exec(r.Context(), `INSERT INTO group_channel_members(channel_id,conversation_id,user_id)
 SELECT $1,$2,cm.user_id FROM conversation_members cm WHERE cm.conversation_id=$2 AND cm.user_id=$3`, c.ID, id, uid)
			if e != nil {
				httpx.Error(w, 503, "channel unavailable")
				return
			}
			if tag.RowsAffected() != 1 {
				httpx.Error(w, 404, "group member not found")
				return
			}
		}
	}
	c.OwnerAlwaysVisible = c.Private
	if writeGroupAudit(r.Context(), tx, id, claims.UserID, "channel.created", nil, map[string]any{"channelId": c.ID}) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot create channel")
		return
	}
	if body.NotifyGroup == nil || *body.NotifyGroup {
		s.publishConversationEvent(r.Context(), s.channelRecipients(r.Context(), id, c.ID, s.memberIDs(r.Context(), id)), realtimeEvent{Type: "conversation.updated", ConversationID: id})
	}
	httpx.JSON(w, 201, c)
}
func (s *server) updateGroupChannel(w http.ResponseWriter, r *http.Request) {
	s.mutateGroupChannel(w, r, false)
}
func (s *server) deleteGroupChannel(w http.ResponseWriter, r *http.Request) {
	s.mutateGroupChannel(w, r, true)
}
func (s *server) mutateGroupChannel(w http.ResponseWriter, r *http.Request, remove bool) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	channelID, ok := parseID(w, r.PathValue("channelId"))
	if !ok {
		return
	}
	var body channelFields
	if !remove && (json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&body) != nil || !validChannel(body)) {
		httpx.Error(w, 400, "invalid channel fields")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot modify channel")
		return
	}
	defer tx.Rollback(r.Context())
	role, cfg, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || !channelVisible(r.Context(), tx, id, channelID, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	if !canEditCommunityProfile(role, cfg) {
		httpx.Error(w, 403, "group edit permission required")
		return
	}
	if !remove && (body.Private != nil || len(body.MemberIDs) > 0) {
		httpx.Error(w, 400, "channel visibility cannot be changed")
		return
	}
	recipients := s.channelRecipients(r.Context(), id, channelID, s.memberIDs(r.Context(), id))
	var c groupChannel
	if remove {
		// Preserve messages/media for audit and referential integrity; hide this channel from members.
		err = tx.QueryRow(r.Context(), `UPDATE group_channels SET deleted_at=NOW()
   WHERE conversation_id=$1 AND id=$2 AND deleted_at IS NULL
   RETURNING id,conversation_id,name,description,private`, id, channelID).Scan(&c.ID, &c.ConversationID, &c.Name, &c.Description, &c.Private)
	} else {
		err = tx.QueryRow(r.Context(), `UPDATE group_channels SET name=$1,description=$2
   WHERE conversation_id=$3 AND id=$4 AND deleted_at IS NULL RETURNING id,conversation_id,name,description,private`,
			strings.TrimSpace(body.Name), strings.TrimSpace(body.Description), id, channelID).Scan(&c.ID, &c.ConversationID, &c.Name, &c.Description, &c.Private)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	if channelConflict(err) {
		httpx.Error(w, 409, "channel name already exists")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot modify channel")
		return
	}
	action := "channel.updated"
	if remove {
		action = "channel.deleted"
	}
	if writeGroupAudit(r.Context(), tx, id, claims.UserID, action, nil, map[string]any{"channelId": channelID}) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot modify channel")
		return
	}
	c.OwnerAlwaysVisible = c.Private
	s.publishConversationEvent(r.Context(), recipients, realtimeEvent{Type: "conversation.updated", ConversationID: id})
	httpx.JSON(w, 200, c)
}
