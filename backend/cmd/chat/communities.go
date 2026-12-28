package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/ratelimit"
	"chatnet/internal/searchx"
	"context"
	"encoding/json"
	"errors"
	"github.com/jackc/pgx/v5"
	"net/http"
	"strconv"
	"strings"
	"time"
)

type communityFields struct {
	Description string `json:"description"`
	Topic       string `json:"topic"`
	Rules       string `json:"rules"`
	Visibility  string `json:"visibility"`
}
type communityProfile struct {
	PlaceID     string `json:"placeId,omitempty"`
	PlaceName   string `json:"placeName,omitempty"`
	Membership  string `json:"membership,omitempty"`
	ID          int64  `json:"id"`
	Name        string `json:"name"`
	Description string `json:"description"`
	Topic       string `json:"topic"`
	Rules       string `json:"rules"`
	Visibility  string `json:"visibility"`
	MemberCount int    `json:"memberCount"`
	Approval    bool   `json:"approval,omitempty"`
	Role        string `json:"role,omitempty"`
	CanEdit     bool   `json:"canEdit,omitempty"`
	Pending     bool   `json:"pending,omitempty"`
	AvatarURL   string `json:"avatarUrl,omitempty"`
}

func validCommunityPlace(w http.ResponseWriter, r *http.Request, tx pgx.Tx, place string) bool {
	var exists bool
	if err := tx.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM places WHERE id=$1)", place).Scan(&exists); err != nil {
		httpx.Error(w, 503, "cannot check place")
		return false
	}
	if !exists {
		httpx.Error(w, 400, "unknown place")
	}
	return exists
}

func (s *server) allowCommunityWrite(w http.ResponseWriter, r *http.Request, scope string, uid, limit int64, window time.Duration) bool {
	if s.redis == nil {
		return true // Isolated integration tests do not configure Redis.
	}
	ok, _, err := (ratelimit.Limiter{Redis: s.redis}).Allow(r.Context(), "community:"+scope, strconv.FormatInt(uid, 10), limit, window)
	if err != nil {
		httpx.Error(w, 503, "cannot check rate limit")
		return false
	}
	if !ok {
		w.Header().Set("Retry-After", strconv.FormatInt(int64(window.Seconds()), 10))
		httpx.Error(w, 429, "too many requests")
	}
	return ok
}

func validCommunityFields(v communityFields) bool {
	return (v.Visibility == "public" || v.Visibility == "private") && len([]rune(v.Description)) <= 500 &&
		len([]rune(v.Topic)) <= 100 && len([]rune(v.Rules)) <= 5000
}

// Community metadata is restricted to the owner and eligible administrators;
// the everyone edit-info setting applies only to the group name and avatar.
func canEditCommunityProfile(role string, settings groupGovernanceSettings) bool {
	return (role == "owner" || role == "admin") && groupPermission(role, settings, "edit")
}

