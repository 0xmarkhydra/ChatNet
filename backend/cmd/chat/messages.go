package main

import (
	"context"
	"github.com/jackc/pgx/v5"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/searchx"
)

type message struct {
	Kind                 string              `json:"kind,omitempty"`
	SavedKind            string              `json:"savedKind,omitempty"`
	SavedSourceID        *int64              `json:"savedSourceId,omitempty"`
	ID                   int64               `json:"id"`
	ClientID             string              `json:"clientId,omitempty"`
	ConversationID       int64               `json:"conversationId"`
	ChannelID            int64               `json:"channelId,omitempty"`
	SenderID             int64               `json:"senderId"`
	Sender               string              `json:"sender"`
	SenderDisplayName    string              `json:"senderDisplayName,omitempty"`
	Text                 string              `json:"text"`
	Forwarded            bool                `json:"forwarded,omitempty"`
	Silent               bool                `json:"silent,omitempty"`
	ExpiresAt            *time.Time          `json:"expiresAt,omitempty"`
	ReplyToStoryID       *int64              `json:"replyToStoryId,omitempty"`
	ReplyToMessageID     *int64              `json:"replyToMessageId,omitempty"`
	ReplyToSender        string              `json:"replyToSender,omitempty"`
	ReplyToDisplayName   string              `json:"replyToDisplayName,omitempty"`
	ReplyToText          string              `json:"replyToText,omitempty"`
	EditedAt             *time.Time          `json:"editedAt,omitempty"`
	Deleted              bool                `json:"deleted,omitempty"`
	Reactions            []messageReaction   `json:"reactions,omitempty"`
	ReadByUserIDs        []int64             `json:"readByUserIds,omitempty"`
	FirstUnreadMessageID *int64              `json:"firstUnreadMessageId,omitempty"`
	TranslatedText       string              `json:"translatedText,omitempty"`
	TranslationLanguage  string              `json:"translationLanguage,omitempty"`
	Attachments          []mediax.Attachment `json:"attachments,omitempty"`
	CreatedAt            time.Time           `json:"createdAt"`
}

type messageReaction struct {
	Emoji string `json:"emoji"`
	Count int    `json:"count"`
	Mine  bool   `json:"mine"`
}

func searchDateBounds(fromDate, toDate *time.Time, offsetMinutes int) (from, to time.Time) {
	offset := time.Duration(offsetMinutes) * time.Minute
	if fromDate != nil {
		from = fromDate.Add(offset)
	}
	if toDate != nil {
		to = toDate.AddDate(0, 0, 1).Add(offset)
	}
	return
}

func nullableSearchTime(source *time.Time, value time.Time) *time.Time {
	if source == nil {
		return nil
	}
	return &value
}

var messageSearchCTEs = searchx.LiteralFoldPatternCTEs("$6")

