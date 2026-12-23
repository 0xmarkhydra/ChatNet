package main

import (
	"context"
	"errors"
	"fmt"
	"log"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

func (s *server) cancelGroupReminder(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	roomID, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	activityID, ok := parseID(w, r.PathValue("activityId"))
	if !ok {
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 500, "cannot cancel reminder")
		return
	}
	defer tx.Rollback(ctx)
	role, _, err := groupGovernanceTx(ctx, tx, roomID, claims.UserID, true)
	if err != nil {
		httpx.Error(w, 403, "not a group member")
		return
	}
	var creatorID int64
	var scheduledAt time.Time
	var cancelled bool
	err = tx.QueryRow(ctx, `SELECT COALESCE(creator_id,0),scheduled_at,reminder_cancelled_at IS NOT NULL
 FROM group_activities a WHERE id=$1 AND conversation_id=$2 AND kind='reminder'
 AND scheduled_at IS NOT NULL AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$3 AND b.blocked_id=a.creator_id) OR (b.blocked_id=$3 AND b.blocker_id=a.creator_id))
 FOR UPDATE`, activityID, roomID, claims.UserID).Scan(&creatorID, &scheduledAt, &cancelled)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "reminder not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot cancel reminder")
		return
	}
	if creatorID != claims.UserID && role != "owner" && role != "admin" {
		httpx.Error(w, 403, "reminder creator or admin required")
		return
	}
	if cancelled {
		httpx.JSON(w, 200, map[string]any{"activityId": activityID, "cancelled": true})
		return
	}
	tag, err := tx.Exec(ctx, `UPDATE group_activities SET reminder_cancelled_at=NOW(),pinned_at=NULL,pinned_by=NULL
 WHERE id=$1 AND scheduled_at>NOW()`, activityID)
	if err != nil {
		httpx.Error(w, 500, "cannot cancel reminder")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 409, "reminder already due")
		return
	}
	if _, err = tx.Exec(ctx, `UPDATE activity_notifications SET dismissed_at=COALESCE(dismissed_at,NOW())
 WHERE activity_id=$1`, activityID); err != nil {
		httpx.Error(w, 500, "cannot cancel reminder")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 500, "cannot cancel reminder")
		return
	}
	s.publishConversationEvent(ctx, s.memberIDs(ctx, roomID), realtimeEvent{Type: "group.activity", ConversationID: roomID})
	httpx.JSON(w, 200, map[string]any{"activityId": activityID, "cancelled": true})
}

func (s *server) runGroupReminders(ctx context.Context) {
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
			for range 32 {
				jobCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
				processed, err := s.processGroupReminder(jobCtx)
				cancel()
				if err != nil {
					log.Printf("cannot process group reminder: %T", err)
					break
				}
				if !processed {
					break
				}
			}
		}
	}
}

// Parent is locked first, just like other group mutations. The due notification
// and the dispatch marker commit together; a rollback leaves the reminder pending.
func (s *server) dispatchGroupReminder(ctx context.Context) (roomID, activityID, creatorID int64, recipients []int64, processed bool, err error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return
	}
	defer tx.Rollback(ctx)
	err = tx.QueryRow(ctx, `SELECT c.id FROM conversations c WHERE c.type='group' AND EXISTS (
 SELECT 1 FROM group_activities a WHERE a.conversation_id=c.id AND a.kind='reminder'
 AND a.reminder_notified_at IS NULL AND a.reminder_cancelled_at IS NULL
 AND a.scheduled_at-make_interval(mins=>a.remind_before_minutes)<=NOW())
 ORDER BY c.id LIMIT 1 FOR UPDATE OF c SKIP LOCKED`).Scan(&roomID)
	if errors.Is(err, pgx.ErrNoRows) {
		err = nil
		return
	}
	if err != nil {
		return
	}
	err = tx.QueryRow(ctx, `SELECT id,COALESCE(creator_id,0) FROM group_activities WHERE conversation_id=$1 AND kind='reminder'
 AND reminder_notified_at IS NULL AND reminder_cancelled_at IS NULL
 AND scheduled_at-make_interval(mins=>remind_before_minutes)<=NOW()
 ORDER BY scheduled_at-make_interval(mins=>remind_before_minutes),id LIMIT 1 FOR UPDATE`, roomID).Scan(&activityID, &creatorID)
	if errors.Is(err, pgx.ErrNoRows) {
		err = nil
		return
	}
	if err != nil {
		return
	}
	if creatorID != 0 {
		// A negative event ID distinguishes the due reminder from the original
		// creation notification without changing the existing notification contract.
		rows, qerr := tx.Query(ctx, `INSERT INTO activity_notifications(user_id,actor_id,kind,conversation_id,activity_id,event_id)
  SELECT cm.user_id,$3::bigint,'group_activity',$1::bigint,$2::bigint,-$2::bigint FROM conversation_members cm
  WHERE cm.conversation_id=$1 AND cm.user_id<>$3
  AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
   (b.blocker_id=cm.user_id AND b.blocked_id=$3) OR (b.blocker_id=$3 AND b.blocked_id=cm.user_id))
  ON CONFLICT(user_id,actor_id,kind,event_id) DO NOTHING RETURNING user_id`, roomID, activityID, creatorID)
		if qerr != nil {
			err = qerr
			return
		}
		for rows.Next() {
			var uid int64
			if err = rows.Scan(&uid); err != nil {
				rows.Close()
				return
			}
			recipients = append(recipients, uid)
		}
		err = rows.Err()
		rows.Close()
		if err != nil {
			return
		}
		// The existing inbox disallows self-notifications. The creator is still
		// eligible for a push when they remain a member and have not muted the room.
		recipients = append(recipients, creatorID)
	}
	if _, err = tx.Exec(ctx, `UPDATE group_activities SET reminder_notified_at=NOW() WHERE id=$1`, activityID); err != nil {
		return
	}
	err = tx.Commit(ctx)
	processed = err == nil
	return
}

func (s *server) processGroupReminder(ctx context.Context) (bool, error) {
	room, activity, creator, recipients, processed, err := s.dispatchGroupReminder(ctx)
	if err != nil || !processed || len(recipients) == 0 {
		return processed, err
	}
	// Recheck blocks and current membership before realtime/push delivery.
	visible, err := s.visibleRecipients(ctx, creator, recipients)
	if err != nil {
		return true, err
	}
	candidates := s.groupPushRecipients(ctx, room, 0, creator, visible, "")
	s.publishConversationEvent(ctx, candidates, realtimeEvent{Type: "feed.notification.updated"})
	if s.push != nil {
		s.sendPushAsync(candidates, onesignalx.Notification{Title: "ChatNet", Body: "Đến giờ nhắc hẹn trong nhóm.", URL: fmt.Sprintf("https://chat.codelocal.cloud/?tab=chat&conversation=%d", room), Data: map[string]any{"type": "group.activity", "conversationId": room, "activityId": activity, "reminder": true}})
	}
	return true, nil
}
