package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

type groupMember struct {
	ID          int64  `json:"id"`
	Username    string `json:"username"`
	DisplayName string `json:"displayName"`
	Role        string `json:"role"`
	Nickname    string `json:"nickname"`
	Online      bool   `json:"online"`
}

func (s *server) groupRole(ctx context.Context, conversationID, userID int64) (string, error) {
	var role string
	err := s.db.QueryRow(ctx, `
		SELECT cm.role
		FROM conversation_members cm
		JOIN conversations c ON c.id=cm.conversation_id
		WHERE cm.conversation_id=$1
		  AND cm.user_id=$2
		  AND c.type='group'
	`, conversationID, userID).Scan(&role)
	return role, err
}

// groupMembers lists the room for viewer. People who blocked each other, in
// either direction, never see each other online, as elsewhere in the app.
func (s *server) groupMembers(ctx context.Context, conversationID, viewer int64) ([]groupMember, error) {
	rows, err := s.db.Query(ctx, `
		SELECT u.id,u.username,u.display_name,
		  u.show_online_status AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		    (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocked_id=$2 AND b.blocker_id=u.id)),
		  cm.role,
  CASE WHEN c.type='group' THEN cm.nickname ELSE '' END
		FROM conversation_members cm
		JOIN users u ON u.id=cm.user_id
		JOIN conversations c ON c.id=cm.conversation_id
		WHERE cm.conversation_id=$1
		ORDER BY
		  CASE cm.role WHEN 'owner' THEN 0 WHEN 'admin' THEN 1 ELSE 2 END,
		  u.username ASC
	`, conversationID, viewer)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	items := []groupMember{}
	for rows.Next() {
		var item groupMember
		var showOnline bool
		if err := rows.Scan(&item.ID, &item.Username, &item.DisplayName, &showOnline, &item.Role, &item.Nickname); err != nil {
			return nil, err
		}
		item.Online = showOnline && s.redis.Exists(ctx, presenceKey(item.ID)).Val() > 0
		items = append(items, item)
	}
	return items, rows.Err()
}