func (s *server) listMessages(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok || !s.isMember(r.Context(), conversationID, claims.UserID) {
		if ok {
			httpx.Error(w, http.StatusForbidden, "not a conversation member")
		}
		return
	}
	if s.rejectIfConversationLocked(w, r, conversationID, claims) {
		return
	}
	// Existing participants may read their chat history after a block.
	// Mutations and media downloads still enforce the block policy.
	channelID := int64(0)
	if raw := r.URL.Query().Get("channelId"); raw != "" {
		value, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || value < 0 {
			httpx.Error(w, 400, "invalid channel id")
			return
		}
		channelID = value
	}
	if channelID > 0 && !s.groupChannelVisible(r.Context(), conversationID, channelID, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	target := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("target")))
	if target != "" && !validTranslationTarget(target) {
		httpx.Error(w, http.StatusBadRequest, "unsupported translation language")
		return
	}
	limit := 200
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 200 {
			httpx.Error(w, http.StatusBadRequest, "invalid limit (1-200)")
			return
		}
		limit = n
	}
	var before int64
	if raw := r.URL.Query().Get("before"); raw != "" {
		n, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || n < 1 {
			httpx.Error(w, http.StatusBadRequest, "invalid before cursor")
			return
		}
		before = n
	}

	after := int64(-1)
	order := "DESC"
	if raw := r.URL.Query().Get("after"); raw != "" {
		n, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || n < 0 || before != 0 {
			httpx.Error(w, http.StatusBadRequest, "invalid after cursor")
			return
		}
		after, order = n, "ASC"
	}

	keyword := strings.TrimSpace(r.URL.Query().Get("search"))
	sender := strings.TrimSpace(r.URL.Query().Get("sender"))
	if len([]rune(keyword)) > 200 || len([]rune(sender)) > 100 {
		httpx.Error(w, http.StatusBadRequest, "search filter too long")
		return
	}
	var fromDate, toDate *time.Time
	for _, filter := range []struct {
		raw    string
		output **time.Time
	}{
		{r.URL.Query().Get("from"), &fromDate},
		{r.URL.Query().Get("to"), &toDate},
	} {
		if filter.raw == "" {
			continue
		}
		parsed, err := time.Parse("2006-01-02", filter.raw)
		if err != nil {
			httpx.Error(w, http.StatusBadRequest, "invalid date filter (YYYY-MM-DD)")
			return
		}
		*filter.output = &parsed
	}
	if fromDate != nil && toDate != nil && fromDate.After(*toDate) {
		httpx.Error(w, http.StatusBadRequest, "invalid date range")
		return
	}
	// Browser date inputs represent days in the viewer's local timezone.
	// JavaScript getTimezoneOffset() is UTC minus local time in minutes.
	var tzOffset int
	if raw := r.URL.Query().Get("tzOffset"); raw != "" {
		value, err := strconv.Atoi(raw)
		if err != nil || value < -840 || value > 840 {
			httpx.Error(w, http.StatusBadRequest, "invalid timezone offset")
			return
		}
		tzOffset = value
	}
	from, to := searchDateBounds(fromDate, toDate, tzOffset)
	kind := r.URL.Query().Get("kind")
	if kind != "" && !validSavedKind(kind) {
		httpx.Error(w, 400, "invalid saved kind")
		return
	}

	searchCTEs := ""
	search := "strpos(" + searchx.FoldSQL("m.text") + ", " + searchx.FoldSQL("$6") + ")>0"
	messageChannel, unreadChannel := "COALESCE(m.channel_id,0)=$10", "COALESCE(um.channel_id,0)=$10"
	if channelID > 0 {
		messageChannel, unreadChannel = "m.channel_id=$10", "um.channel_id=$10"
	}
	if keyword != "" {
		searchCTEs = messageSearchCTEs + ", "
		search = "CASE WHEN (lower(m.text) COLLATE \"C\") ~ (SELECT pattern FROM search_pattern) THEN true ELSE false END"
	}
	clearedFilter := "m.id>viewer.cleared_through_message_id"
	beforeFilter, afterFilter := "($3::bigint=0 OR m.id<$3)", "($11::bigint<0 OR m.id>$11)"
	kindFilter := `($12::text='' OR (sc.saved_owner_id=$5 AND m.deleted_at IS NULL AND COALESCE(m.saved_kind,CASE WHEN m.kind IN ('location','live_location') THEN 'location' WHEN EXISTS(SELECT 1 FROM message_attachments a WHERE a.message_id=m.id) THEN 'file' ELSE 'note' END)=$12))`
	searchFilter := "($6::text='' OR (m.deleted_at IS NULL AND " + search + "))"
	otherFilters := `($7::text='' OR lower(u.username)=lower($7))
		  AND ($8::timestamptz IS NULL OR m.created_at >= $8)
		  AND ($9::timestamptz IS NULL OR m.created_at < $9)`
	// Unfiltered history pages can use an ordered index scan under generic plans too.
	if keyword == "" && sender == "" && fromDate == nil && toDate == nil && kind == "" {
		clearedFilter = "m.id>(SELECT vm.cleared_through_message_id FROM conversation_members vm WHERE vm.conversation_id=$1 AND vm.user_id=$5)"
		beforeFilter = "$3::bigint=0"
		if before > 0 {
			beforeFilter = "m.id<$3"
		}
		afterFilter = "$11::bigint<0"
		if after >= 0 {
			afterFilter = "m.id>$11"
		}
		kindFilter, searchFilter = "$12::text=''", "$6::text=''"
		otherFilters = "$7::text='' AND $8::timestamptz IS NULL AND $9::timestamptz IS NULL"
	}
	rows, err := s.db.Query(r.Context(), `
		-- Member/channel visibility and blocks are invariant within this page.
		WITH `+searchCTEs+`visible_receipts AS MATERIALIZED (
			SELECT cmr.user_id,cmr.last_read_message_id FROM conversation_members cmr
			WHERE cmr.conversation_id=$1 AND chat_channel_visible($1,$10,cmr.user_id)
			  AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
			    (b.blocker_id=$5 AND b.blocked_id=cmr.user_id) OR (b.blocked_id=$5 AND b.blocker_id=cmr.user_id))
		)
		SELECT m.id,m.conversation_id,COALESCE(m.channel_id,0),m.user_id,u.username,u.display_name,COALESCE(m.client_id,''),m.text,
		       CASE WHEN rm.id IS NULL THEN NULL ELSE m.reply_to_message_id END,COALESCE(ru.username,''),COALESCE(ru.display_name,''),COALESCE(rm.text,''),
		       m.forwarded,m.silent,m.expires_at,m.edited_at,(m.deleted_at IS NOT NULL),CASE WHEN m.deleted_at IS NULL THEN m.reply_to_story_id ELSE NULL END,
		       ARRAY(
		           SELECT cmr.user_id
		           FROM visible_receipts cmr
		           WHERE cmr.user_id<>m.user_id AND cmr.last_read_message_id>=m.id
		           ORDER BY cmr.user_id
		       ),
		       COALESCE(mt.translated_text,''),COALESCE(mt.target_language,''),m.created_at,m.kind,
 CASE WHEN sc.saved_owner_id=$5 AND m.deleted_at IS NULL THEN COALESCE(m.saved_kind,CASE WHEN m.kind IN ('location','live_location') THEN 'location' WHEN EXISTS(SELECT 1 FROM message_attachments a WHERE a.message_id=m.id) THEN 'file' ELSE 'note' END) ELSE '' END,
 CASE WHEN sc.saved_owner_id=$5 AND m.deleted_at IS NULL THEN m.saved_source_id END,
               COALESCE((SELECT um.id FROM active_chat_messages um
                WHERE um.conversation_id=$1 AND `+unreadChannel+` AND chat_channel_visible($1,$10,$5)
                  AND um.user_id<>$5 AND um.id>(SELECT GREATEST(uv.cleared_through_message_id,
                    CASE WHEN uc.type='group' THEN COALESCE((
                      SELECT gcr.last_read_message_id FROM group_channel_reads gcr
                      WHERE gcr.conversation_id=$1 AND gcr.user_id=$5 AND gcr.channel_id=$10
                    ),uv.last_read_message_id) ELSE uv.last_read_message_id END)
                    FROM conversation_members uv JOIN conversations uc ON uc.id=uv.conversation_id
                    WHERE uv.conversation_id=$1 AND uv.user_id=$5)
                  AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
                    (b.blocker_id=$5 AND b.blocked_id=um.user_id) OR
                    (b.blocked_id=$5 AND b.blocker_id=um.user_id)) ORDER BY um.id ASC LIMIT 1),0)
		FROM active_chat_messages m
		JOIN users u ON u.id=m.user_id
		JOIN conversations sc ON sc.id=m.conversation_id
		JOIN conversation_members viewer ON viewer.conversation_id=m.conversation_id AND viewer.user_id=$5
		LEFT JOIN active_chat_messages rm ON rm.id=m.reply_to_message_id AND chat_channel_visible(rm.conversation_id,rm.channel_id,$5) AND rm.id>viewer.cleared_through_message_id
		  AND (EXISTS(SELECT 1 FROM conversations rc WHERE rc.id=m.conversation_id AND rc.type='direct')
		    OR NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		      (b.blocker_id=$5 AND b.blocked_id=rm.user_id) OR (b.blocked_id=$5 AND b.blocker_id=rm.user_id)))
		LEFT JOIN users ru ON ru.id=rm.user_id
		LEFT JOIN message_translations mt
		  ON mt.message_id=m.id AND mt.target_language=$2
		WHERE m.conversation_id=$1 AND (sc.saved_owner_id IS NULL OR sc.saved_owner_id=$5) AND `+clearedFilter+` AND `+messageChannel+` AND chat_channel_visible($1,$10,$5) AND `+beforeFilter+` AND `+afterFilter+`
 AND `+kindFilter+`
		  AND (EXISTS(SELECT 1 FROM conversations dc WHERE dc.id=m.conversation_id AND dc.type='direct')
		    OR NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		      (b.blocker_id=$5 AND b.blocked_id=m.user_id) OR (b.blocked_id=$5 AND b.blocker_id=m.user_id)))
		  AND `+searchFilter+`
		  AND `+otherFilters+`
		ORDER BY m.id `+order+` LIMIT $4`, conversationID, target, before, limit, claims.UserID, keyword, sender, nullableSearchTime(fromDate, from), nullableSearchTime(toDate, to), channelID, after, kind)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load messages")
		return
	}
	defer rows.Close()

	items := []message{}
	for rows.Next() {
		var m message
		if rows.Scan(
			&m.ID, &m.ConversationID, &m.ChannelID, &m.SenderID, &m.Sender, &m.SenderDisplayName, &m.ClientID, &m.Text,
			&m.ReplyToMessageID, &m.ReplyToSender, &m.ReplyToDisplayName, &m.ReplyToText,
			&m.Forwarded, &m.Silent, &m.ExpiresAt, &m.EditedAt, &m.Deleted, &m.ReplyToStoryID, &m.ReadByUserIDs,
			&m.TranslatedText, &m.TranslationLanguage, &m.CreatedAt, &m.Kind, &m.SavedKind, &m.SavedSourceID, &m.FirstUnreadMessageID,
		) == nil {
			if m.Deleted {
				m.Text = ""
				m.TranslatedText = ""
			}
			items = append(items, m)
		}
	}
	for i, j := 0, len(items)-1; after < 0 && i < j; i, j = i+1, j-1 {
		items[i], items[j] = items[j], items[i]
	}
	if err := s.attachMessageMedia(r.Context(), items, claims.UserID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load message attachments")
		return
	}
	if err := s.attachMessageReactions(r.Context(), claims.UserID, items); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load message reactions")
		return
	}
	// Messages that expired while the page loaded are left out.
	visible := items[:0]
	for _, m := range items {
		if m.ExpiresAt == nil || time.Now().Before(*m.ExpiresAt) {
			visible = append(visible, m)
		}
	}
	httpx.JSON(w, http.StatusOK, visible)
}

