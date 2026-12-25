package main

import (
	"errors"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// joinEventGroup lets someone who is going to an event join its group chat.
// The audience rule matches the event list and detail in the feed service.
func (s *server) joinEventGroup(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allowCommunityWrite(w, r, "join", claims.UserID, 30, time.Minute) {
		return
	}
	eventID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot join group")
		return
	}
	defer tx.Rollback(ctx)
	var creatorID int64
	var groupID *int64
	var eventStatus, rsvp string
	err = tx.QueryRow(ctx, `SELECT e.creator_id,e.conversation_id,e.status,
 COALESCE((SELECT status FROM social_event_rsvps WHERE event_id=e.id AND user_id=$1),'')
 FROM social_events e WHERE e.id=$2 AND (e.visibility='public' OR e.creator_id=$1
 OR EXISTS(SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=e.conversation_id AND cm.user_id=$1)
 OR EXISTS(SELECT 1 FROM event_invitees i WHERE i.event_id=e.id AND i.user_id=$1))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=e.creator_id) OR (b.blocked_id=$1 AND b.blocker_id=e.creator_id))
 FOR SHARE OF e`, claims.UserID, eventID).Scan(&creatorID, &groupID, &eventStatus, &rsvp)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "event not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot join group")
		return
	}
	if rsvp != "going" || eventStatus != "scheduled" || groupID == nil {
		httpx.Error(w, 409, "event group unavailable")
		return
	}
	// The group lock makes simultaneous joins run one after the other.
	var approval, blocked bool
	err = tx.QueryRow(ctx, `SELECT COALESCE(gs.require_approval,FALSE),EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=c.created_by) OR (b.blocked_id=$2 AND b.blocker_id=c.created_by))
 FROM conversations c LEFT JOIN group_settings gs ON gs.conversation_id=c.id
 WHERE c.id=$1 AND c.type='group' FOR UPDATE OF c`, *groupID, claims.UserID).Scan(&approval, &blocked)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "event group unavailable")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot join group")
		return
	}
	var member, pending, removed bool
	err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2),
 EXISTS(SELECT 1 FROM group_join_requests WHERE conversation_id=$1 AND user_id=$2 AND status='pending'),
 EXISTS(SELECT 1 FROM group_admin_audit WHERE conversation_id=$1 AND target_user_id=$2 AND action='member.removed')`,
		*groupID, claims.UserID).Scan(&member, &pending, &removed)
	if err != nil {
		httpx.Error(w, 503, "cannot join group")
		return
	}
	if member {
		httpx.JSON(w, 200, map[string]any{"conversationId": *groupID, "status": "member"})
		return
	}
	// Older events could be linked by any member, and a creator can lose the role
	// later. Only a current manager of the group may open it to event attendees.
	var managed int
	err = tx.QueryRow(ctx, `SELECT 1 FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 AND role IN ('owner','admin') FOR SHARE`,
		*groupID, creatorID).Scan(&managed)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "event group unavailable")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot join group")
		return
	}
	// Someone an admin removed comes back only through an admin.
	if blocked || removed {
		httpx.Error(w, 403, "cannot join this group")
		return
	}
	if pending {
		httpx.JSON(w, 200, map[string]any{"conversationId": *groupID, "status": "pending"})
		return
	}
	status, action := "member", "member.joined"
	if approval {
		status, action = "pending", "join.requested"
		_, err = tx.Exec(ctx, `INSERT INTO group_join_requests(conversation_id,user_id,status) VALUES($1,$2,'pending')
 ON CONFLICT(conversation_id,user_id) DO UPDATE SET
 status='pending',created_at=NOW(),invite_id=NULL,reviewed_by=NULL,reviewed_at=NULL`, *groupID, claims.UserID)
	} else {
		_, err = tx.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')`, *groupID, claims.UserID)
	}
	if err != nil ||
		writeGroupAudit(ctx, tx, *groupID, claims.UserID, action, &claims.UserID, map[string]any{"eventId": eventID}) != nil ||
		tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot join group")
		return
	}
	if status == "member" {
		s.publishConversationEvent(ctx, s.memberIDs(ctx, *groupID), realtimeEvent{Type: "conversation.updated", ConversationID: *groupID})
	}
	httpx.JSON(w, 200, map[string]any{"conversationId": *groupID, "status": status})
}
