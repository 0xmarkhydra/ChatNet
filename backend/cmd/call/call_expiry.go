package main

import (
	"context"
	"encoding/json"
	"log"
	"time"

	"chatnet/internal/authx"
)

func (s *server) reapExpiredCalls(ctx context.Context) {
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			s.expireRingingCalls(ctx)
		}
	}
}

func (s *server) expireRingingCalls(ctx context.Context) {
	cutoff := time.Now().Add(-ringTimeout)
	tx, err := s.db.Begin(ctx)
	if err != nil {
		log.Printf("expire ringing calls transaction failed: %v", err)
		return
	}
	defer tx.Rollback(ctx)
	// The three writes share one transaction and the same set of expired calls.
	rows, err := tx.Query(ctx, `
		WITH expired AS (
			UPDATE call_sessions SET status='cancelled',ended_at=NOW()
			WHERE status='ringing' AND created_at < $1
			RETURNING id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at
		), closed_participants AS (
			UPDATE call_participants p SET left_at=COALESCE(p.left_at,NOW())
			FROM expired e WHERE p.call_id=e.id RETURNING p.call_id
		), queued_cleanup AS (
			INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
			SELECT 'call_finished',conversation_id,id,created_by,created_by FROM expired ON CONFLICT DO NOTHING
			RETURNING call_id
		)
		SELECT id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at FROM expired`, cutoff)
	if err != nil {
		log.Printf("expire ringing calls failed: %v", err)
		return
	}
	calls := []callSession{}
	for rows.Next() {
		var call callSession
		if err := rows.Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
			&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt); err != nil {
			rows.Close()
			log.Printf("expire ringing calls scan failed: %v", err)
			return
		}
		calls = append(calls, call)
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		log.Printf("expire ringing calls rows failed: %v", err)
		return
	}
	rows.Close()
	const batchSize = 256
	ids := make([]string, len(calls))
	for i, call := range calls {
		ids[i] = call.ID
	}
	if err := tx.Commit(ctx); err != nil {
		log.Printf("expire ringing calls commit failed: %v", err)
		return
	}
	// Publish the same post-commit events, with bounded recipient reads and Redis batches.
	if len(calls) == 0 || s.redis == nil {
		return
	}
	pipe := s.redis.Pipeline()
	queued := 0
	for start := 0; start < len(ids); start += batchSize {
		end := min(start+batchSize, len(ids))
		type recipient struct {
			position int64
			userID   int64
		}
		users := make([]recipient, 0, 2*(end-start))
		rows, err := s.db.Query(ctx, `SELECT expired.position,p.user_id
			FROM unnest($1::varchar[]) WITH ORDINALITY AS expired(call_id,position)
			JOIN call_participants p ON p.call_id=expired.call_id ORDER BY expired.position,p.user_id`, ids[start:end])
		if err == nil {
			for rows.Next() {
				var user recipient
				if err = rows.Scan(&user.position, &user.userID); err != nil {
					break
				}
				users = append(users, user)
			}
			rows.Close()
			if err == nil {
				err = rows.Err()
			}
		}
		if err != nil {
			// No events from this batch have been sent; retain the existing per-call fallback.
			if queued > 0 {
				_, _ = pipe.Exec(ctx)
				queued = 0
			}
			for _, call := range calls[start:end] {
				s.afterCallFinished(ctx, call)
			}
			continue
		}
		var previous int64
		var raw []byte
		for _, user := range users {
			if user.position != previous {
				call := &calls[start+int(user.position)-1]
				raw, _ = json.Marshal(callEvent{Type: "call.ended", ConversationID: call.ConversationID, CallID: call.ID, Call: call})
				previous = user.position
			}
			pipe.Publish(ctx, authx.UserChannel(user.userID), raw)
			queued++
			if queued == batchSize {
				_, _ = pipe.Exec(ctx)
				queued = 0
			}
		}
	}
	if queued > 0 {
		_, _ = pipe.Exec(ctx)
	}
}
