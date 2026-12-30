package main

import (
	"context"
	"fmt"
	"log"
	"time"

	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

const (
	travelScopeJournal   = "journal"
	travelScopeWishes    = "wishes"
	travelScopePrivate   = "private"
	travelScopeTrips     = "trips"
	travelScopeResources = "resources"
	travelScopePosts     = "posts"
)

// Publish only an invalidation, after the authoritative write commits. A
// cancelled HTTP request must not prevent notification of a committed write.
func (s *server) publishTravelUpdate(ctx context.Context, scope string, userIDs ...int64) {
	if s.redis == nil || len(userIDs) == 0 {
		return
	}
	ctx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Second)
	defer cancel()
	payload := fmt.Sprintf(`{"type":"travel.updated","conversationId":0,"travelScope":%q}`, scope)
	_, err := s.redis.Pipelined(ctx, func(pipe redis.Pipeliner) error {
		seen := make(map[int64]bool, len(userIDs))
		for _, id := range userIDs {
			if id <= 0 || seen[id] {
				continue
			}
			seen[id] = true
			if err := redisx.PublishRealtime(ctx, pipe, id, payload); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		log.Printf("travel invalidation publish failed: %v", err)
	}
}

// The trip owner and current, non-blocked members are the only recipients.
// Pending invitees see trip titles, but must not receive stage invalidations.
func travelTripRecipients(ctx context.Context, db interface {
	Query(context.Context, string, ...any) (pgx.Rows, error)
}, owner int64, tripID string, acceptedOnly bool) ([]int64, error) {
	rows, err := db.Query(ctx, `SELECT member_id FROM travel_trip_members m
 WHERE user_id=$1 AND trip_id=$2 AND (NOT $3::boolean OR accepted) AND NOT EXISTS (
 SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=m.member_id)
 OR (b.blocker_id=m.member_id AND b.blocked_id=$1)) LIMIT 50`, owner, tripID, acceptedOnly)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	ids := []int64{owner}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (s *server) publishTravelTripUpdate(ctx context.Context, scope string, owner int64, tripID string, acceptedOnly bool) {
	if s.redis == nil {
		return
	}
	queryCtx, cancel := context.WithTimeout(context.WithoutCancel(ctx), time.Second)
	defer cancel()
	ids, err := travelTripRecipients(queryCtx, s.db, owner, tripID, acceptedOnly)
	if err != nil {
		log.Printf("travel recipient lookup failed: %v", err)
		ids = []int64{owner}
	}
	s.publishTravelUpdate(ctx, scope, ids...)
}

func (s *server) publishTravelStageUpdate(ctx context.Context, owner int64, tripID string) {
	s.publishTravelTripUpdate(ctx, travelScopeResources, owner, tripID, true)
}