// loadMessageRecord loads the viewer-scoped row without attachments or reactions.
// Use loadMessage for the complete message returned to a client.
func (s *server) loadMessageRecord(ctx context.Context, messageID, viewerID int64) (message, error) {
	var m message
	err := s.db.QueryRow(ctx, `
		SELECT m.id,m.conversation_id,COALESCE(m.channel_id,0),m.user_id,u.username,u.display_name,COALESCE(m.client_id,''),m.text,
		       CASE WHEN rm.id IS NULL THEN NULL ELSE m.reply_to_message_id END,COALESCE(ru.username,''),COALESCE(ru.display_name,''),COALESCE(rm.text,''),
		       m.forwarded,m.silent,m.expires_at,m.edited_at,(m.deleted_at IS NOT NULL),CASE WHEN m.deleted_at IS NULL THEN m.reply_to_story_id ELSE NULL END,
		       ARRAY(
		           SELECT cmr.user_id
		           FROM conversation_members cmr
		           WHERE cmr.conversation_id=m.conversation_id
		             AND cmr.user_id<>m.user_id
		             AND cmr.last_read_message_id>=m.id AND chat_channel_visible(m.conversation_id,m.channel_id,cmr.user_id)
		             AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		               (b.blocker_id=$2 AND b.blocked_id=cmr.user_id) OR (b.blocked_id=$2 AND b.blocker_id=cmr.user_id))
		           ORDER BY cmr.user_id
		       ),
		       m.created_at,m.kind,
 CASE WHEN sc.saved_owner_id=$2 AND m.deleted_at IS NULL THEN COALESCE(m.saved_kind,CASE WHEN m.kind IN ('location','live_location') THEN 'location' WHEN EXISTS(SELECT 1 FROM message_attachments a WHERE a.message_id=m.id) THEN 'file' ELSE 'note' END) ELSE '' END,
 CASE WHEN sc.saved_owner_id=$2 AND m.deleted_at IS NULL THEN m.saved_source_id END
		FROM active_chat_messages m
		JOIN users u ON u.id=m.user_id
		JOIN conversations sc ON sc.id=m.conversation_id
		LEFT JOIN active_chat_messages rm ON rm.id=m.reply_to_message_id AND chat_channel_visible(rm.conversation_id,rm.channel_id,$2) AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		  (b.blocker_id=$2 AND b.blocked_id=rm.user_id) OR (b.blocked_id=$2 AND b.blocker_id=rm.user_id))
		LEFT JOIN users ru ON ru.id=rm.user_id
		WHERE m.id=$1 AND chat_channel_visible(m.conversation_id,m.channel_id,$2) AND (sc.saved_owner_id IS NULL OR sc.saved_owner_id=$2) AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		  (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))`, messageID, viewerID).Scan(
		&m.ID, &m.ConversationID, &m.ChannelID, &m.SenderID, &m.Sender, &m.SenderDisplayName, &m.ClientID, &m.Text,
		&m.ReplyToMessageID, &m.ReplyToSender, &m.ReplyToDisplayName, &m.ReplyToText,
		&m.Forwarded, &m.Silent, &m.ExpiresAt, &m.EditedAt, &m.Deleted, &m.ReplyToStoryID, &m.ReadByUserIDs, &m.CreatedAt, &m.Kind, &m.SavedKind, &m.SavedSourceID,
	)
	if err != nil {
		return message{}, err
	}
	if m.Deleted {
		m.Text = ""
	}
	return m, nil
}

