package main

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type groupGovernanceSettings struct {
	RequireApproval     bool   `json:"requireApproval"`
	AdminCanInvite      bool   `json:"adminCanInvite"`
	AdminCanApprove     bool   `json:"adminCanApprove"`
	AdminCanEditInfo    bool   `json:"adminCanEditInfo"`
	WhoCanSend          string `json:"whoCanSend"`
	WhoCanEditInfo      string `json:"whoCanEditInfo"`
	WhoCanInvite        string `json:"whoCanInvite"`
	WhoCanPin           string `json:"whoCanPin"`
	WhoCanCreateChannel string `json:"whoCanCreateChannel"`
	WhoCanMentionAll    string `json:"whoCanMentionAll"`
}

type groupInviteLink struct {
	ID        int64      `json:"id"`
	ExpiresAt time.Time  `json:"expiresAt"`
	MaxUses   *int       `json:"maxUses"`
	UseCount  int        `json:"useCount"`
	RevokedAt *time.Time `json:"revokedAt"`
	CreatedAt time.Time  `json:"createdAt"`
}

type groupJoinRequest struct {
	ID          int64     `json:"id"`
	UserID      int64     `json:"userId"`
	Username    string    `json:"username"`
	DisplayName string    `json:"displayName"`
	CreatedAt   time.Time `json:"createdAt"`
}

const groupSettingsColumns = `COALESCE(gs.require_approval,FALSE), COALESCE(gs.admin_can_invite,TRUE),
 COALESCE(gs.admin_can_approve,TRUE), COALESCE(gs.admin_can_edit_info,TRUE),
 COALESCE(gs.who_can_send,'everyone'),
 COALESCE(gs.who_can_edit_info,CASE WHEN COALESCE(gs.admin_can_edit_info,TRUE) THEN 'admins' ELSE 'owner' END),
 COALESCE(gs.who_can_invite,CASE WHEN COALESCE(gs.admin_can_invite,TRUE) THEN 'admins' ELSE 'owner' END),
 COALESCE(gs.who_can_pin,'everyone'), COALESCE(gs.who_can_create_channel,'owner'), COALESCE(gs.who_can_mention_all,'everyone')`

const groupSettingsQuery = `SELECT cm.role,` + groupSettingsColumns + `
 FROM conversation_members cm JOIN conversations c ON c.id=cm.conversation_id AND c.type='group'
 LEFT JOIN group_settings gs ON gs.conversation_id=cm.conversation_id
 WHERE cm.conversation_id=$1 AND cm.user_id=$2`

func scanGroupSettings(row pgx.Row, extra ...any) (string, groupGovernanceSettings, error) {
	var role string
	var v groupGovernanceSettings
	dest := []any{&role, &v.RequireApproval, &v.AdminCanInvite, &v.AdminCanApprove, &v.AdminCanEditInfo,
		&v.WhoCanSend, &v.WhoCanEditInfo, &v.WhoCanInvite, &v.WhoCanPin, &v.WhoCanCreateChannel, &v.WhoCanMentionAll}
	err := row.Scan(append(dest, extra...)...)
	return role, v, err
}

func (s *server) groupGovernance(ctx context.Context, groupID, userID int64) (string, groupGovernanceSettings, error) {
	return scanGroupSettings(s.db.QueryRow(ctx, groupSettingsQuery, groupID, userID))
}

func legacyGroupPolicy(admin bool) string {
	if admin {
		return "admins"
	}
	return "owner"
}

func validGroupPolicy(policy string) bool {
	return policy == "everyone" || policy == "admins" || policy == "owner"
}

func groupPermission(role string, v groupGovernanceSettings, action string) bool {
	if role != "owner" && role != "admin" && role != "member" {
		return false
	}
	var policy string
	switch action {
	case "invite":
		policy = v.WhoCanInvite
		if policy == "" {
			policy = legacyGroupPolicy(v.AdminCanInvite)
		}
	case "edit":
		policy = v.WhoCanEditInfo
		if policy == "" {
			policy = legacyGroupPolicy(v.AdminCanEditInfo)
		}
	case "send":
		policy = v.WhoCanSend
		if policy == "" {
			policy = "everyone"
		}
	case "pin":
		policy = v.WhoCanPin
		if policy == "" {
			policy = "everyone"
		}
	case "channel":
		policy = v.WhoCanCreateChannel
		if policy == "" {
			policy = "owner"
		}
	case "mentionAll":
		policy = v.WhoCanMentionAll
		if policy == "" {
			policy = "everyone"
		}
	case "approve":
		policy = legacyGroupPolicy(v.AdminCanApprove)
	case "audit":
		policy = "admins"
	default:
		return false
	}
	return validGroupPolicy(policy) && (role == "owner" || policy == "everyone" || (role == "admin" && policy == "admins"))
}

