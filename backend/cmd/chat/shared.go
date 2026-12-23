package main

import (
	"net/http"
	"strconv"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

type sharedContentPage struct {
	Items      []message `json:"items"`
	NextBefore *int64    `json:"nextBefore,omitempty"`
}

func (s *server) listSharedContent(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.isMember(r.Context(), conversationID, claims.UserID) {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}
	if s.rejectIfConversationLocked(w, r, conversationID, claims) || !s.allowDirectConversation(w, r, conversationID, claims.UserID) {
		return
	}

	channelID := int64(0)
	if raw := strings.TrimSpace(r.URL.Query().Get("channelId")); raw != "" {
		value, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || value < 0 {
			httpx.Error(w, 400, "invalid channel id")
			return
		}
		channelID = value
	}
	if channelID > 0 && !s.groupChannelExists(r.Context(), conversationID, channelID) {
		httpx.Error(w, 404, "channel not found")
		return
	}

	kind := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("kind")))
	if kind == "" {
		kind = "media"
	}
	if kind != "media" && kind != "files" && kind != "links" && kind != "audio" {
		httpx.Error(w, http.StatusBadRequest, "kind must be media, files, audio or links")
		return
	}

	limit := 48
	if raw := strings.TrimSpace(r.URL.Query().Get("limit")); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 1 || parsed > 50 {
			httpx.Error(w, http.StatusBadRequest, "limit must be between 1 and 50")
			return
		}
		limit = parsed
	}

	var before int64
	if raw := strings.TrimSpace(r.URL.Query().Get("before")); raw != "" {
		parsed, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || parsed <= 0 {
			httpx.Error(w, http.StatusBadRequest, "before must be a positive message id")
			return
		}
		before = parsed
	}

	rows, err := s.db.Query(r.Context(), `
		SELECT m.id,m.conversation_id,COALESCE(m.channel_id,0),m.user_id,u.username,u.display_name,m.text,m.created_at,m.expires_at
		FROM active_chat_messages m
		JOIN users u ON u.id=m.user_id
		JOIN conversation_members viewer ON viewer.conversation_id=m.conversation_id AND viewer.user_id=$5
		WHERE m.conversation_id=$1 AND COALESCE(m.channel_id,0)=$6 AND m.id>viewer.cleared_through_message_id
		  AND m.deleted_at IS NULL
		  AND (viewer.locked_at IS NULL OR $7::boolean)
		  AND (m.channel_id IS NULL OR EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.deleted_at IS NULL))
		  AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		    (b.blocker_id=$5 AND b.blocked_id=m.user_id) OR
		    (b.blocked_id=$5 AND b.blocker_id=m.user_id))
		  AND ($2::bigint=0 OR m.id<$2)
		  AND (
		    ($3='media' AND EXISTS (
		      SELECT 1 FROM message_attachments ma
		      WHERE ma.message_id=m.id AND ma.kind IN ('image','video')
		    ))
		    OR
		    ($3='files' AND EXISTS (
		      SELECT 1 FROM message_attachments ma
		      WHERE ma.message_id=m.id AND ma.kind IN ('file','audio')
		    ))
		    OR
		    ($3='links' AND m.text ~* 'https?://')
		    OR ($3='audio' AND EXISTS(SELECT 1 FROM message_attachments ma WHERE ma.message_id=m.id AND ma.kind='audio'))
		  )
		ORDER BY m.id DESC
		LIMIT $4
	`, conversationID, before, kind, limit, claims.UserID, channelID, s.isChatLockUnlocked(r.Context(), claims))
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load shared content")
		return
	}
	defer rows.Close()

	items := []message{}
	for rows.Next() {
		var item message
		if err := rows.Scan(
			&item.ID,
			&item.ConversationID,
			&item.ChannelID,
			&item.SenderID,
			&item.Sender,
			&item.SenderDisplayName,
			&item.Text,
			&item.CreatedAt,
			&item.ExpiresAt,
		); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot read shared content")
			return
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load shared content")
		return
	}
	if err := s.attachMessageMedia(r.Context(), items, claims.UserID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load shared attachments")
		return
	}

	if kind == "audio" {
		for i := range items {
			audio := items[i].Attachments[:0]
			for _, a := range items[i].Attachments {
				if a.Kind == "audio" {
					audio = append(audio, a)
				}
			}
			items[i].Attachments = audio
		}
	}
	page := sharedContentPage{Items: items}
	if len(items) == limit {
		next := items[len(items)-1].ID
		page.NextBefore = &next
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, page)
}
