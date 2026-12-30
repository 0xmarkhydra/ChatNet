package main

import (
	"context"
	"errors"
	"log"
	"time"

	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

const eventNotificationVisibilitySQL = `EXISTS (
 SELECT 1 FROM social_events e JOIN social_event_rsvps r ON r.event_id=e.id AND r.user_id=n.user_id
 WHERE e.id=n.event_id AND r.status IN ('going','interested')
 AND (n.kind<>'event_reminder' OR (r.status='going' AND e.status='scheduled' AND e.reminder_version=n.reminder_version))
 AND (e.visibility='public' OR e.creator_id=n.user_id OR EXISTS(SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=e.conversation_id AND cm.user_id=n.user_id) OR EXISTS(SELECT 1 FROM event_invitees i WHERE i.event_id=e.id AND i.user_id=n.user_id))
 AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=n.user_id AND b.blocked_id=e.creator_id) OR (b.blocked_id=n.user_id AND b.blocker_id=e.creator_id)))`

// The parent event is locked by every RSVP, schedule mutation and reminder worker.
func insertEventNotifications(ctx context.Context, tx pgx.Tx, eventID int64, kind string) ([]int64, error) {
	rows, err := tx.Query(ctx, `INSERT INTO social_event_notifications(event_id,user_id,kind,reminder_version)
 SELECT e.id,r.user_id,$2,CASE WHEN $2='event_reminder' THEN e.reminder_version ELSE NULL END
 FROM social_events e JOIN social_event_rsvps r ON r.event_id=e.id WHERE e.id=$1
 AND (($2='event_reminder' AND r.status='going') OR ($2<>'event_reminder' AND r.status IN ('going','interested') AND r.user_id<>e.creator_id))
 AND `+eventRSVPAudienceSQL+`
 AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=r.user_id AND b.blocked_id=e.creator_id) OR (b.blocked_id=r.user_id AND b.blocker_id=e.creator_id))
 ON CONFLICT(event_id,user_id,kind,reminder_version) DO NOTHING RETURNING id`, eventID, kind)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (s *server) dispatchSocialEventReminder(ctx context.Context) (int64, []int64, bool, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return 0, nil, false, err
	}
	defer tx.Rollback(ctx)
	var id int64
	err = tx.QueryRow(ctx, `SELECT e.id FROM social_events e
 WHERE e.status='scheduled' AND e.starts_at>NOW() AND e.starts_at<=NOW()+INTERVAL '1 hour'
 AND EXISTS(SELECT 1 FROM social_event_rsvps r WHERE r.event_id=e.id AND r.status='going'
 AND `+eventRSVPAudienceSQL+`
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=r.user_id AND b.blocked_id=e.creator_id) OR (b.blocked_id=r.user_id AND b.blocker_id=e.creator_id))
 AND NOT EXISTS(SELECT 1 FROM social_event_notifications n WHERE n.event_id=e.id AND n.user_id=r.user_id
 AND n.kind='event_reminder' AND n.reminder_version=e.reminder_version))
 ORDER BY e.starts_at,e.id LIMIT 1 FOR UPDATE OF e SKIP LOCKED`).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, nil, false, nil
	}
	if err != nil {
		return 0, nil, false, err
	}
	ids, err := insertEventNotifications(ctx, tx, id, "event_reminder")
	if err != nil {
		return 0, nil, false, err
	}
	err = tx.Commit(ctx)
	return id, ids, err == nil, err
}

func (s *server) publishEventNotifications(ctx context.Context, eventID int64, kind string, ids []int64) {
	if len(ids) == 0 {
		return
	}
	// Recheck current RSVP, blocks, cancellation and revision before delivery.
	rows, err := s.db.Query(ctx, `SELECT n.user_id FROM social_event_notifications n WHERE n.id=ANY($1::bigint[]) AND n.event_id=$2 AND n.kind=$3 AND n.dismissed_at IS NULL AND `+eventNotificationVisibilitySQL, ids, eventID, kind)
	if err != nil {
		log.Printf("event notification recipients: %T", err)
		return
	}
	var recipients []int64
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			return
		}
		recipients = append(recipients, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(recipients) == 0 {
		return
	}
	s.publishFeedNotificationUpdate(ctx, recipients)
	if s.push == nil || !s.push.Configured() {
		return
	}
	pushCtx, cancel := context.WithTimeout(ctx, 8*time.Second)
	defer cancel()
	// Durable inbox is committed before best-effort push, as with group reminders.
	if err = s.push.SendForUsers(pushCtx, s.db, recipients, onesignalx.PostActivity, onesignalx.Notification{
		Title: "ChatNet", MessageKey: kind, Data: map[string]any{"type": kind, "eventId": eventID},
	}); err != nil {
		log.Printf("event notification push: %T", err)
	}
}

func (s *server) runSocialEventReminders(ctx context.Context) {
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
	for {
		for range 32 {
			job, cancel := context.WithTimeout(ctx, 5*time.Second)
			id, ids, processed, err := s.dispatchSocialEventReminder(job)
			cancel()
			if err != nil {
				if ctx.Err() == nil {
					log.Printf("event reminder: %T", err)
				}
				break
			}
			if !processed {
				break
			}
			s.publishEventNotifications(ctx, id, "event_reminder", ids)
		}
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
	}
}