type groupSettingsPatch struct {
	RequireApproval     *bool   `json:"requireApproval"`
	AdminCanInvite      *bool   `json:"adminCanInvite"`
	AdminCanApprove     *bool   `json:"adminCanApprove"`
	AdminCanEditInfo    *bool   `json:"adminCanEditInfo"`
	WhoCanSend          *string `json:"whoCanSend"`
	WhoCanEditInfo      *string `json:"whoCanEditInfo"`
	WhoCanInvite        *string `json:"whoCanInvite"`
	WhoCanPin           *string `json:"whoCanPin"`
	WhoCanCreateChannel *string `json:"whoCanCreateChannel"`
	WhoCanMentionAll    *string `json:"whoCanMentionAll"`
}

func applyGroupSettings(v groupGovernanceSettings, p groupSettingsPatch) (groupGovernanceSettings, bool) {
	if p.RequireApproval != nil {
		v.RequireApproval = *p.RequireApproval
	}
	if p.AdminCanApprove != nil {
		v.AdminCanApprove = *p.AdminCanApprove
	}
	for _, pair := range []struct {
		dst *string
		src *string
	}{
		{&v.WhoCanSend, p.WhoCanSend}, {&v.WhoCanPin, p.WhoCanPin}, {&v.WhoCanCreateChannel, p.WhoCanCreateChannel}, {&v.WhoCanMentionAll, p.WhoCanMentionAll},
	} {
		if pair.src != nil {
			if !validGroupPolicy(*pair.src) {
				return v, false
			}
			*pair.dst = *pair.src
		}
	}
	for _, pair := range []struct {
		policy    *string
		legacy    *bool
		newPolicy *string
		oldFlag   *bool
	}{
		{&v.WhoCanEditInfo, &v.AdminCanEditInfo, p.WhoCanEditInfo, p.AdminCanEditInfo},
		{&v.WhoCanInvite, &v.AdminCanInvite, p.WhoCanInvite, p.AdminCanInvite},
	} {
		if pair.newPolicy != nil {
			if !validGroupPolicy(*pair.newPolicy) || (pair.oldFlag != nil && *pair.oldFlag != (*pair.newPolicy != "owner")) {
				return v, false
			}
			*pair.policy = *pair.newPolicy
		} else if pair.oldFlag != nil && *pair.oldFlag != (*pair.policy != "owner") {
			// An unchanged legacy switch must not collapse the wider everyone policy.
			*pair.policy = legacyGroupPolicy(*pair.oldFlag)
		}
		*pair.legacy = *pair.policy != "owner"
	}
	return v, true
}

// The caller has locked the conversation and membership before reading policy.
// Direct conversations keep their existing send behavior.
func groupSendAllowed(ctx context.Context, tx pgx.Tx, conversationID, userID int64) (bool, error) {
	var roomType, role, policy string
	err := tx.QueryRow(ctx, `SELECT c.type, cm.role, COALESCE(gs.who_can_send,'everyone')
 FROM conversations c JOIN conversation_members cm ON cm.conversation_id=c.id
 LEFT JOIN group_settings gs ON gs.conversation_id=c.id
 WHERE c.id=$1 AND cm.user_id=$2`, conversationID, userID).Scan(&roomType, &role, &policy)
	return roomType != "group" || groupPermission(role, groupGovernanceSettings{WhoCanSend: policy}, "send"), err
}

func inviteHash(token string) (string, bool) {
	if len(token) != 64 {
		return "", false
	}
	b, err := hex.DecodeString(token)
	if err != nil || len(b) != 32 {
		return "", false
	}
	h := sha256.Sum256(b)
	return hex.EncodeToString(h[:]), true
}

