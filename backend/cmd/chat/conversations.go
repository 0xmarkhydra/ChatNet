package main

import (
	"chatnet/internal/mediax"
	"context"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"chatnet/internal/searchx"
	"github.com/redis/go-redis/v9"
)

type conversation struct {
	BlockedByMe         bool       `json:"blockedByMe,omitempty"`
	BlockedByOther      bool       `json:"blockedByOther,omitempty"`
	CategoryID          *int64     `json:"categoryId,omitempty"`
	PinnedAt            *time.Time `json:"pinnedAt,omitempty"`
	Archived            bool       `json:"archived"`
	ID                  int64      `json:"id"`
	Type                string     `json:"type"`
	Name                string     `json:"name"`
	OtherUserID         *int64     `json:"otherUserId,omitempty"`
	OtherUsername       string     `json:"otherUsername,omitempty"`
	MemberCount         int        `json:"memberCount"`
	UnreadCount         int        `json:"unreadCount"`
	ManualUnread        bool       `json:"manualUnread"`
	Wallpaper           string     `json:"wallpaper,omitempty"`
	LastMessage         string     `json:"lastMessage"`
	LastMessageAt       *time.Time `json:"lastMessageAt,omitempty"`
	HasTopics           bool       `json:"hasTopics"`
	TopicNames          []string   `json:"topicNames,omitempty"`
	LastMessageTopic    string     `json:"lastMessageTopic,omitempty"`
	LastMessageSender   string     `json:"lastMessageSender,omitempty"`
	LastMessageSenderID int64      `json:"lastMessageSenderId,omitempty"`
	AvatarURL           string     `json:"avatarUrl,omitempty"`
	AvatarMembers       []string   `json:"avatarMembers,omitempty"`
	Muted               bool       `json:"muted"`

	Online    bool      `json:"online"`
	CreatedAt time.Time `json:"createdAt"`
}

const conversationScopeCTEs = `WITH viewer_blocks AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$1 UNION ALL SELECT blocker_id AS id FROM user_blocks WHERE blocked_id=$1
), visible_channels AS MATERIALIZED (
 SELECT gc.conversation_id,gc.id FROM group_channels gc
 JOIN conversation_members v ON v.conversation_id=gc.conversation_id AND v.user_id=$1
 WHERE chat_channel_visible(gc.conversation_id,gc.id,$1)
)`

var conversationSearchCTEs = conversationScopeCTEs + ", " + searchx.LiteralFoldPatternCTEs("$6") + " "
var conversationListSQL = buildConversationListSQL(false, false)
var conversationSearchSQL = buildConversationListSQL(true, false)
var frequentConversationSQL = buildConversationListSQL(true, true)

const conversationRoomJoins = `
 JOIN conversation_members cm ON cm.conversation_id=c.id
 LEFT JOIN conversation_category_assignments ca ON ca.conversation_id=c.id AND ca.user_id=$1
 LEFT JOIN conversation_archives archive ON archive.conversation_id=c.id AND archive.user_id=$1`
const conversationMemberFilters = `cm.user_id=$1
 AND (c.saved_owner_id IS NULL OR c.saved_owner_id=$1)
 AND (cm.locked_at IS NULL OR $9::boolean)
 AND ($10::integer=-1 OR (archive.user_id IS NOT NULL)=($10::integer=1))
 AND ($5::bigint=0 OR c.id=$5)
 AND ($4::bigint=-1 OR ($4=0 AND ca.category_id IS NULL) OR ca.category_id=$4)
 AND ($8::text='' OR (CASE WHEN c.saved_owner_id IS NOT NULL THEN 'saved' ELSE c.type END)=$8)`