func (s *server) loadMessage(ctx context.Context, messageID, viewerID int64) (message, error) {
	m, err := s.loadMessageRecord(ctx, messageID, viewerID)
	if err != nil {
		return message{}, err
	}
	items := []message{m}
	if err := s.attachMessageMedia(ctx, items, viewerID); err != nil {
		return message{}, err
	}
	if err := s.attachMessageReactions(ctx, viewerID, items); err != nil {
		return message{}, err
	}
	if m.ExpiresAt != nil && !time.Now().Before(*m.ExpiresAt) {
		return message{}, pgx.ErrNoRows
	}
	return items[0], nil
}

func (s *server) attachMessageMedia(ctx context.Context, items []message, viewerID int64) error {
	if len(items) == 0 {
		return nil
	}
	ids := make([]int64, 0, len(items))
	indexByID := make(map[int64]int, len(items))
	for i := range items {
		ids = append(ids, items[i].ID)
		indexByID[items[i].ID] = i
		items[i].Attachments = []mediax.Attachment{}
	}

	rows, err := s.db.Query(ctx, `
		SELECT id,message_id,storage_ref,original_name,content_type,size_bytes,kind
		FROM message_attachments ma
		WHERE message_id = ANY($1::bigint[]) AND EXISTS(SELECT 1 FROM active_chat_messages m WHERE m.id=ma.message_id)
		ORDER BY message_id,position,id`, ids)
	if err != nil {
		return err
	}
	defer rows.Close()

	for rows.Next() {
		var messageID int64
		var attachment mediax.Attachment
		if err := rows.Scan(
			&attachment.ID,
			&messageID,
			&attachment.StorageRef,
			&attachment.Name,
			&attachment.ContentType,
			&attachment.SizeBytes,
			&attachment.Kind,
		); err != nil {
			return err
		}
		attachment.URL = s.mediaTicket(ctx, attachment.ID, viewerID)
		if idx, ok := indexByID[messageID]; ok {
			items[idx].Attachments = append(items[idx].Attachments, attachment)
		}
	}
	return rows.Err()
}

