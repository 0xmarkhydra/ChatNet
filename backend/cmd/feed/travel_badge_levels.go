package main

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// travelCompanions counts distinct people who accepted a shared trip that has started.
func travelCompanions(ctx context.Context, tx pgx.Tx, userID int64) (int, error) {
	var count int
	err := tx.QueryRow(ctx, `SELECT count(DISTINCT CASE WHEN m.user_id=$1 THEN m.member_id ELSE m.user_id END)
 FROM travel_trip_members m JOIN travel_trips t ON t.user_id=m.user_id AND t.id=m.trip_id
 WHERE (m.user_id=$1 OR m.member_id=$1) AND m.accepted AND t.shared
 AND t.start_date <= (NOW() AT TIME ZONE 'UTC')::date`, userID).Scan(&count)
	return count, err
}