// Page IDs and shared message statistics precede display joins.
// A visible message has a non-null created_at, so last_at also proves history visibility.
const conversationListCTEs = conversationScopeCTEs + `, eligible_rooms AS MATERIALIZED (
 SELECT c.id,c.type,c.created_at,c.saved_owner_id,cm.pinned_at,cm.last_read_message_id,cm.cleared_through_message_id,cm.history_hidden,cm.manual_unread
 FROM conversations c` + conversationRoomJoins + ` WHERE ` + conversationMemberFilters + `
), room_stats AS MATERIALIZED (
 SELECT m.conversation_id,MAX(m.created_at) AS last_at,
 COUNT(*) FILTER (WHERE m.id>CASE WHEN e.type='group' THEN COALESCE(gcr.last_read_message_id,e.last_read_message_id) ELSE e.last_read_message_id END
   AND m.user_id<>$1 AND m.user_id NOT IN (SELECT id FROM viewer_blocks)) AS unread_count
 FROM eligible_rooms e JOIN active_chat_messages m ON m.conversation_id=e.id AND m.id>e.cleared_through_message_id
 LEFT JOIN group_channel_reads gcr ON gcr.conversation_id=e.id AND gcr.user_id=$1 AND gcr.channel_id=COALESCE(m.channel_id,0)
 WHERE (COALESCE(m.channel_id,0)=0 OR (m.conversation_id,m.channel_id) IN (SELECT conversation_id,id FROM visible_channels))
 AND (e.type='direct' OR m.user_id NOT IN (SELECT id FROM viewer_blocks))
 GROUP BY m.conversation_id
), selected_rooms AS MATERIALIZED (
 SELECT e.id FROM eligible_rooms e LEFT JOIN room_stats stats ON stats.conversation_id=e.id
 WHERE (NOT e.history_hidden OR stats.last_at IS NOT NULL)
 AND ($7::boolean=FALSE OR (e.saved_owner_id IS NULL AND (e.manual_unread OR COALESCE(stats.unread_count,0)>0)))
 AND $6::text=''
 ORDER BY (e.pinned_at IS NOT NULL) DESC,e.pinned_at DESC,COALESCE(stats.last_at,e.created_at) DESC,e.id DESC LIMIT $2 OFFSET $3
) `