// Persist only audit metadata, never plaintext invitation tokens or message bodies.
func writeGroupAudit(ctx context.Context, tx pgx.Tx, groupID, actorID int64, action string, targetID *int64, details any) error {
	value, err := json.Marshal(details)
	if err != nil {
		return err
	}
	_, err = tx.Exec(ctx, `INSERT INTO group_admin_audit(conversation_id,actor_id,action,target_user_id,details)
  VALUES($1,$2,$3,$4,$5::jsonb)`, groupID, actorID, action, targetID, string(value))
	return err
}

func (s *server) getGroupSettings(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	_, v, err := s.groupGovernance(r.Context(), id, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not a group member")
		return
	}
	httpx.JSON(w, http.StatusOK, v)
}

func (s *server) patchGroupSettings(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var patch groupSettingsPatch
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&patch) != nil {
		httpx.Error(w, 400, "invalid settings")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot update settings")
		return
	}
	defer tx.Rollback(r.Context())
	role, current, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || role != "owner" {
		httpx.Error(w, 403, "group owner permission required")
		return
	}
	body, valid := applyGroupSettings(current, patch)
	if !valid {
		httpx.Error(w, 400, "invalid or conflicting group permissions")
		return
	}
	_, err = tx.Exec(r.Context(), `INSERT INTO group_settings(conversation_id,require_approval,admin_can_invite,admin_can_approve,admin_can_edit_info,
 who_can_send,who_can_edit_info,who_can_invite,who_can_pin,who_can_create_channel,who_can_mention_all)
 VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11)
 ON CONFLICT(conversation_id) DO UPDATE SET require_approval=EXCLUDED.require_approval,
 admin_can_invite=EXCLUDED.admin_can_invite,admin_can_approve=EXCLUDED.admin_can_approve,admin_can_edit_info=EXCLUDED.admin_can_edit_info,
 who_can_send=EXCLUDED.who_can_send,who_can_edit_info=EXCLUDED.who_can_edit_info,who_can_invite=EXCLUDED.who_can_invite,
 who_can_pin=EXCLUDED.who_can_pin,who_can_create_channel=EXCLUDED.who_can_create_channel,who_can_mention_all=EXCLUDED.who_can_mention_all`,
		id, body.RequireApproval, body.AdminCanInvite, body.AdminCanApprove, body.AdminCanEditInfo,
		body.WhoCanSend, body.WhoCanEditInfo, body.WhoCanInvite, body.WhoCanPin, body.WhoCanCreateChannel, body.WhoCanMentionAll)
	if err != nil || writeGroupAudit(r.Context(), tx, id, claims.UserID, "settings.updated", nil, body) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot update settings")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), id), realtimeEvent{Type: "conversation.updated", ConversationID: id})
	httpx.JSON(w, 200, body)
}

