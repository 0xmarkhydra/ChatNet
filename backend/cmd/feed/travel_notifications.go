package main

import (
	"context"
	"log"
	"time"

	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

const travelNoticeVisibilitySQL = `(
 (n.kind='travel_invite' AND EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=n.trip_owner_id AND m.trip_id=n.trip_id AND m.member_id=n.user_id))
 OR (n.kind='travel_accepted' AND EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=n.trip_owner_id AND m.trip_id=n.trip_id AND m.member_id=n.actor_id AND m.accepted))
 OR (n.kind='travel_stage_changed'
 AND (n.user_id=n.trip_owner_id OR EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=n.trip_owner_id AND m.trip_id=n.trip_id AND m.member_id=n.user_id AND m.accepted))
 AND (n.actor_id=n.trip_owner_id OR EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=n.trip_owner_id AND m.trip_id=n.trip_id AND m.member_id=n.actor_id AND m.accepted)))
 ) AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=n.user_id AND b.blocked_id IN(n.actor_id,n.trip_owner_id)) OR
 (b.blocked_id=n.user_id AND b.blocker_id IN(n.actor_id,n.trip_owner_id)) OR
 (b.blocker_id=n.actor_id AND b.blocked_id=n.trip_owner_id) OR (b.blocked_id=n.actor_id AND b.blocker_id=n.trip_owner_id))`

// Called only on an actual membership transition, inside the same transaction.
func insertTravelMemberNotice(ctx context.Context, tx pgx.Tx, owner int64, trip string, user, actor int64, kind string) (int64, error) {
	var id int64
	err := tx.QueryRow(ctx, `INSERT INTO travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind)
 VALUES($1,$2::uuid,$3,$4,$5)
 ON CONFLICT(trip_owner_id,trip_id,user_id,actor_id,kind) WHERE kind IN ('travel_invite','travel_accepted')
 DO UPDATE SET created_at=NOW(),read_at=NULL,dismissed_at=NULL RETURNING id`, owner, trip, user, actor, kind).Scan(&id)
	return id, err
}

// The caller holds the per-trip advisory lock used by every stage mutation.
// Only new notices are returned for push; another edit within the window is merged.
func insertTravelStageNotices(ctx context.Context, tx pgx.Tx, owner int64, trip string, actor int64, changedDays map[string]bool) ([]int64, error) {
	if len(changedDays) == 0 {
		return nil, nil
	}
	const recipients = `WITH recipients AS MATERIALIZED (
 SELECT r.uid FROM (SELECT $1::bigint AS uid UNION SELECT member_id FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND accepted) r
 WHERE r.uid<>$3 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=r.uid AND b.blocked_id IN($3,$1)) OR (b.blocked_id=r.uid AND b.blocker_id IN($3,$1))
 OR (b.blocker_id=$3 AND b.blocked_id=$1) OR (b.blocked_id=$3 AND b.blocker_id=$1))
 )`
	const insert = `
 INSERT INTO travel_notifications(trip_owner_id,trip_id,user_id,actor_id,kind,stage_day)
 SELECT $1,$2::uuid,r.uid,$3,'travel_stage_changed',d.day FROM recipients r CROSS JOIN dates d
 WHERE NOT EXISTS(SELECT 1 FROM travel_notifications n WHERE n.trip_owner_id=$1 AND n.trip_id=$2::uuid
 AND n.user_id=r.uid AND n.actor_id=$3 AND n.kind='travel_stage_changed' AND n.stage_day=d.day AND n.created_at>NOW()-INTERVAL '10 minutes')
 RETURNING id`
	var dateArg any
	query := recipients + `, dates AS (SELECT day::date FROM unnest($4::text[]) AS v(day))` + insert
	if len(changedDays) == 1 {
		query = recipients + `, dates AS (SELECT $4::date AS day)` + insert
		for day := range changedDays {
			dateArg = day
		}
	} else {
		days := make([]string, 0, len(changedDays))
		for day := range changedDays {
			days = append(days, day)
		}
		dateArg = days
	}
	rows, err := tx.Query(ctx, query, owner, trip, actor, dateArg)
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

func (s *server) publishTravelNotices(ctx context.Context, ids []int64) {
	if len(ids) == 0 {
		return
	}
	// The inbox is durable; realtime and provider notifications are best effort.
	// The recheck occurs after commit and immediately before delivery.
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), 8*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT n.user_id,n.trip_owner_id,n.trip_id::text,n.kind,COALESCE(n.stage_day::text,''),u.display_name
 FROM travel_notifications n JOIN users u ON u.id=n.actor_id WHERE n.id=ANY($1::bigint[]) AND n.dismissed_at IS NULL AND `+travelNoticeVisibilitySQL, ids)
	if err != nil {
		log.Printf("travel notice recipients: %T", err)
		return
	}
	type pushKey struct {
		owner                 int64
		trip, kind, day, name string
	}
	groups := map[pushKey][]int64{}
	seen := map[int64]bool{}
	var users []int64
	for rows.Next() {
		var user int64
		var key pushKey
		if err = rows.Scan(&user, &key.owner, &key.trip, &key.kind, &key.day, &key.name); err != nil {
			rows.Close()
			return
		}
		groups[key] = append(groups[key], user)
		if !seen[user] {
			seen[user] = true
			users = append(users, user)
		}
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return
	}
	s.publishFeedNotificationUpdate(ctx, users)
	if s.push == nil || !s.push.Configured() {
		return
	}
	for key, recipients := range groups {
		args := []string{key.name}
		if key.kind == "travel_stage_changed" {
			args = append(args, key.day)
		}
		err = s.push.SendForUsers(ctx, s.db, recipients, onesignalx.TravelActivity, onesignalx.Notification{Title: "ChatNet", MessageKey: key.kind, Args: args, Data: map[string]any{"type": key.kind, "tripId": key.trip, "tripOwnerId": key.owner, "stageDay": key.day}})
		if err != nil {
			log.Printf("travel notice push: %T", err)
		}
	}
}
