package main

import (
	"context"
	"log"
	"time"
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
	rows, err := tx.Query(ctx, `
		UPDATE call_sessions
		SET status='cancelled',ended_at=NOW()
		WHERE status='ringing' AND created_at < $1
		RETURNING id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at`, cutoff)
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
	for _, call := range calls {
		if _, err := tx.Exec(ctx, `
			UPDATE call_participants SET left_at=COALESCE(left_at,NOW()) WHERE call_id=$1`, call.ID); err != nil {
			log.Printf("expire ringing participants failed call=%s: %v", call.ID, err)
			return
		}
		if _, err := tx.Exec(ctx, `
			INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
			VALUES('call_finished',$1,$2,$3,$3)
			ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, call.CreatedBy); err != nil {
			log.Printf("enqueue expired call cleanup failed call=%s: %v", call.ID, err)
			return
		}
	}
	if err := tx.Commit(ctx); err != nil {
		log.Printf("expire ringing calls commit failed: %v", err)
		return
	}
	for _, call := range calls {
		s.afterCallFinished(ctx, call)
	}
}