func (s *server) createGroupInvite(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var body struct {
		ExpiresInHours int `json:"expiresInHours"`
		MaxUses        int `json:"maxUses"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&body) != nil || body.ExpiresInHours < 1 || body.ExpiresInHours > 720 || body.MaxUses < 0 || body.MaxUses > 10000 {
		httpx.Error(w, 400, "expiry must be 1-720 hours and maxUses 0-10000")
		return
	}
	bytes := make([]byte, 32)
	if _, err := rand.Read(bytes); err != nil {
		httpx.Error(w, 500, "cannot create invitation")
		return
	}
	token := hex.EncodeToString(bytes)
	hash, _ := inviteHash(token)
	expires := time.Now().UTC().Add(time.Duration(body.ExpiresInHours) * time.Hour)
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot create invitation")
		return
	}
	defer tx.Rollback(r.Context())
	role, v, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || !groupPermission(role, v, "invite") {
		httpx.Error(w, 403, "group invitation permission required")
		return
	}
	var linkID int64
	var max *int
	if body.MaxUses > 0 {
		max = &body.MaxUses
	}
	err = tx.QueryRow(r.Context(), `INSERT INTO group_invite_links(conversation_id,token_hash,created_by,expires_at,max_uses)
 VALUES($1,$2,$3,$4,$5) RETURNING id`, id, hash, claims.UserID, expires, max).Scan(&linkID)
	if err != nil || writeGroupAudit(r.Context(), tx, id, claims.UserID, "invite.created", nil, map[string]any{"inviteId": linkID, "expiresAt": expires, "maxUses": max}) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot create invitation")
		return
	}
	httpx.JSON(w, 201, map[string]any{"id": linkID, "token": token, "expiresAt": expires, "maxUses": max})
}

func groupGovernanceTx(ctx context.Context, tx pgx.Tx, groupID, userID int64, lock bool) (string, groupGovernanceSettings, error) {
	lockSuffix := ""
	if lock {
		// Serialize permission changes with authorized writes, including first settings insert.
		var id int64
		if err := tx.QueryRow(ctx, `SELECT id FROM conversations WHERE id=$1 AND type='group' FOR UPDATE`, groupID).Scan(&id); err != nil {
			return "", groupGovernanceSettings{}, err
		}
		lockSuffix = " FOR UPDATE OF cm"
	}
	return scanGroupSettings(tx.QueryRow(ctx, groupSettingsQuery+lockSuffix, groupID, userID))
}

func (s *server) listGroupInvites(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	// One snapshot for permission and page. Aggregate the ordered page once
	// rather than transmitting the same settings alongside every row.
	var ids []int64
	var expires, created []time.Time
	var revoked []*time.Time
	var maxUses []*int
	var useCounts []int
	role, cfg, err := scanGroupSettings(s.db.QueryRow(r.Context(), `WITH viewer AS MATERIALIZED (`+groupSettingsQuery+`)
 SELECT viewer.*,p.ids,p.expires,p.max_uses,p.use_counts,p.revoked,p.created
 FROM viewer CROSS JOIN LATERAL (
 SELECT array_agg(id) AS ids,array_agg(expires_at) AS expires,array_agg(max_uses) AS max_uses,
 array_agg(use_count) AS use_counts,array_agg(revoked_at) AS revoked,array_agg(created_at) AS created
 FROM (SELECT id,expires_at,max_uses,use_count,revoked_at,created_at FROM group_invite_links
 WHERE conversation_id=$1 ORDER BY id DESC LIMIT 50) page
 ) p`, id, claims.UserID), &ids, &expires, &maxUses, &useCounts, &revoked, &created)
	if err == pgx.ErrNoRows || (err == nil && !groupPermission(role, cfg, "invite")) {
		httpx.Error(w, 403, "group invitation permission required")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot load invitations")
		return
	}
	items := make([]groupInviteLink, len(ids))
	for i, id := range ids {
		items[i] = groupInviteLink{ID: id, ExpiresAt: expires[i], MaxUses: maxUses[i], UseCount: useCounts[i], RevokedAt: revoked[i], CreatedAt: created[i]}
	}
	httpx.JSON(w, 200, items)
}

func (s *server) revokeGroupInvite(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	inviteID, ok := parseID(w, r.PathValue("inviteId"))
	if !ok {
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot revoke invitation")
		return
	}
	defer tx.Rollback(r.Context())
	role, v, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || !groupPermission(role, v, "invite") {
		httpx.Error(w, 403, "group invitation permission required")
		return
	}
	if role == "member" {
		var creator *int64
		err := tx.QueryRow(r.Context(), `SELECT created_by FROM group_invite_links
 WHERE id=$1 AND conversation_id=$2 AND revoked_at IS NULL FOR UPDATE`, inviteID, id).Scan(&creator)
		if err == pgx.ErrNoRows {
			httpx.Error(w, 404, "active invitation not found")
			return
		}
		if err != nil {
			httpx.Error(w, 500, "cannot verify invitation owner")
			return
		}
		if creator == nil || *creator != claims.UserID {
			httpx.Error(w, 403, "cannot revoke another member's invitation")
			return
		}
	}
	tag, err := tx.Exec(r.Context(), `UPDATE group_invite_links SET revoked_at=NOW()
 WHERE id=$1 AND conversation_id=$2 AND revoked_at IS NULL`, inviteID, id)
	if err != nil {
		httpx.Error(w, 500, "cannot revoke invitation")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "active invitation not found")
		return
	}
	if writeGroupAudit(r.Context(), tx, id, claims.UserID, "invite.revoked", nil, map[string]any{"inviteId": inviteID}) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot revoke invitation")
		return
	}
	httpx.JSON(w, 200, map[string]any{"ok": true})
}

func (s *server) previewGroupInvite(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	hash, ok := inviteHash(r.PathValue("token"))
	if !ok {
		httpx.Error(w, 404, "invitation not found")
		return
	}
	var id int64
	var name string
	var expires time.Time
	var require bool
	var memberCount int
	var used int
	var max *int
	var revoked *time.Time
	err := s.db.QueryRow(r.Context(), `SELECT l.conversation_id,COALESCE(c.name,'Nhóm ChatNet'),l.expires_at,
 COALESCE(gs.require_approval,FALSE),(SELECT COUNT(*) FROM conversation_members WHERE conversation_id=c.id),
 l.use_count,l.max_uses,l.revoked_at
 FROM group_invite_links l JOIN conversations c ON c.id=l.conversation_id AND c.type='group'
 LEFT JOIN group_settings gs ON gs.conversation_id=c.id
 WHERE l.token_hash=$1`, hash).Scan(&id, &name, &expires, &require, &memberCount, &used, &max, &revoked)
	if err != nil || revoked != nil || !time.Now().Before(expires) || (max != nil && used >= *max) {
		httpx.Error(w, 410, "invitation expired or unavailable")
		return
	}
	var member bool
	var pending bool
	_ = s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2),
 EXISTS(SELECT 1 FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2 AND status='pending')`, id, claims.UserID).Scan(&member, &pending)
	httpx.JSON(w, 200, map[string]any{"conversationId": id, "name": name, "memberCount": memberCount, "requireApproval": require, "expiresAt": expires, "isMember": member, "pending": pending})
}

