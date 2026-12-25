package main

import (
	"context"
	"encoding/json"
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

// groupInvitationEligibility locks accepted friendships until the membership
// transaction commits so an invite cannot race with an unfriend.
func groupInvitationEligibility(ctx context.Context, tx pgx.Tx, actorID int64, candidateIDs []int64) (map[int64]bool, error) {
	allowed := make(map[int64]bool, len(candidateIDs))
	if len(candidateIDs) == 0 {
		return allowed, nil
	}
	rows, err := tx.Query(ctx, `
		SELECT candidate.user_id,NOT EXISTS (
			SELECT 1 FROM user_blocks b
			WHERE (b.blocker_id=$1 AND b.blocked_id=candidate.user_id)
			   OR (b.blocked_id=$1 AND b.blocker_id=candidate.user_id)
		)
		FROM unnest($2::bigint[]) candidate(user_id)
		JOIN friend_connections f ON f.user_low=LEAST($1::bigint,candidate.user_id)
		  AND f.user_high=GREATEST($1::bigint,candidate.user_id) AND f.status='accepted'
		WHERE candidate.user_id<>$1
		ORDER BY f.user_low,f.user_high FOR SHARE OF f`, actorID, candidateIDs)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id int64
		var ok bool
		if err := rows.Scan(&id, &ok); err != nil {
			return nil, err
		}
		allowed[id] = ok
	}
	return allowed, rows.Err()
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
	names := make([]string, 0, len(body.Usernames))
	for _, raw := range body.Usernames {
		username := strings.ToLower(strings.TrimSpace(strings.TrimPrefix(raw, "@")))
		if username == "" || seen[username] {
			continue
		}
		seen[username] = true
		names = append(names, username)
	}
	ids := s.lookupGroupUserIDs(r.Context(), names)
	candidateIDs := make([]int64, 0, len(names))
	for _, username := range names {
		id, ok := ids[username]
		if !ok {
			missing = append(missing, username)
			continue
		}
		candidates = append(candidates, candidate{id: id, username: username})
		candidateIDs = append(candidateIDs, id)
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
	allowed, err := groupInvitationEligibility(r.Context(), tx, claims.UserID, candidateIDs)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot verify friendship")
		return
	}
	for _, candidate := range candidates {
		if !allowed[candidate.id] {
			httpx.Error(w, http.StatusForbidden, "chỉ có thể thêm bạn bè đã kết bạn vào nhóm: @"+candidate.username)
			return
		}
	}
	rows, err := tx.Query(r.Context(), `
		INSERT INTO conversation_members(conversation_id,user_id,role)
		SELECT $1,member.user_id,'member' FROM unnest($2::bigint[]) WITH ORDINALITY AS member(user_id,position)
		ORDER BY member.position ON CONFLICT(conversation_id,user_id) DO NOTHING RETURNING user_id`, conversationID, candidateIDs)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot add group member")
		return
	}
	added := make(map[int64]bool, len(candidateIDs))
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			httpx.Error(w, http.StatusInternalServerError, "cannot add group member")
			return
		}
		added[id] = true
	}
	rows.Close()
	if rows.Err() != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot add group member")
		return
	}
	addedIDs := []int64{}
	for _, id := range candidateIDs {
		if added[id] {
			addedIDs = append(addedIDs, id)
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

	var memberIDs []int64
	var groupName string
	if err := s.db.QueryRow(r.Context(), `
		SELECT COALESCE(array_agg(cm.user_id) FILTER (WHERE cm.user_id IS NOT NULL),ARRAY[]::bigint[]),COALESCE(c.name,'ChatNet')
		FROM conversations c LEFT JOIN conversation_members cm ON cm.conversation_id=c.id
		WHERE c.id=$1 GROUP BY c.id`, conversationID).Scan(&memberIDs, &groupName); err != nil {
		// Preserve the original independent reads on a transient combined-query failure.
		memberIDs = s.memberIDs(r.Context(), conversationID)
		groupName = ""
		if len(addedIDs) > 0 {
			_ = s.db.QueryRow(r.Context(), `SELECT COALESCE(name,'ChatNet') FROM conversations WHERE id=$1`, conversationID).Scan(&groupName)
		}
	}
	s.publishConversationEvent(r.Context(), memberIDs, realtimeEvent{
		Type:           "conversation.updated",
		ConversationID: conversationID,
	})

	if len(addedIDs) > 0 {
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