func buildConversationListSQL(searching, frequent bool) string {
	// Only fixed SQL identifiers are passed to these helpers.
	visible := func(alias string) string {
		return "(COALESCE(" + alias + ".channel_id,0)=0 OR (" + alias + ".conversation_id," + alias + ".channel_id) IN (SELECT conversation_id,id FROM visible_channels))"
	}
	allowed := func(alias string) string { return alias + ".user_id NOT IN (SELECT id FROM viewer_blocks)" }
	match := func(value string) string {
		return "CASE WHEN (lower(" + value + ") COLLATE \"C\") ~ (SELECT pattern FROM search_pattern) THEN true ELSE false END"
	}
	queryPrefix := conversationListCTEs
	from := "FROM selected_rooms page JOIN conversations c ON c.id=page.id" + conversationRoomJoins + " LEFT JOIN room_stats stats ON stats.conversation_id=c.id "
	filters := "WHERE cm.user_id=$1"
	limit := ""
	if searching {
		queryPrefix = conversationSearchCTEs
		from = "FROM conversations c" + conversationRoomJoins + `
 LEFT JOIN LATERAL (
 SELECT MAX(m.created_at) AS last_at,
 COUNT(*) FILTER (WHERE m.id>CASE WHEN c.type='group' THEN COALESCE(gcr.last_read_message_id,cm.last_read_message_id) ELSE cm.last_read_message_id END
   AND m.user_id<>$1 AND m.user_id NOT IN (SELECT id FROM viewer_blocks)) AS unread_count
 FROM active_chat_messages m LEFT JOIN group_channel_reads gcr ON gcr.conversation_id=c.id AND gcr.user_id=$1 AND gcr.channel_id=COALESCE(m.channel_id,0)
 WHERE m.conversation_id=c.id AND m.id>cm.cleared_through_message_id
 AND (COALESCE(m.channel_id,0)=0 OR (m.conversation_id,m.channel_id) IN (SELECT conversation_id,id FROM visible_channels))
 AND (c.type='direct' OR m.user_id NOT IN (SELECT id FROM viewer_blocks))
 ) stats ON TRUE `
		filters = "WHERE " + conversationMemberFilters + `
 AND (NOT cm.history_hidden OR EXISTS (
 SELECT 1 FROM active_chat_messages visible_message
 WHERE visible_message.conversation_id=c.id AND visible_message.id>cm.cleared_through_message_id
 AND ` + visible("visible_message") + ` AND (c.type='direct' OR ` + allowed("visible_message") + `)
 ))
 AND ($7::boolean=FALSE OR (c.saved_owner_id IS NULL AND (cm.manual_unread OR EXISTS (
 SELECT 1 FROM active_chat_messages unread LEFT JOIN group_channel_reads gcr ON gcr.conversation_id=c.id AND gcr.user_id=$1 AND gcr.channel_id=COALESCE(unread.channel_id,0)
 WHERE unread.conversation_id=c.id AND unread.id>CASE WHEN c.type='group' THEN COALESCE(gcr.last_read_message_id,cm.last_read_message_id) ELSE cm.last_read_message_id END
 AND unread.id>cm.cleared_through_message_id AND unread.user_id<>$1
 AND ` + visible("unread") + ` AND ` + allowed("unread") + `
 ))))
 AND ($6::text='' OR ` + match("COALESCE(c.name,'')") + `
 OR EXISTS (SELECT 1 FROM conversation_members other JOIN users u ON u.id=other.user_id
 LEFT JOIN friend_contact_metadata meta ON meta.owner_id=$1 AND meta.contact_id=other.user_id
 WHERE other.conversation_id=c.id AND other.user_id<>$1
 AND (` + match("u.username") + ` OR ` + match("u.display_name") + ` OR ` + match("meta.nickname") + `))
 OR EXISTS (SELECT 1 FROM active_chat_messages msg WHERE msg.conversation_id=c.id AND msg.id>cm.cleared_through_message_id
 AND msg.deleted_at IS NULL AND ` + visible("msg") + ` AND ` + match("msg.text") + `
 AND (c.type='direct' OR ` + allowed("msg") + `)))`
		limit = " LIMIT $2 OFFSET $3"
	}
	order := ""
	if frequent {
		filters += ` AND (c.type='direct' AND c.saved_owner_id IS NULL AND cm.locked_at IS NULL
		    AND EXISTS(SELECT 1 FROM active_chat_messages mine WHERE mine.conversation_id=c.id
		      AND mine.user_id=$1 AND mine.id>cm.cleared_through_message_id)
		    AND NOT EXISTS(SELECT 1 FROM conversation_members other JOIN user_blocks b
		      ON (b.blocker_id=$1 AND b.blocked_id=other.user_id) OR (b.blocked_id=$1 AND b.blocker_id=other.user_id)
		      WHERE other.conversation_id=c.id AND other.user_id<>$1))`
		order = `(
		    -- Only the newest messages count, so a long history stays cheap to rank.
		    SELECT COUNT(*) FROM (SELECT m.user_id,m.created_at FROM active_chat_messages m
		      WHERE m.conversation_id=c.id AND m.id>cm.cleared_through_message_id
		      ORDER BY m.id DESC LIMIT 200) recent
		    WHERE recent.user_id=$1 AND recent.created_at>NOW()-INTERVAL '30 days'
		  ) DESC, `
	}
	return queryPrefix + `
SELECT ca.category_id,c.id,CASE WHEN c.saved_owner_id IS NOT NULL THEN 'saved' ELSE c.type END,COALESCE(peer.display_name,c.name,''),c.created_at,cm.last_read_message_id,cm.pinned_at,(archive.user_id IS NOT NULL),cm.manual_unread,cm.chat_wallpaper,
		       COALESCE((SELECT COUNT(*) FROM conversation_members x WHERE x.conversation_id=c.id),0),
               COALESCE(CASE WHEN latest.kind IN ('sticker','sticker_vi') THEN '[Sticker]' WHEN BTRIM(latest.text) <> '' THEN latest.text ELSE (
		           SELECT CASE ma.kind
		               WHEN 'image' THEN '[Ảnh]'
		               WHEN 'video' THEN '[Video]'
		               WHEN 'audio' THEN '[Âm thanh]'
		               ELSE '[Tệp]' END
		           FROM message_attachments ma WHERE ma.message_id=latest.id
		           ORDER BY ma.position,ma.id LIMIT 1
		       ) END,''),
		       COALESCE(latest.created_at,c.created_at),
		       CASE WHEN c.type='group' THEN ARRAY(SELECT gc.name::text FROM group_channels gc WHERE gc.conversation_id=c.id AND chat_channel_visible(c.id,gc.id,$1) ORDER BY gc.id) ELSE ARRAY[]::text[] END,
		       CASE WHEN c.type='group' AND latest.id IS NOT NULL THEN COALESCE(topic.name,'Thảo luận chung') ELSE '' END,
		       COALESCE(NULLIF(BTRIM(sender.display_name),''),sender.username,''),
		       COALESCE(latest.user_id,0),
		       COALESCE(stats.unread_count,0), COALESCE(c.group_avatar_ref,''),
             CASE WHEN c.type='group' THEN ARRAY(
               SELECT u.username
               FROM conversation_members avatar_member
               JOIN users u ON u.id=avatar_member.user_id
               WHERE avatar_member.conversation_id=c.id
               ORDER BY CASE WHEN avatar_member.user_id=$1 THEN 1 ELSE 0 END, avatar_member.user_id
               LIMIT 3
             ) ELSE ARRAY[]::text[] END,
             COALESCE((SELECT NOT p.message_notifications OR COALESCE(p.muted_until>NOW(),FALSE)
               FROM group_notification_preferences p
               WHERE p.conversation_id=c.id AND p.user_id=$1),FALSE),
             peer.user_id,COALESCE(peer.username,''),COALESCE(peer.show_online_status,FALSE),
             COALESCE(peer.blocked_by_me,FALSE),COALESCE(peer.blocked_by_other,FALSE)

 ` + from + `
 LEFT JOIN LATERAL (
          SELECT m.id,m.text,m.kind,m.created_at,m.user_id,m.channel_id
          FROM active_chat_messages m
          WHERE m.conversation_id=c.id AND m.id>cm.cleared_through_message_id
            AND ` + visible("m") + `
            AND (c.type='direct' OR ` + allowed("m") + `)
          ORDER BY m.id DESC LIMIT 1
        ) latest ON TRUE
        LEFT JOIN LATERAL (
          SELECT u.id AS user_id,u.username,
                 COALESCE(NULLIF(BTRIM(meta.nickname),''),NULLIF(BTRIM(u.display_name),''),u.username) AS display_name,
                 u.show_online_status,
                 EXISTS(SELECT 1 FROM user_blocks b WHERE b.blocker_id=$1 AND b.blocked_id=u.id) AS blocked_by_me,
                 EXISTS(SELECT 1 FROM user_blocks b WHERE b.blocker_id=u.id AND b.blocked_id=$1) AS blocked_by_other
          FROM conversation_members other
          JOIN users u ON u.id=other.user_id
          LEFT JOIN friend_contact_metadata meta ON meta.owner_id=$1 AND meta.contact_id=u.id
            AND EXISTS (SELECT 1 FROM friend_connections fc WHERE fc.user_low=LEAST($1::bigint,u.id)
              AND fc.user_high=GREATEST($1::bigint,u.id) AND fc.status='accepted')
          WHERE c.type='direct' AND c.saved_owner_id IS NULL AND other.conversation_id=c.id AND other.user_id<>$1
          ORDER BY other.user_id LIMIT 1
        ) peer ON TRUE
        LEFT JOIN users sender ON sender.id=latest.user_id
        LEFT JOIN group_channels topic ON topic.id=latest.channel_id AND topic.conversation_id=c.id AND topic.deleted_at IS NULL
        ` + filters + `
 ORDER BY ` + order + `(cm.pinned_at IS NOT NULL) DESC,cm.pinned_at DESC,COALESCE(stats.last_at,c.created_at) DESC,c.id DESC` + limit
}