func (s *server) joinGroupInvite(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	hash, ok := inviteHash(r.PathValue("token"))
	if !ok {
		httpx.Error(w, 404, "invitation not found")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	defer tx.Rollback(r.Context())
	var groupID, linkID int64
	// Serialize joins through different links and use the same group-first
	// lock order as settings, revocation and approval writes.
	err = tx.QueryRow(r.Context(), `SELECT c.id FROM group_invite_links l
 JOIN conversations c ON c.id=l.conversation_id AND c.type='group'
 WHERE l.token_hash=$1 FOR UPDATE OF c`, hash).Scan(&groupID)
	if err != nil {
		httpx.Error(w, 410, "invitation expired or unavailable")
		return
	}
	var expires time.Time
	var max *int
	var uses int
	var revoked *time.Time
	var approval bool
	err = tx.QueryRow(r.Context(), `SELECT l.id,l.conversation_id,l.expires_at,l.max_uses,l.use_count,l.revoked_at,
 COALESCE(gs.require_approval,FALSE) FROM group_invite_links l
 JOIN conversations c ON c.id=l.conversation_id AND c.type='group'
 LEFT JOIN group_settings gs ON gs.conversation_id=c.id
 WHERE l.token_hash=$1 AND l.conversation_id=$2 FOR UPDATE OF l`, hash, groupID).Scan(&linkID, &groupID, &expires, &max, &uses, &revoked, &approval)
	if err != nil || revoked != nil || !time.Now().Before(expires) || (max != nil && uses >= *max) {
		httpx.Error(w, 410, "invitation expired or unavailable")
		return
	}
	var member bool
	var pending bool
	err = tx.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2),
 EXISTS(SELECT 1 FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2 AND status='pending')`, groupID, claims.UserID).Scan(&member, &pending)
	if err != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	if member || pending {
		httpx.JSON(w, 200, map[string]any{"conversationId": groupID, "status": map[bool]string{true: "member", false: "pending"}[member]})
		return
	}
	if approval {
		_, err = tx.Exec(r.Context(), `INSERT INTO group_join_requests(conversation_id,user_id,invite_id,status,created_at,reviewed_by,reviewed_at)
 VALUES($1,$2,$3,'pending',NOW(),NULL,NULL)
 ON CONFLICT(conversation_id,user_id) DO UPDATE SET status='pending',invite_id=EXCLUDED.invite_id,
 created_at=NOW(),reviewed_by=NULL,reviewed_at=NULL`, groupID, claims.UserID, linkID)
	} else {
		_, err = tx.Exec(r.Context(), `INSERT INTO conversation_members(conversation_id,user_id,role)
 VALUES($1,$2,'member') ON CONFLICT DO NOTHING`, groupID, claims.UserID)
	}
	if err != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	_, err = tx.Exec(r.Context(), `UPDATE group_invite_links SET use_count=use_count+1 WHERE id=$1`, linkID)
	if err != nil || writeGroupAudit(r.Context(), tx, groupID, claims.UserID, map[bool]string{true: "join.requested", false: "member.joined"}[approval], &claims.UserID, map[string]any{"inviteId": linkID}) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot join group")
		return
	}
	if !approval {
		s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), groupID), realtimeEvent{Type: "conversation.updated", ConversationID: groupID})
	}
	httpx.JSON(w, 200, map[string]any{"conversationId": groupID, "status": map[bool]string{true: "pending", false: "member"}[approval]})
}

func (s *server) listGroupJoinRequests(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var ids, userIDs []int64
	var usernames, displayNames []string
	var created []time.Time
	role, cfg, err := scanGroupSettings(s.db.QueryRow(r.Context(), `WITH viewer AS MATERIALIZED (`+groupSettingsQuery+`)
 SELECT viewer.*,p.ids,p.user_ids,p.usernames,p.display_names,p.created
 FROM viewer CROSS JOIN LATERAL (
 SELECT array_agg(id) AS ids,array_agg(user_id) AS user_ids,array_agg(username) AS usernames,
 array_agg(display_name) AS display_names,array_agg(created_at) AS created
 FROM (SELECT jr.id,jr.user_id,u.username,u.display_name,jr.created_at
 FROM group_join_requests jr JOIN users u ON u.id=jr.user_id
 WHERE jr.conversation_id=$1 AND jr.status='pending' ORDER BY jr.created_at ASC LIMIT 100) page
 ) p`, id, claims.UserID), &ids, &userIDs, &usernames, &displayNames, &created)
	if err == pgx.ErrNoRows || (err == nil && !groupPermission(role, cfg, "approve")) {
		httpx.Error(w, 403, "group approval permission required")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot load requests")
		return
	}
	items := make([]groupJoinRequest, len(ids))
	for i, id := range ids {
		items[i] = groupJoinRequest{ID: id, UserID: userIDs[i], Username: usernames[i], DisplayName: displayNames[i], CreatedAt: created[i]}
	}
	httpx.JSON(w, 200, items)
}

func (s *server) reviewGroupJoinRequest(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	reqID, ok := parseID(w, r.PathValue("requestId"))
	if !ok {
		return
	}
	var body struct {
		Approve bool `json:"approve"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&body) != nil {
		httpx.Error(w, 400, "invalid request")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot review request")
		return
	}
	defer tx.Rollback(r.Context())
	role, v, err := groupGovernanceTx(r.Context(), tx, id, claims.UserID, true)
	if err != nil || !groupPermission(role, v, "approve") {
		httpx.Error(w, 403, "group approval permission required")
		return
	}
	var targetID int64
	err = tx.QueryRow(r.Context(), `SELECT user_id FROM group_join_requests
 WHERE id=$1 AND conversation_id=$2 AND status='pending' FOR UPDATE`, reqID, id).Scan(&targetID)
	if err != nil {
		httpx.Error(w, 404, "pending request not found")
		return
	}
	if body.Approve {
		_, err = tx.Exec(r.Context(), `INSERT INTO conversation_members(conversation_id,user_id,role)
   VALUES($1,$2,'member') ON CONFLICT DO NOTHING`, id, targetID)
		if err != nil {
			httpx.Error(w, 500, "cannot approve request")
			return
		}
	}
	status := "rejected"
	action := "join.rejected"
	if body.Approve {
		status = "approved"
		action = "join.approved"
	}
	_, err = tx.Exec(r.Context(), `UPDATE group_join_requests SET status=$1,reviewed_by=$2,reviewed_at=NOW()
 WHERE id=$3`, status, claims.UserID, reqID)
	if err != nil || writeGroupAudit(r.Context(), tx, id, claims.UserID, action, &targetID, map[string]any{"requestId": reqID}) != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 500, "cannot review request")
		return
	}
	if body.Approve {
		s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), id), realtimeEvent{Type: "conversation.updated", ConversationID: id})
	}
	httpx.JSON(w, 200, map[string]any{"ok": true, "status": status, "userId": targetID})
}