func (s *server) getCommunityProfile(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var v communityProfile
	var settings groupGovernanceSettings
	var avatar string
	err := s.db.QueryRow(r.Context(), `SELECT c.id,COALESCE(c.name,''),c.group_description,c.group_topic,
   CASE WHEN m.role IS NOT NULL THEN c.group_rules ELSE '' END,c.group_visibility,COALESCE(c.group_place_id,''),COALESCE((SELECT name FROM places WHERE id=c.group_place_id),''),
   (SELECT COUNT(*) FROM conversation_members WHERE conversation_id=c.id),
   COALESCE(m.role,''),COALESCE(gs.who_can_edit_info,CASE WHEN COALESCE(gs.admin_can_edit_info,TRUE) THEN 'admins' ELSE 'owner' END),COALESCE(c.group_avatar_ref,''),
   EXISTS(SELECT 1 FROM group_join_requests WHERE conversation_id=c.id AND user_id=$2 AND status='pending')
   FROM conversations c
   LEFT JOIN conversation_members m ON m.conversation_id=c.id AND m.user_id=$2
   LEFT JOIN group_settings gs ON gs.conversation_id=c.id
   WHERE c.id=$1 AND c.type='group' AND (m.role IS NOT NULL OR
     ($3::boolean AND c.group_visibility='public' AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
       (b.blocker_id=$2 AND b.blocked_id=c.created_by) OR (b.blocked_id=$2 AND b.blocker_id=c.created_by))))`, id, claims.UserID, r.URL.Query().Get("preview") == "1").
		Scan(&v.ID, &v.Name, &v.Description, &v.Topic, &v.Rules, &v.Visibility, &v.PlaceID, &v.PlaceName, &v.MemberCount, &v.Role, &settings.WhoCanEditInfo, &avatar, &v.Pending)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "group not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot load group")
		return
	}
	v.CanEdit = canEditCommunityProfile(v.Role, settings)
	if v.Role != "" && avatar != "" && s.storage != nil && s.storage.Configured() {
		v.AvatarURL, _ = s.storage.SignedGetURL(avatar, time.Hour)
	}
	httpx.JSON(w, 200, v)
}
func (s *server) patchCommunityProfile(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var b struct {
		communityFields
		PlaceID *string `json:"placeId"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 32768)).Decode(&b) != nil || !validCommunityFields(b.communityFields) {
		httpx.Error(w, 400, "invalid community fields")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot update group")
		return
	}
	defer tx.Rollback(r.Context())
	role, cfg, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || !canEditCommunityProfile(role, cfg) {
		httpx.Error(w, 403, "group edit permission required")
		return
	}
	if b.PlaceID != nil && *b.PlaceID != "" && !validCommunityPlace(w, r, tx, *b.PlaceID) {
		return
	}
	var v communityProfile
	err = tx.QueryRow(r.Context(), `UPDATE conversations
 SET group_description=$1,group_topic=$2,group_rules=$3,group_visibility=$4,group_place_id=CASE WHEN $6::text IS NULL THEN group_place_id ELSE NULLIF($6,'') END
 WHERE id=$5 AND type='group'
 RETURNING id,COALESCE(name,''),group_description,group_topic,group_rules,group_visibility,COALESCE(group_place_id,'')`,
		strings.TrimSpace(b.Description), strings.TrimSpace(b.Topic), strings.TrimSpace(b.Rules), b.Visibility, id, b.PlaceID).
		Scan(&v.ID, &v.Name, &v.Description, &v.Topic, &v.Rules, &v.Visibility, &v.PlaceID)
	if err != nil {
		httpx.Error(w, 500, "cannot update group")
		return
	}
	if err = writeGroupAudit(r.Context(), tx, id, claims.UserID, "community.updated", nil, map[string]any{"visibility": v.Visibility, "topic": v.Topic}); err != nil {
		httpx.Error(w, 500, "cannot record update")
		return
	}
	if tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot update group")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), id), realtimeEvent{Type: "conversation.updated", ConversationID: id})
	httpx.JSON(w, 200, v)
}
func (s *server) listPublicCommunities(w http.ResponseWriter, r *http.Request) {
	s.listCommunities(w, r, false)
}
func (s *server) listJoinedCommunities(w http.ResponseWriter, r *http.Request) {
	s.listCommunities(w, r, true)
}
func (s *server) listCommunities(w http.ResponseWriter, r *http.Request, joined bool) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	topic := strings.TrimSpace(r.URL.Query().Get("topic"))
	facets := r.URL.Query().Get("facets") == "1"
	place := strings.TrimSpace(r.URL.Query().Get("place"))
	if len(place) > 48 || len([]rune(q)) > 100 || len([]rune(topic)) > 100 {
		httpx.Error(w, 400, "search too long")
		return
	}
	limit := 20
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, e := strconv.Atoi(raw)
		if e != nil || n < 1 || n > 50 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	var before int64
	if r.URL.Query().Has("before") {
		n, err := strconv.ParseInt(r.URL.Query().Get("before"), 10, 64)
		if err != nil || n < 1 {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = n
	}
	suggestions := !joined && r.URL.Query().Get("suggested") == "1"
	rows, err := s.db.Query(r.Context(), `WITH eligible AS NOT MATERIALIZED (
 SELECT c.id,c.name,c.group_description,c.group_topic,c.group_visibility,COALESCE(c.group_place_id,'') AS place_id,COALESCE(pl.name,'') AS place_name,COALESCE(m.role,'') AS member_role
 FROM conversations c LEFT JOIN places pl ON pl.id=c.group_place_id LEFT JOIN conversation_members m ON m.conversation_id=c.id AND m.user_id=$3
 WHERE c.type='group' AND (($8::boolean AND m.user_id IS NOT NULL) OR (NOT $8 AND c.group_visibility='public'))

  AND (NOT $5::boolean OR (
    m.user_id IS NULL
    AND NOT EXISTS(SELECT 1 FROM group_join_requests WHERE conversation_id=c.id AND user_id=$3 AND status='pending')
  ))
  AND ($9::text='' OR c.group_place_id=$9 OR pl.province_code=(SELECT province_code FROM places WHERE id=$9 AND kind='province'))
  AND ($1::text='' OR strpos(`+searchx.FoldSQL("concat_ws(' ',c.name,c.group_topic,c.group_description,pl.name)")+`,`+searchx.FoldSQL("$1")+`)>0)
  AND ($8 OR NOT EXISTS(SELECT 1 FROM user_blocks b WHERE c.created_by IS NOT NULL AND
  ((b.blocker_id=$3 AND b.blocked_id=c.created_by) OR (b.blocked_id=$3 AND b.blocker_id=c.created_by))))
 ), page AS (
 SELECT * FROM eligible WHERE ($4::bigint=0 OR id<$4) AND ($6::text='' OR btrim(group_topic)=$6)
 ORDER BY id DESC LIMIT $2
 )
 SELECT c.id,COALESCE(c.name,''),c.group_description,c.group_topic,c.group_visibility,
 (SELECT COUNT(*) FROM conversation_members WHERE conversation_id=c.id), COALESCE(gs.require_approval,FALSE),c.member_role,c.place_id,c.place_name,
 EXISTS(SELECT 1 FROM group_join_requests WHERE conversation_id=c.id AND user_id=$3 AND status='pending'),
 CASE WHEN $7::boolean AND row_number() OVER (ORDER BY c.id DESC)=1 THEN
 ARRAY(SELECT btrim(group_topic) FROM eligible WHERE btrim(group_topic)<>'' GROUP BY 1 ORDER BY count(*) DESC,1 LIMIT 40) END
 FROM page c LEFT JOIN group_settings gs ON gs.conversation_id=c.id
 ORDER BY c.id DESC`, q, limit, claims.UserID, before, suggestions, topic, facets && before == 0, joined, place)
	if err != nil {
		httpx.Error(w, 500, "cannot load communities")
		return
	}
	defer rows.Close()
	list := []communityProfile{}
	var topics []string
	for rows.Next() {
		var v communityProfile
		var labels []string
		if rows.Scan(&v.ID, &v.Name, &v.Description, &v.Topic, &v.Visibility, &v.MemberCount, &v.Approval, &v.Role, &v.PlaceID, &v.PlaceName, &v.Pending, &labels) != nil {
			httpx.Error(w, 500, "cannot load communities")
			return
		}
		if v.Role != "" {
			v.Membership = "member"
		} else if v.Pending {
			v.Membership = "pending"
		}
		if labels != nil {
			topics = labels
		}
		list = append(list, v)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load communities")
		return
	}
	if facets {
		httpx.JSON(w, 200, map[string]any{"items": list, "topics": topics})
		return
	}
	httpx.JSON(w, 200, list)
}
func (s *server) joinPublicCommunity(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allowCommunityWrite(w, r, "join", claims.UserID, 30, time.Minute) {
		return
	}
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	defer tx.Rollback(r.Context())
	var visibility string
	var approval bool
	var owner *int64
	err = tx.QueryRow(r.Context(), `SELECT c.group_visibility,c.created_by
  FROM conversations c WHERE c.id=$1 AND c.type='group' FOR UPDATE OF c`, id).Scan(&visibility, &owner)
	if err != nil || visibility != "public" {
		httpx.Error(w, 404, "public group unavailable")
		return
	}
	// Read the policy after acquiring the conversation lock.
	err = tx.QueryRow(r.Context(), `SELECT COALESCE((SELECT require_approval FROM group_settings WHERE conversation_id=$1),FALSE)`, id).Scan(&approval)
	if err != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	if owner != nil {
		var blocked bool
		err = tx.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM user_blocks WHERE
    (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1))`, claims.UserID, *owner).Scan(&blocked)
		if err != nil || blocked {
			httpx.Error(w, 403, "cannot join this group")
			return
		}
	}
	var member, pending bool
	err = tx.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2),
  EXISTS(SELECT 1 FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2 AND status='pending')`, id, claims.UserID).Scan(&member, &pending)
	if err != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	if member {
		httpx.JSON(w, 200, map[string]any{"conversationId": id, "status": "member"})
		return
	}
	if pending {
		httpx.JSON(w, 200, map[string]any{"conversationId": id, "status": "pending"})
		return
	}
	status := "member"
	if approval {
		status = "pending"
		_, err = tx.Exec(r.Context(), `INSERT INTO group_join_requests(conversation_id,user_id,status,created_at,reviewed_by,reviewed_at)
   VALUES($1,$2,'pending',NOW(),NULL,NULL) ON CONFLICT(conversation_id,user_id) DO UPDATE SET
   status='pending',created_at=NOW(),invite_id=NULL,reviewed_by=NULL,reviewed_at=NULL`, id, claims.UserID)
	} else {
		_, err = tx.Exec(r.Context(), `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member') ON CONFLICT DO NOTHING`, id, claims.UserID)
	}
	if err != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	if writeGroupAudit(r.Context(), tx, id, claims.UserID, "community.join."+status, &claims.UserID, map[string]any{"source": "public"}) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	if status == "member" {
		s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), id), realtimeEvent{Type: "conversation.updated", ConversationID: id})
	}
	httpx.JSON(w, 200, map[string]any{"conversationId": id, "status": status})
}