func (s *server) listGroupMembers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.isMember(r.Context(), conversationID, claims.UserID) {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}
	if !s.allowDirectConversation(w, r, conversationID, claims.UserID) {
		return
	}

	items, err := s.groupMembers(r.Context(), conversationID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load group members")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) updateGroup(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	role, settings, err := s.groupGovernance(r.Context(), conversationID, claims.UserID)
	if err != nil || !groupPermission(role, settings, "edit") {
		httpx.Error(w, http.StatusForbidden, "group edit permission required")
		return
	}

	var body struct {
		Name string `json:"name"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	name := strings.TrimSpace(body.Name)
	if name == "" || len(name) > 120 {
		httpx.Error(w, http.StatusBadRequest, "group name must be between 1 and 120 characters")
		return
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update group")
		return
	}
	defer tx.Rollback(r.Context())
	role, settings, err = groupGovernanceTx(r.Context(), tx, conversationID, claims.UserID, true)
	if err != nil || !groupPermission(role, settings, "edit") {
		httpx.Error(w, http.StatusForbidden, "group edit permission required")
		return
	}
	var oldName string
	if err := tx.QueryRow(r.Context(), `SELECT COALESCE(name,'') FROM conversations WHERE id=$1 AND type='group' FOR UPDATE`, conversationID).Scan(&oldName); err != nil {
		httpx.Error(w, http.StatusNotFound, "group not found")
		return
	}
	tag, err := tx.Exec(r.Context(), `
		UPDATE conversations c
		SET name=$1
		WHERE c.id=$2 AND c.type='group'
	`, name, conversationID)
	if err != nil || tag.RowsAffected() == 0 {
		httpx.Error(w, http.StatusForbidden, "group edit permission required")
		return
	}
	if err := writeGroupAudit(r.Context(), tx, conversationID, claims.UserID, "group.renamed", nil, map[string]any{"before": oldName, "after": name}); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update group")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update group")
		return
	}

	memberIDs := s.memberIDs(r.Context(), conversationID)
	s.publishConversationEvent(r.Context(), memberIDs, realtimeEvent{
		Type:           "conversation.updated",
		ConversationID: conversationID,
	})
	httpx.JSON(w, http.StatusOK, map[string]any{
		"id":   conversationID,
		"name": name,
	})
}

// groupMemberInvitationEligible locks the accepted friendship for the duration
// of the membership transaction so an invite cannot race with an unfriend.
func groupMemberInvitationEligible(ctx context.Context, tx pgx.Tx, actorID, candidateID int64) (bool, error) {
	if actorID == candidateID {
		return false, nil
	}
	var allowed bool
	err := tx.QueryRow(ctx, `
		SELECT NOT EXISTS (
			SELECT 1 FROM user_blocks b
			WHERE (b.blocker_id=$1 AND b.blocked_id=$2)
			   OR (b.blocker_id=$2 AND b.blocked_id=$1)
		)
		FROM friend_connections f
		WHERE f.user_low=LEAST($1,$2)
		  AND f.user_high=GREATEST($1,$2)
		  AND f.status='accepted'
		FOR SHARE
	`, actorID, candidateID).Scan(&allowed)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return allowed, err
}

func (s *server) addGroupMembers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	role, settings, err := s.groupGovernance(r.Context(), conversationID, claims.UserID)
	if err != nil || !groupPermission(role, settings, "invite") {
		httpx.Error(w, http.StatusForbidden, "group invitation permission required")
		return
	}

	var body struct {
		Usernames []string `json:"usernames"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	if len(body.Usernames) == 0 || len(body.Usernames) > 50 {
		httpx.Error(w, http.StatusBadRequest, "provide between 1 and 50 usernames")
		return
	}

	seen := map[string]bool{}
	type candidate struct {
		id       int64
		username string
	}
	candidates := []candidate{}
	missing := []string{}
	for _, raw := range body.Usernames {
		username := strings.ToLower(strings.TrimSpace(strings.TrimPrefix(raw, "@")))
		if username == "" || seen[username] {
			continue
		}
		seen[username] = true
		var id int64
		if err := s.db.QueryRow(r.Context(), `
			SELECT id FROM users WHERE username=$1
		`, username).Scan(&id); err != nil {
			missing = append(missing, username)
			continue
		}
		candidates = append(candidates, candidate{id: id, username: username})
	}
	if len(missing) > 0 {
		httpx.Error(w, http.StatusBadRequest, "users not found: "+strings.Join(missing, ", "))
		return
	}
	if len(candidates) == 0 {
		httpx.Error(w, http.StatusBadRequest, "no valid users to add")
		return
	}

	// Lock the acting membership until commit: a demoted/kicked admin cannot
	// complete a partially authorized batch of new invitations.
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot add group members")
		return
	}
	defer tx.Rollback(r.Context())
	currentRole, currentSettings, err := groupGovernanceTx(r.Context(), tx, conversationID, claims.UserID, true)
	if err != nil || !groupPermission(currentRole, currentSettings, "invite") {
		httpx.Error(w, http.StatusForbidden, "group invitation permission required")
		return
	}
	// Validate the entire batch before inserting anyone. A username cannot
	// bypass the friend-only invitation rule or add only part of a batch.
	for _, candidate := range candidates {
		allowed, err := groupMemberInvitationEligible(r.Context(), tx, claims.UserID, candidate.id)
		if err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot verify friendship")
			return
		}
		if !allowed {
			httpx.Error(w, http.StatusForbidden, "chỉ có thể thêm bạn bè đã kết bạn vào nhóm: @"+candidate.username)
			return
		}
	}
	addedIDs := []int64{}
	for _, candidate := range candidates {
		tag, err := tx.Exec(r.Context(), `
			INSERT INTO conversation_members(conversation_id,user_id,role)
			VALUES($1,$2,'member')
			ON CONFLICT(conversation_id,user_id) DO NOTHING
		`, conversationID, candidate.id)
		if err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot add group member")
			return
		}
		if tag.RowsAffected() > 0 {
			addedIDs = append(addedIDs, candidate.id)
		}
	}
	if len(addedIDs) > 0 {
		if err := writeGroupAudit(r.Context(), tx, conversationID, claims.UserID, "member.added", nil, map[string]any{"userIds": addedIDs}); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot record member changes")
			return
		}
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot add group members")
		return
	}

	memberIDs := s.memberIDs(r.Context(), conversationID)
	s.publishConversationEvent(r.Context(), memberIDs, realtimeEvent{
		Type:           "conversation.updated",
		ConversationID: conversationID,
	})

	if len(addedIDs) > 0 {
		var groupName string
		_ = s.db.QueryRow(r.Context(), `
			SELECT COALESCE(name,'ChatNet') FROM conversations WHERE id=$1
		`, conversationID).Scan(&groupName)
		s.sendPushAsync(addedIDs, onesignalx.Notification{
			Title:      groupName,
			MessageKey: "group.member.added", Args: []string{claims.Username},
			URL:  fmt.Sprintf("https://chat.codelocal.cloud/?conversation=%d", conversationID),
			Data: map[string]any{"type": "group.member.added", "conversationId": conversationID},
		})
	}

	httpx.JSON(w, http.StatusOK, map[string]any{
		"addedUserIds": addedIDs,
		"memberCount":  len(memberIDs),
	})
}