// Read the common case from a small newest-row window. If private entries
// leave the page short, compute visible channels once for the older remainder.
// The viewer role is checked in the same snapshot as the audit records.
const groupAuditPageSQL = `WITH viewer AS MATERIALIZED (
 SELECT cm.role FROM conversation_members cm JOIN conversations c ON c.id=cm.conversation_id AND c.type='group'
 WHERE cm.conversation_id=$1 AND cm.user_id=$3 AND cm.role IN ('owner','admin')
), raw_head AS MATERIALIZED (
 SELECT a.* FROM group_admin_audit a CROSS JOIN viewer v
 WHERE a.conversation_id=$1 AND a.id<$2 ORDER BY a.id DESC LIMIT 64
), head AS MATERIALIZED (
 SELECT a.* FROM raw_head a CROSS JOIN viewer v
 WHERE (NOT(a.details ? 'channelId') OR (COALESCE((a.details->>'channelId')::bigint,0)=0 OR EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=(a.details->>'channelId')::bigint AND gc.conversation_id=$1 AND (NOT gc.private OR v.role='owner' OR EXISTS(SELECT 1 FROM group_channel_members chosen WHERE chosen.channel_id=gc.id AND chosen.user_id=$3)))))
 AND (NOT(a.details ? 'messageId') OR EXISTS(SELECT 1 FROM messages m WHERE m.id=(a.details->>'messageId')::bigint AND (COALESCE(m.channel_id,0)=0 OR EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.conversation_id=$1 AND (NOT gc.private OR v.role='owner' OR EXISTS(SELECT 1 FROM group_channel_members chosen WHERE chosen.channel_id=gc.id AND chosen.user_id=$3))))))
 ORDER BY a.id DESC LIMIT 50
), visible_channels AS MATERIALIZED (
 SELECT gc.id FROM group_channels gc CROSS JOIN viewer v
 LEFT JOIN group_channel_members chosen ON chosen.channel_id=gc.id AND chosen.user_id=$3
 WHERE gc.conversation_id=$1 AND (NOT gc.private OR v.role='owner' OR chosen.user_id IS NOT NULL)
), rest AS (
 SELECT a.* FROM group_admin_audit a CROSS JOIN viewer v
 WHERE a.conversation_id=$1 AND a.id<(SELECT min(id) FROM raw_head)
 AND (NOT(a.details ? 'channelId') OR COALESCE((a.details->>'channelId')::bigint,0)=0 OR (a.details->>'channelId')::bigint IN (SELECT id FROM visible_channels))
 AND (NOT(a.details ? 'messageId') OR EXISTS(SELECT 1 FROM messages m WHERE m.id=(a.details->>'messageId')::bigint
  AND (COALESCE(m.channel_id,0)=0 OR m.channel_id IN (SELECT id FROM visible_channels))))
 ORDER BY a.id DESC LIMIT (SELECT 50-count(*) FROM head)
), page AS (
 SELECT * FROM head UNION ALL SELECT * FROM rest
)
SELECT a.id,a.actor_id,COALESCE(u.username,''),a.action,a.target_user_id,a.details,a.created_at
 FROM page a LEFT JOIN users u ON u.id=a.actor_id
ORDER BY a.id DESC LIMIT 50`