func (s *server) listConversations(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	// Optional exact lookup reuses the same membership/privacy projection as the list.
	conversationID := int64(0)
	if raw := r.URL.Query().Get("id"); raw != "" {
		var err error
		conversationID, err = strconv.ParseInt(raw, 10, 64)
		if err != nil || conversationID <= 0 {
			httpx.Error(w, http.StatusBadRequest, "invalid conversation id")
			return
		}
	}
	limit := 2147483647 // Preserve the original unpaginated response for older app versions.
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, http.StatusBadRequest, "invalid limit (1-100)")
			return
		}
		limit = n
	}
	offset := 0
	if raw := r.URL.Query().Get("offset"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 0 || n > 1000000 {
			httpx.Error(w, http.StatusBadRequest, "invalid offset")
			return
		}
		offset = n
	}
	keyword := strings.TrimSpace(r.URL.Query().Get("q"))
	if len([]rune(keyword)) > 120 {
		httpx.Error(w, http.StatusBadRequest, "search query too long")
		return
	}
	categoryID := int64(-1)
	if raw := r.URL.Query().Get("category"); raw != "" {
		var err error
		categoryID, err = strconv.ParseInt(raw, 10, 64)
		if err != nil || categoryID < 0 {
			httpx.Error(w, 400, "invalid category")
			return
		}
	}
	unreadOnly := false
	if raw := r.URL.Query().Get("unread"); raw != "" {
		var err error
		unreadOnly, err = strconv.ParseBool(raw)
		if err != nil {
			httpx.Error(w, http.StatusBadRequest, "invalid unread filter")
			return
		}
	}
	conversationType := r.URL.Query().Get("type")
	if conversationType != "" && conversationType != "direct" && conversationType != "group" && conversationType != "saved" {
		httpx.Error(w, http.StatusBadRequest, "invalid conversation type")
		return
	}
	// "frequent" lists the people the caller writes to most, for the story strip.
	sort := r.URL.Query().Get("sort")
	if sort != "" && sort != "frequent" {
		httpx.Error(w, http.StatusBadRequest, "invalid sort")
		return
	}
	archiveFilter := 0
	if keyword != "" || conversationID != 0 {
		archiveFilter = -1
	}
	if raw := r.URL.Query().Get("archived"); raw != "" {
		archived, err := strconv.ParseBool(raw)
		if err != nil {
			httpx.Error(w, 400, "invalid archived filter")
			return
		}
		archiveFilter = 0
		if archived {
			archiveFilter = 1
		}
	}
	chatLockUnlocked := s.isChatLockUnlocked(r.Context(), claims)
	query := conversationListSQL
	if sort == "frequent" {
		query = frequentConversationSQL
	} else if keyword != "" {
		query = conversationSearchSQL
	}
	rows, err := s.db.Query(r.Context(), query,
		claims.UserID, limit, offset, categoryID, conversationID, keyword, unreadOnly, conversationType, chatLockUnlocked, archiveFilter)
	if err != nil {
		log.Printf("list conversations query failed: %v", err)
		httpx.Error(w, http.StatusInternalServerError, "cannot load conversations")
		return
	}
	defer rows.Close()

	items := []conversation{}
	for rows.Next() {
		var c conversation
		var lastRead, memberCount, unreadCount int64
		var groupAvatarRef string
		var lastMessageAt time.Time
		var showOnline bool
		if err := rows.Scan(&c.CategoryID, &c.ID, &c.Type, &c.Name, &c.CreatedAt, &lastRead, &c.PinnedAt, &c.Archived, &c.ManualUnread, &c.Wallpaper, &memberCount, &c.LastMessage, &lastMessageAt, &c.TopicNames, &c.LastMessageTopic, &c.LastMessageSender, &c.LastMessageSenderID, &unreadCount, &groupAvatarRef, &c.AvatarMembers, &c.Muted, &c.OtherUserID, &c.OtherUsername, &showOnline, &c.BlockedByMe, &c.BlockedByOther); err != nil {
			log.Printf("list conversations scan failed: %v", err)
			httpx.Error(w, http.StatusInternalServerError, "cannot load conversations")
			return
		}
		c.HasTopics = len(c.TopicNames) > 0
		c.MemberCount = int(memberCount)
		c.UnreadCount = int(unreadCount)
		c.LastMessageAt = &lastMessageAt
		if c.Type == "group" && groupAvatarRef != "" && s.storage != nil && s.storage.Configured() {
			c.AvatarURL, _ = s.storage.SignedGetURL(groupAvatarRef, time.Hour)
		}

		// Eligibility is resolved from the same database snapshot as the page.
		c.Online = c.OtherUserID != nil && !c.BlockedByMe && !c.BlockedByOther && showOnline
		items = append(items, c)
	}
	if err := rows.Err(); err != nil {
		log.Printf("list conversations rows failed: %v", err)
		httpx.Error(w, http.StatusInternalServerError, "cannot load conversations")
		return
	}
	rows.Close()
	// Bound each pipeline for legacy clients requesting the unpaginated list.
	for start := 0; start < len(items); start += 100 {
		chunk := items[start:min(start+100, len(items))]
		var pipe redis.Pipeliner
		var commands [100]*redis.IntCmd
		for i := range chunk {
			if !chunk[i].Online {
				continue
			}
			chunk[i].Online = false
			if s.redis == nil {
				continue
			}
			if pipe == nil {
				pipe = s.redis.Pipeline()
			}
			commands[i] = pipe.Exists(r.Context(), presenceKey(*chunk[i].OtherUserID))
		}
		if pipe != nil {
			_, _ = pipe.Exec(r.Context())
			for i, cmd := range commands[:len(chunk)] {
				if cmd != nil && cmd.Err() == nil {
					chunk[i].Online = cmd.Val() > 0
				}
			}
		}
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) createDirect(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		Username string `json:"username"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	username := strings.ToLower(strings.TrimSpace(body.Username))
	if username == "" || username == claims.Username {
		httpx.Error(w, http.StatusBadRequest, "invalid username")
		return
	}

	var otherID int64
	var otherName, otherUsername string
	var showOnline bool
	if err := s.db.QueryRow(r.Context(),
		`SELECT id,username,COALESCE(NULLIF(BTRIM(display_name),''),username),show_online_status FROM users WHERE username=$1`, username,
	).Scan(&otherID, &otherUsername, &otherName, &showOnline); err != nil {
		httpx.Error(w, http.StatusNotFound, "user not found")
		return
	}
	blocked, err := s.blockedPair(r.Context(), claims.UserID, otherID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify contact policy")
		return
	}
	if blocked {
		httpx.Error(w, http.StatusForbidden, "direct contact is blocked")
		return
	}

	ids := []int64{claims.UserID, otherID}
	key := directKey(claims.UserID, otherID)

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create conversation")
		return
	}
	defer tx.Rollback(r.Context())

	var existing int64
	if err = tx.QueryRow(r.Context(), "SELECT COALESCE((SELECT id FROM conversations WHERE direct_key=$1),0)", key).Scan(&existing); err != nil {
		httpx.Error(w, 503, "cannot verify contact policy")
		return
	}
	canMessage, err := directMessageAllowedForPeer(r.Context(), tx, claims.UserID, otherID, existing)
	if err != nil {
		httpx.Error(w, 503, "cannot verify contact policy")
		return
	}
	if !canMessage {
		httpx.Error(w, 403, "direct contact unavailable")
		return
	}
	var id int64
	var createdAt time.Time
	err = tx.QueryRow(r.Context(), `
		INSERT INTO conversations(type,direct_key,created_by)
		VALUES('direct',$1,$2)
		ON CONFLICT(direct_key) DO UPDATE SET direct_key=EXCLUDED.direct_key
		RETURNING id,created_at`, key, claims.UserID).Scan(&id, &createdAt)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create conversation")
		return
	}

	for _, uid := range ids {
		if _, err := tx.Exec(r.Context(), `
			INSERT INTO conversation_members(conversation_id,user_id,role)
			VALUES($1,$2,'member') ON CONFLICT DO NOTHING`, id, uid); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot add member")
			return
		}
	}

	// Explicitly reopening a direct chat restores it only for the requester.
	if _, err := tx.Exec(r.Context(), `UPDATE conversation_members SET history_hidden=FALSE WHERE conversation_id=$1 AND user_id=$2`, id, claims.UserID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot reopen conversation")
		return
	}

	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save conversation")
		return
	}

	c := conversation{
		ID: id, Type: "direct", Name: otherName, OtherUserID: &otherID, OtherUsername: otherUsername,
		MemberCount: 2, CreatedAt: createdAt,
		Online: showOnline && s.redis.Exists(r.Context(), presenceKey(otherID)).Val() > 0,
	}
	s.publishConversationEvent(r.Context(), ids, realtimeEvent{Type: "conversation.created", ConversationID: id, Conversation: &c})
	httpx.JSON(w, http.StatusCreated, c)
}

func (s *server) createGroup(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allowCommunityWrite(w, r, "create", claims.UserID, 15, time.Hour) {
		return
	}
	var body struct {
		Name        string                  `json:"name"`
		Usernames   []string                `json:"usernames"`
		Description string                  `json:"description"`
		Topic       string                  `json:"topic"`
		Rules       string                  `json:"rules"`
		Visibility  string                  `json:"visibility"`
		Avatar      *mediax.AttachmentInput `json:"avatar"`
		PlaceID     string                  `json:"placeId"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 32768)).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	committed := false
	if body.Avatar != nil {
		defer func() {
			if !committed {
				s.cleanupFailedGroupAvatar(claims.UserID, body.Avatar.StorageRef)
			}
		}()
	}
	name := strings.TrimSpace(body.Name)
	if name == "" || len(name) > 120 {
		httpx.Error(w, http.StatusBadRequest, "group name is required and must be <= 120 characters")
		return
	}
	if body.Visibility == "" {
		body.Visibility = "private"
	}
	if !validCommunityFields(communityFields{body.Description, body.Topic, body.Rules, body.Visibility}) {
		httpx.Error(w, http.StatusBadRequest, "invalid community fields")
		return
	}
	if len(body.Usernames) > 50 {
		httpx.Error(w, 400, "maximum 50 invited members")
		return
	}

	userIDs, missing := s.resolveGroupMembers(r.Context(), claims.UserID, claims.Username, body.Usernames)
	if len(missing) > 0 {
		httpx.Error(w, http.StatusBadRequest, "users not found: "+strings.Join(missing, ", "))
		return
	}
	if len(userIDs) < 1 {
		httpx.Error(w, http.StatusBadRequest, "group owner is required")
		return
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create group")
		return
	}
	defer tx.Rollback(r.Context())

	avatarRef, err := s.validateProfileImage(r.Context(), tx, claims.UserID, body.Avatar, "group avatar")
	if err != nil {
		profileImageError(w, err)
		return
	}
	// Direct group creation can include only the creator's accepted friends.
	// Validate before creating the group, preventing partial membership writes.
	allowed, err := groupInvitationEligibility(r.Context(), tx, claims.UserID, userIDs[1:])
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot verify friendship")
		return
	}
	for _, candidateID := range userIDs[1:] {
		if !allowed[candidateID] {
			httpx.Error(w, http.StatusForbidden, "chỉ có thể tạo nhóm với bạn bè đã kết bạn")
			return
		}
	}

	if body.PlaceID != "" && !validCommunityPlace(w, r, tx, body.PlaceID) {
		return
	}
	var id int64
	var createdAt time.Time
	if err := tx.QueryRow(r.Context(), `
		INSERT INTO conversations(type,name,created_by,group_description,group_topic,group_rules,group_visibility,group_avatar_ref,group_place_id)
		VALUES('group',$1,$2,$3,$4,$5,$6,$7,NULLIF($8,'')) RETURNING id,created_at`,
		name, claims.UserID, strings.TrimSpace(body.Description), strings.TrimSpace(body.Topic), strings.TrimSpace(body.Rules), body.Visibility, avatarRef, body.PlaceID).Scan(&id, &createdAt); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create group")
		return
	}

	if _, err := tx.Exec(r.Context(), `
		INSERT INTO conversation_members(conversation_id,user_id,role)
		SELECT $1,member.user_id,CASE WHEN member.user_id=$2 THEN 'owner' ELSE 'member' END
		FROM unnest($3::bigint[]) WITH ORDINALITY AS member(user_id,position) ORDER BY member.position`, id, claims.UserID, userIDs); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot add group member")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save group")
		return
	}

	committed = true
	c := conversation{ID: id, Type: "group", Name: name, MemberCount: len(userIDs), CreatedAt: createdAt}
	if avatarRef != "" && s.storage.Configured() {
		c.AvatarURL, _ = s.storage.SignedGetURL(avatarRef, time.Hour)
	}
	s.publishConversationEvent(r.Context(), userIDs, realtimeEvent{Type: "conversation.created", ConversationID: id, Conversation: &c})

	recipients := make([]int64, 0, len(userIDs))
	for _, uid := range userIDs {
		if uid != claims.UserID {
			recipients = append(recipients, uid)
		}
	}
	s.sendPushAsync(recipients, onesignalx.Notification{
		Title:      "ChatNet",
		MessageKey: "conversation.created",
		URL:        fmt.Sprintf("https://chat.codelocal.cloud/?conversation=%d", id),
		Data:       map[string]any{"type": "conversation.created", "conversationId": id},
	})

	httpx.JSON(w, http.StatusCreated, c)
}