type groupNotificationPreferences struct {
	MessageNotifications bool       `json:"messageNotifications"`
	MentionNotifications bool       `json:"mentionNotifications"`
	MuteMinutes          int        `json:"muteMinutes,omitempty"`
	MutedUntil           *time.Time `json:"mutedUntil,omitempty"`
}

func (s *server) getGroupNotificationPreferences(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var member bool
	if err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2)`, id, claims.UserID).Scan(&member); err != nil || !member {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	v := groupNotificationPreferences{MessageNotifications: true, MentionNotifications: true}
	err := s.db.QueryRow(r.Context(), `SELECT message_notifications AND NOT COALESCE(muted_until>NOW(),FALSE),mention_notifications,CASE WHEN muted_until>NOW() THEN muted_until END FROM group_notification_preferences WHERE conversation_id=$1 AND user_id=$2`, id, claims.UserID).Scan(&v.MessageNotifications, &v.MentionNotifications, &v.MutedUntil)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 500, "cannot load preferences")
		return
	}
	httpx.JSON(w, 200, v)
}
func (s *server) putGroupNotificationPreferences(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var v groupNotificationPreferences
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024)).Decode(&v) != nil {
		httpx.Error(w, 400, "invalid preferences")
		return
	}
	if v.MuteMinutes != 0 && v.MuteMinutes != 60 && v.MuteMinutes != 240 && v.MuteMinutes != 1440 && v.MuteMinutes != 10080 {
		httpx.Error(w, 400, "invalid mute duration")
		return
	}
	if v.MuteMinutes > 0 {
		v.MessageNotifications = true
	}
	err := s.db.QueryRow(r.Context(), `INSERT INTO group_notification_preferences(conversation_id,user_id,message_notifications,mention_notifications,muted_until)
  SELECT cm.conversation_id,cm.user_id,$3,$4,CASE WHEN $5::int>0 THEN NOW()+make_interval(mins=>$5::int) ELSE NULL END FROM conversation_members cm
  WHERE cm.conversation_id=$1 AND cm.user_id=$2
  ON CONFLICT(conversation_id,user_id) DO UPDATE SET message_notifications=EXCLUDED.message_notifications,
  mention_notifications=EXCLUDED.mention_notifications,muted_until=EXCLUDED.muted_until,updated_at=NOW()
 RETURNING message_notifications AND NOT COALESCE(muted_until>NOW(),FALSE),mention_notifications,CASE WHEN muted_until>NOW() THEN muted_until END`, id, claims.UserID, v.MessageNotifications, v.MentionNotifications, v.MuteMinutes).Scan(&v.MessageNotifications, &v.MentionNotifications, &v.MutedUntil)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 403, "not a group member")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot save preferences")
		return
	}
	s.publishConversationEvent(r.Context(), []int64{claims.UserID}, realtimeEvent{Type: "conversation.updated", ConversationID: id})
	httpx.JSON(w, 200, v)
}

func hasMention(message, username string) bool {
	for _, word := range strings.Fields(strings.ToLower(message)) {
		if strings.Trim(word, " \t\n.,!?;:()[]{}") == "@"+strings.ToLower(username) {
			return true
		}
	}
	return false
}

func shouldPushGroupMessage(messagesEnabled, mentionsEnabled, mentionAllAllowed bool, text, username string) bool {
	return messagesEnabled || (mentionsEnabled && ((strings.ToLower(username) != "all" && hasMention(text, username)) || (mentionAllAllowed && hasMention(text, "all"))))
}

// Only push delivery respects notification preferences; message persistence and SSE do not change.
func (s *server) groupPushRecipients(ctx context.Context, conversationID int64, channelID int64, senderID int64, candidates []int64, text string) []int64 {
	if len(candidates) == 0 {
		return candidates
	}
	var group bool
	if s.db.QueryRow(ctx, `SELECT type='group' FROM conversations WHERE id=$1`, conversationID).Scan(&group) != nil {
		return []int64{}
	}
	if !group {
		rows, err := s.db.Query(ctx, `SELECT cm.user_id FROM conversation_members cm
          LEFT JOIN group_notification_preferences p ON p.conversation_id=cm.conversation_id AND p.user_id=cm.user_id
          WHERE cm.conversation_id=$1 AND cm.user_id=ANY($2::bigint[])
            AND (COALESCE(p.message_notifications,TRUE) AND NOT COALESCE(p.muted_until>NOW(),FALSE))`, conversationID, candidates)
		if err != nil {
			return []int64{}
		}
		defer rows.Close()
		result := []int64{}
		for rows.Next() {
			var uid int64
			if rows.Scan(&uid) != nil {
				return []int64{}
			}
			result = append(result, uid)
		}
		if rows.Err() != nil {
			return []int64{}
		}
		return result
	}
	mentionAllAllowed := false
	if hasMention(text, "all") {
		role, settings, err := s.groupGovernance(ctx, conversationID, senderID)
		mentionAllAllowed = err == nil && groupPermission(role, settings, "mentionAll")
	}
	rows, err := s.db.Query(ctx, `SELECT u.id,u.username,(COALESCE(p.message_notifications,TRUE) AND NOT COALESCE(p.muted_until>NOW(),FALSE)),COALESCE(p.mention_notifications,TRUE)
  FROM conversation_members cm JOIN users u ON u.id=cm.user_id
  LEFT JOIN group_notification_preferences p ON p.conversation_id=cm.conversation_id AND p.user_id=cm.user_id
  LEFT JOIN group_channel_notification_preferences cp ON cp.conversation_id=cm.conversation_id
    AND cp.user_id=cm.user_id AND cp.channel_id=$3
  WHERE cm.conversation_id=$1 AND cm.user_id=ANY($2::bigint[]) AND chat_channel_visible($1,$3,cm.user_id) AND NOT COALESCE(cp.muted,FALSE)`, conversationID, candidates, channelID)
	if err != nil {
		return []int64{}
	}
	defer rows.Close()
	result := []int64{}
	for rows.Next() {
		var uid int64
		var username string
		var messages, mentions bool
		if rows.Scan(&uid, &username, &messages, &mentions) != nil {
			return []int64{}
		}
		if shouldPushGroupMessage(messages, mentions, mentionAllAllowed, text, username) {
			result = append(result, uid)
		}
	}
	if rows.Err() != nil {
		return []int64{}
	}
	return result
}