func (s *server) listGroupAudit(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	role, v, err := s.groupGovernance(r.Context(), id, claims.UserID)
	if err != nil || !groupPermission(role, v, "audit") {
		httpx.Error(w, 403, "group admin permission required")
		return
	}
	before := int64(9223372036854775807)
	if v := r.URL.Query().Get("before"); v != "" {
		before, err = strconv.ParseInt(v, 10, 64)
		if err != nil || before < 1 {
			httpx.Error(w, 400, "invalid before cursor")
			return
		}
	}
	rows, err := s.db.Query(r.Context(), groupAuditPageSQL, id, before, claims.UserID)
	if err != nil {
		httpx.Error(w, 500, "cannot load audit")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var key int64
		var actorID, targetID *int64
		var actor, action string
		var details json.RawMessage
		var date time.Time
		if rows.Scan(&key, &actorID, &actor, &action, &targetID, &details, &date) != nil {
			httpx.Error(w, 500, "cannot load audit")
			return
		}
		items = append(items, map[string]any{"id": key, "actorId": actorID, "actor": actor, "action": action, "targetUserId": targetID, "details": details, "createdAt": date})
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load audit")
		return
	}
	// An empty, authorization-scoped page may mean the role changed after
	// the initial check. Confirm permission before returning an empty result.
	if len(items) == 0 {
		rows.Close()
		role, v, err := s.groupGovernance(r.Context(), id, claims.UserID)
		if err != nil || !groupPermission(role, v, "audit") {
			httpx.Error(w, 403, "group admin permission required")
			return
		}
	}
	httpx.JSON(w, 200, items)
}