func (s *server) updateGroupMemberRole(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	targetID, ok := parseID(w, r.PathValue("userId"))
	if !ok {
		return
	}

	var body struct {
		Role string `json:"role"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	if body.Role != "admin" && body.Role != "member" && body.Role != "owner" {
		httpx.Error(w, http.StatusBadRequest, "role must be owner, admin or member")
		return
	}
	if targetID == claims.UserID {
		httpx.Error(w, http.StatusBadRequest, "owner role cannot be changed here")
		return
	}

	// Serialize ownership changes with the acting owner's membership row.
	// An owner demoted while this request was in flight must not update roles.
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update member role")
		return
	}
	defer tx.Rollback(r.Context())
	var actorRole string
	err = tx.QueryRow(r.Context(), `
		SELECT cm.role FROM conversation_members cm
		WHERE cm.conversation_id=$1 AND cm.user_id=$2
		  AND EXISTS (SELECT 1 FROM conversations c WHERE c.id=cm.conversation_id AND c.type='group')
		FOR UPDATE
	`, conversationID, claims.UserID).Scan(&actorRole)
	if err != nil || actorRole != "owner" {
		httpx.Error(w, http.StatusForbidden, "group owner permission required")
		return
	}
	var targetRole string
	if err := tx.QueryRow(r.Context(), `
		SELECT role FROM conversation_members
		WHERE conversation_id=$1 AND user_id=$2 FOR UPDATE
	`, conversationID, targetID).Scan(&targetRole); err != nil {
		httpx.Error(w, http.StatusNotFound, "group member not found")
		return
	}
	if targetRole == "owner" {
		httpx.Error(w, http.StatusConflict, "group ownership changed")
		return
	}

	if body.Role == "owner" {
		if _, err := tx.Exec(r.Context(), `
			UPDATE conversation_members SET role='admin'
			WHERE conversation_id=$1 AND user_id=$2 AND role='owner'
		`, conversationID, claims.UserID); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot transfer ownership")
			return
		}
	}
	if _, err := tx.Exec(r.Context(), `
		UPDATE conversation_members SET role=$1
		WHERE conversation_id=$2 AND user_id=$3
	`, body.Role, conversationID, targetID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update member role")
		return
	}
	if err := writeGroupAudit(r.Context(), tx, conversationID, claims.UserID, "member.role.updated", &targetID, map[string]any{"before": targetRole, "after": body.Role}); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot record role change")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update member role")
		return
	}

	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{
		Type:           "conversation.updated",
		ConversationID: conversationID,
	})
	httpx.JSON(w, http.StatusOK, map[string]any{
		"userId": targetID,
		"role":   body.Role,
	})
}

func (s *server) removeGroupMember(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	targetID, ok := parseID(w, r.PathValue("userId"))
	if !ok {
		return
	}

	actorRole, err := s.groupRole(r.Context(), conversationID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not a group member")
		return
	}

	var targetRole string
	var targetUsername string
	if err := s.db.QueryRow(r.Context(), `
		SELECT cm.role,u.username
		FROM conversation_members cm
		JOIN users u ON u.id=cm.user_id
		WHERE cm.conversation_id=$1 AND cm.user_id=$2
	`, conversationID, targetID).Scan(&targetRole, &targetUsername); err != nil {
		httpx.Error(w, http.StatusNotFound, "group member not found")
		return
	}

	if targetID == claims.UserID {
		if actorRole == "owner" {
			httpx.Error(w, http.StatusConflict, "group owner cannot leave before transferring ownership")
			return
		}
	} else {
		switch actorRole {
		case "owner":
			if targetRole == "owner" {
				httpx.Error(w, http.StatusBadRequest, "cannot remove group owner")
				return
			}
		case "admin":
			if targetRole != "member" {
				httpx.Error(w, http.StatusForbidden, "admin can remove members only")
				return
			}
		default:
			httpx.Error(w, http.StatusForbidden, "group admin permission required")
			return
		}
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot remove group member")
		return
	}
	defer tx.Rollback(r.Context())
	tag, err := tx.Exec(r.Context(), `
		DELETE FROM conversation_members target
		USING conversation_members actor
		WHERE target.conversation_id=$1 AND target.user_id=$2
		  AND actor.conversation_id=target.conversation_id AND actor.user_id=$3
		  AND (
		    ($2=$3 AND actor.role<>'owner')
		    OR ($2<>$3 AND (
		      (actor.role='owner' AND target.role<>'owner')
		      OR (actor.role='admin' AND target.role='member')
		    ))
		  )
	`, conversationID, targetID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot remove group member")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, http.StatusForbidden, "group permission changed; try again")
		return
	}
	if _, err := tx.Exec(r.Context(), `
		INSERT INTO call_revocations(reason,conversation_id,actor_user_id,target_user_id)
		VALUES('member_removed',$1,$2,$3)`, conversationID, claims.UserID, targetID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot remove group member")
		return
	}
	action := "member.removed"
	if targetID == claims.UserID {
		action = "member.left"
	}
	if err := writeGroupAudit(r.Context(), tx, conversationID, claims.UserID, action, &targetID, map[string]any{"username": targetUsername}); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot record member change")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot remove group member")
		return
	}

	// Existing members refresh the group, but the removed user must purge the
	// conversation immediately instead of retaining cached messages/media.
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), conversationID), realtimeEvent{
		Type:           "conversation.updated",
		ConversationID: conversationID,
	})
	s.publishConversationEvent(r.Context(), []int64{targetID}, realtimeEvent{
		Type:           "conversation.removed",
		ConversationID: conversationID,
	})

	if targetID != claims.UserID {
		var groupName string
		_ = s.db.QueryRow(r.Context(), `
			SELECT COALESCE(name,'ChatNet') FROM conversations WHERE id=$1
		`, conversationID).Scan(&groupName)
		s.sendPushAsync([]int64{targetID}, onesignalx.Notification{
			Title:      groupName,
			MessageKey: "group.member.removed", Args: []string{claims.Username},
			URL:  "https://chat.codelocal.cloud/",
			Data: map[string]any{"type": "group.member.removed", "conversationId": conversationID},
		})
	}

	httpx.JSON(w, http.StatusOK, map[string]any{
		"ok":        true,
		"userId":    targetID,
		"username":  targetUsername,
		"left":      targetID == claims.UserID,
		"updatedAt": time.Now().UTC(),
	})
}

// listConversationMemberships provides a low-cost authenticated membership
// snapshot after SSE disconnects or missed best-effort Redis Pub/Sub events.
// Cursor pagination avoids fetching all chat metadata on large accounts.
func (s *server) listConversationMemberships(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var after int64
	if raw := r.URL.Query().Get("after"); raw != "" {
		value, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || value < 0 {
			httpx.Error(w, http.StatusBadRequest, "invalid after cursor")
			return
		}
		after = value
	}
	limit := 500
	if raw := r.URL.Query().Get("limit"); raw != "" {
		value, err := strconv.Atoi(raw)
		if err != nil || value < 1 || value > 500 {
			httpx.Error(w, http.StatusBadRequest, "invalid limit (1-500)")
			return
		}
		limit = value
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT conversation_id FROM conversation_members
		WHERE user_id=$1 AND conversation_id>$2
		ORDER BY conversation_id ASC LIMIT $3
	`, claims.UserID, after, limit+1)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot reconcile memberships")
		return
	}
	defer rows.Close()
	ids := make([]int64, 0, limit)
	var nextAfter *int64
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot read memberships")
			return
		}
		if len(ids) == limit {
			cursor := ids[len(ids)-1]
			nextAfter = &cursor
			break
		}
		ids = append(ids, id)
	}
	if err := rows.Err(); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot reconcile memberships")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"ids": ids, "nextAfter": nextAfter})
}
