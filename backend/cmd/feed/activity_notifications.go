package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// Notification targets are checked again for the recipient, even when the
// initiating mutation was authorized for the actor.
const activityVisibilitySQL = `NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
    (b.blocker_id=$2 AND b.blocked_id=n.actor_id) OR
    (b.blocked_id=$2 AND b.blocker_id=n.actor_id))
    AND (n.comment_id IS NULL OR EXISTS(SELECT 1 FROM comments c WHERE c.id=n.comment_id AND c.moderation_removed_at IS NULL))
    AND ((n.post_id IS NOT NULL AND EXISTS (SELECT 1 FROM posts p
      WHERE p.id=n.post_id AND ` + feedAccessSQL + `))
      OR (n.conversation_id IS NOT NULL AND EXISTS (
        SELECT 1 FROM conversation_members cm
        JOIN group_activities a ON a.conversation_id=cm.conversation_id AND a.id=n.activity_id
        WHERE cm.conversation_id=n.conversation_id AND cm.user_id=$2
          AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
            (b.blocker_id=$2 AND b.blocked_id=a.creator_id) OR
            (b.blocked_id=$2 AND b.blocker_id=a.creator_id)))))`

const followNotificationVisibilitySQL = `NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
    (b.blocker_id=$2 AND b.blocked_id=n.actor_id) OR
    (b.blocked_id=$2 AND b.blocker_id=n.actor_id))`

func insertPostActivity(ctx context.Context, tx pgx.Tx, postID, recipient, actor int64, kind string, eventID int64, commentID *int64) (bool, error) {
	if recipient == actor || recipient <= 0 {
		return false, nil
	}
	var id int64
	err := tx.QueryRow(ctx, `INSERT INTO activity_notifications
        (post_id,user_id,actor_id,kind,event_id,comment_id)
        SELECT p.id,$2,$3,$4,$5,$6 FROM posts p
        WHERE p.id=$1 AND `+feedAccessSQL+`
          AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
            (b.blocker_id=$2 AND b.blocked_id=$3) OR (b.blocker_id=$3 AND b.blocked_id=$2))
        ON CONFLICT(user_id,actor_id,kind,event_id) DO NOTHING RETURNING id`,
		postID, recipient, actor, kind, eventID, commentID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return err == nil, err
}

// Mutations are scoped to the authenticated recipient and only visible targets.
// Bulk read is one statement, so both notification sources share a snapshot.
func (s *server) updateNotificationState(w http.ResponseWriter, r *http.Request, action string, bulk bool) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var id int64
	if !bulk {
		var ok bool
		id, ok = feedID(w, r.PathValue("id"))
		if !ok {
			return
		}
	}
	var change string
	switch action {
	case "read":
		change = "read_at=COALESCE(read_at,NOW())"
	case "unread":
		change = "read_at=NULL"
	case "hide":
		change = "dismissed_at=COALESCE(dismissed_at,NOW())"
	default:
		httpx.Error(w, 400, "invalid notification action")
		return
	}
	// The set clause is an internal allowlist, never supplied by the client.
	query := fmt.Sprintf(`WITH legacy AS (
        UPDATE post_mentions m SET %s FROM posts p
        WHERE m.post_id=p.id AND m.user_id=$2 AND ($1=0 OR m.id=$1)
          AND m.dismissed_at IS NULL AND `+feedAccessSQL+` RETURNING m.id
    ), activity AS (
        UPDATE activity_notifications n SET %s
        WHERE n.user_id=$2 AND ($1=0 OR n.id=$1) AND n.dismissed_at IS NULL
          AND `+activityVisibilitySQL+` RETURNING n.id
    ), follows AS (
        UPDATE user_follow_notifications n SET %s
        WHERE n.user_id=$2 AND ($1=0 OR n.id=$1) AND n.dismissed_at IS NULL
          AND `+followNotificationVisibilitySQL+` RETURNING n.id
    ), safety AS (
        UPDATE safety_alert_recipients r SET %s
        WHERE r.user_id=$2 AND ($1=0 OR r.id=$1) AND r.dismissed_at IS NULL
          AND EXISTS(SELECT 1 FROM visible_safety_alert_recipients v WHERE v.id=r.id) RETURNING r.id
    ), events AS (
        UPDATE social_event_notifications n SET %s
        WHERE n.user_id=$2 AND ($1=0 OR n.id=$1) AND n.dismissed_at IS NULL
          AND `+eventNotificationVisibilitySQL+` RETURNING n.id
    ), travel AS (
        UPDATE travel_notifications n SET %s
        WHERE n.user_id=$2 AND ($1=0 OR n.id=$1) AND n.dismissed_at IS NULL
          AND `+travelNoticeVisibilitySQL+` RETURNING n.id
    ), orders AS (
        UPDATE market_order_notifications n SET %s
        WHERE ($1=0 OR n.id=$1) AND n.dismissed_at IS NULL
          AND `+marketNoticeVisibilitySQL+` RETURNING n.id
    ), moderation AS (
        UPDATE moderation_decisions d SET %s
        WHERE d.author_id=$2 AND ($1=0 OR d.id=$1) AND d.dismissed_at IS NULL RETURNING d.id
    ) SELECT (SELECT count(*) FROM legacy)+(SELECT count(*) FROM activity)+(SELECT count(*) FROM follows)+(SELECT count(*) FROM safety)+(SELECT count(*) FROM moderation)+(SELECT count(*) FROM events)+(SELECT count(*) FROM travel)+(SELECT count(*) FROM orders)`, change, change, change, change, change, change, change, change)
	var count int64
	if err := s.db.QueryRow(r.Context(), query, id, claims.UserID).Scan(&count); err != nil {
		httpx.Error(w, 500, "cannot update notification")
		return
	}
	if !bulk && count == 0 {
		httpx.Error(w, 404, "notification not found")
		return
	}
	s.publishFeedNotificationUpdate(r.Context(), []int64{claims.UserID})
	w.WriteHeader(http.StatusNoContent)
}