func (s *server) lookupGroupUserIDs(ctx context.Context, usernames []string) map[string]int64 {
	ids := make(map[string]int64, len(usernames))
	if len(usernames) == 0 {
		return ids
	}
	rows, err := s.db.Query(ctx, `SELECT username,id FROM users WHERE username=ANY($1::text[])`, usernames)
	if err != nil {
		return nil
	}
	defer rows.Close()
	for rows.Next() {
		var username string
		var id int64
		if rows.Scan(&username, &id) != nil {
			return nil
		}
		ids[username] = id
	}
	if rows.Err() != nil {
		return nil
	}
	return ids
}

func (s *server) resolveGroupMembers(ctx context.Context, ownerID int64, ownerUsername string, usernames []string) ([]int64, []string) {
	userIDs := []int64{ownerID}
	seen := map[int64]bool{ownerID: true}
	missing := []string{}
	names := make([]string, 0, len(usernames))
	for _, raw := range usernames {
		username := strings.ToLower(strings.TrimSpace(raw))
		if username != "" && username != ownerUsername {
			names = append(names, username)
		}
	}
	ids := s.lookupGroupUserIDs(ctx, names)
	for _, username := range names {
		id, ok := ids[username]
		if !ok {
			missing = append(missing, username)
			continue
		}
		if !seen[id] {
			seen[id] = true
			userIDs = append(userIDs, id)
		}
	}
	return userIDs, missing
}

func directKey(a, b int64) string {
	if a > b {
		a, b = b, a
	}
	return fmt.Sprintf("%d:%d", a, b)
}