func (s *server) attachMessageReactions(ctx context.Context, viewerID int64, items []message) error {
	if len(items) == 0 {
		return nil
	}
	ids := make([]int64, 0, len(items))
	indexByID := make(map[int64]int, len(items))
	for i := range items {
		ids = append(ids, items[i].ID)
		indexByID[items[i].ID] = i
		items[i].Reactions = []messageReaction{}
	}

	rows, err := s.db.Query(ctx, `
		SELECT message_id,emoji,COUNT(*)::int,BOOL_OR(user_id=$2)
		FROM message_reactions
		WHERE message_id = ANY($1::bigint[])
		  AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		    (b.blocker_id=$2 AND b.blocked_id=message_reactions.user_id) OR
		    (b.blocked_id=$2 AND b.blocker_id=message_reactions.user_id))
		GROUP BY message_id,emoji
		ORDER BY message_id,MIN(created_at)
	`, ids, viewerID)
	if err != nil {
		return err
	}
	defer rows.Close()

	for rows.Next() {
		var messageID int64
		var reaction messageReaction
		if err := rows.Scan(&messageID, &reaction.Emoji, &reaction.Count, &reaction.Mine); err != nil {
			return err
		}
		if idx, ok := indexByID[messageID]; ok {
			items[idx].Reactions = append(items[idx].Reactions, reaction)
		}
	}
	return rows.Err()
}
