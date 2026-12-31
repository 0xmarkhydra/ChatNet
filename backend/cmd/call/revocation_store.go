package main

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// revocationStore keeps the call_revocations queue and the call rows a job
// acts on. The worker in revocations.go owns the retry and window policy; this
// type only reads and writes rows.
type revocationStore interface {
	queueStats(ctx context.Context) (depth int, oldest time.Time, err error)
	claim(ctx context.Context, limit int) ([]callRevocation, error)
	complete(ctx context.Context, job callRevocation) error
	retry(ctx context.Context, job callRevocation, availableAt time.Time, code string) error
	deadLetter(ctx context.Context, job callRevocation, code string) error
	deferUntil(ctx context.Context, job callRevocation, retryAt, windowStartedAt time.Time) error
	enqueueCallFinished(ctx context.Context, call callSession) error
	markLeftAndEnqueue(ctx context.Context, call callSession, userID int64, declined bool) error

	blockedCalls(ctx context.Context, job callRevocation) ([]revocableCall, error)
	removedMemberCalls(ctx context.Context, job callRevocation) ([]callSession, error)
	leftParticipantCall(ctx context.Context, job callRevocation) (callSession, bool, error)
	finishedCall(ctx context.Context, job callRevocation) (callSession, []int64, bool, error)
	markParticipantRevoked(ctx context.Context, callID string, userID int64) (bool, error)
}

func (s *server) revocationStore() revocationStore {
	if s.revocations != nil {
		return s.revocations
	}
	return postgresRevocationStore{db: s.db}
}

type postgresRevocationStore struct {
	db *pgxpool.Pool
}

func (p postgresRevocationStore) queueStats(ctx context.Context) (int, time.Time, error) {
	var depth int
	var oldest time.Time
	err := p.db.QueryRow(ctx, `
		SELECT COUNT(*), COALESCE(MIN(available_at), NOW())
		FROM call_revocations
		WHERE processed_at IS NULL AND dead_lettered_at IS NULL`).Scan(&depth, &oldest)
	return depth, oldest, err
}

func (p postgresRevocationStore) claim(ctx context.Context, limit int) ([]callRevocation, error) {
	rows, err := p.db.Query(ctx, fmt.Sprintf(`
		WITH pending AS (
			SELECT id FROM call_revocations
			WHERE processed_at IS NULL AND available_at <= NOW()
			  AND dead_lettered_at IS NULL
			  AND (locked_until IS NULL OR locked_until <= NOW())
			ORDER BY available_at, id
			LIMIT %d
			FOR UPDATE SKIP LOCKED
		)
		UPDATE call_revocations r
			SET locked_until=NOW()+INTERVAL '10 minutes'
		FROM pending
		WHERE r.id=pending.id
		RETURNING r.id,r.reason,COALESCE(r.conversation_id,0),COALESCE(r.call_id,''),r.actor_user_id,
		          r.target_user_id,r.attempts,r.created_at,r.available_at,
		          r.revocation_window_started_at,r.locked_until`, limit))
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	jobs := make([]callRevocation, 0, limit)
	for rows.Next() {
		var job callRevocation
		if err := rows.Scan(&job.ID, &job.Reason, &job.ConversationID, &job.CallID, &job.ActorUserID,
			&job.TargetUserID, &job.Attempts, &job.CreatedAt, &job.AvailableAt,
			&job.RevocationWindowStartedAt, &job.LockedUntil); err != nil {
			return nil, err
		}
		jobs = append(jobs, job)
	}
	return jobs, rows.Err()
}

// Match the lease returned by claim so an expired worker cannot overwrite a reclaimed job.
func (p postgresRevocationStore) complete(ctx context.Context, job callRevocation) error {
	_, err := p.db.Exec(ctx, `
		UPDATE call_revocations
		SET processed_at=NOW(),locked_until=NULL,last_error=NULL
		WHERE id=$1 AND locked_until=$2 AND processed_at IS NULL AND dead_lettered_at IS NULL`, job.ID, job.LockedUntil)
	return err
}

func (p postgresRevocationStore) retry(ctx context.Context, job callRevocation, availableAt time.Time, code string) error {
	_, err := p.db.Exec(ctx, `
		UPDATE call_revocations
		SET locked_until=NULL,available_at=$2,last_error=$3,attempts=attempts+1,
		    revocation_window_started_at=NULL
		WHERE id=$1 AND locked_until=$4 AND processed_at IS NULL AND dead_lettered_at IS NULL`, job.ID, availableAt, code, job.LockedUntil)
	return err
}

func (p postgresRevocationStore) deadLetter(ctx context.Context, job callRevocation, code string) error {
	_, err := p.db.Exec(ctx, `
		UPDATE call_revocations
		SET locked_until=NULL,last_error=$2,attempts=attempts+1,dead_lettered_at=NOW()
		WHERE id=$1 AND locked_until=$3 AND processed_at IS NULL AND dead_lettered_at IS NULL`, job.ID, code, job.LockedUntil)
	return err
}

func (p postgresRevocationStore) deferUntil(ctx context.Context, job callRevocation, retryAt, windowStartedAt time.Time) error {
	_, err := p.db.Exec(ctx, `
		UPDATE call_revocations
		SET locked_until=NULL,available_at=$2,last_error=NULL,revocation_window_started_at=$3
		WHERE id=$1 AND locked_until=$4 AND processed_at IS NULL AND dead_lettered_at IS NULL`, job.ID, retryAt, windowStartedAt, job.LockedUntil)
	return err
}

func (p postgresRevocationStore) enqueueCallFinished(ctx context.Context, call callSession) error {
	_, err := p.db.Exec(ctx, `
		INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
		VALUES('call_finished',$1,$2,$3,$3)
		ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, call.CreatedBy)
	return err
}

// markLeftAndEnqueue records the leave and queues the token revocation in one
// transaction, so a participant can never leave without a revocation job.
func (p postgresRevocationStore) markLeftAndEnqueue(ctx context.Context, call callSession, userID int64, declined bool) error {
	tx, err := p.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	result, err := tx.Exec(ctx, `
		UPDATE call_participants
		SET left_at=NOW(),
		    declined_at=CASE WHEN $3 THEN COALESCE(declined_at,NOW()) ELSE declined_at END
		WHERE call_id=$1 AND user_id=$2 AND left_at IS NULL`, call.ID, userID, declined)
	if err != nil {
		return err
	}
	if result.RowsAffected() == 0 {
		return tx.Commit(ctx)
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
		VALUES('participant_left',$1,$2,$3,$3)
		ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, userID); err != nil {
		return err
	}
	return tx.Commit(ctx)
}

func (p postgresRevocationStore) blockedCalls(ctx context.Context, job callRevocation) ([]revocableCall, error) {
	rows, err := p.db.Query(ctx, `
		SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,cs.livekit_room,
		       cs.created_at,cs.started_at,cs.ended_at,c.type
		FROM call_sessions cs
		JOIN conversations c ON c.id=cs.conversation_id
		JOIN call_participants blocker ON blocker.call_id=cs.id AND blocker.user_id=$1
		JOIN call_participants blocked ON blocked.call_id=cs.id AND blocked.user_id=$2
		WHERE cs.created_at <= $3 AND (cs.status IN ('ringing','active')
		       OR (cs.status IN ('ended','cancelled') AND cs.ended_at >= $3))`,
		job.ActorUserID, job.TargetUserID, job.CreatedAt)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	calls := make([]revocableCall, 0)
	for rows.Next() {
		var call revocableCall
		if err := rows.Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType,
			&call.Status, &call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt,
			&call.ConversationType); err != nil {
			return nil, err
		}
		calls = append(calls, call)
	}
	return calls, rows.Err()
}

func (p postgresRevocationStore) removedMemberCalls(ctx context.Context, job callRevocation) ([]callSession, error) {
	rows, err := p.db.Query(ctx, `
		SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,cs.livekit_room,
		       cs.created_at,cs.started_at,cs.ended_at
		FROM call_sessions cs
		JOIN call_participants p ON p.call_id=cs.id AND p.user_id=$2
		WHERE cs.conversation_id=$1 AND cs.created_at <= $3 AND (
			cs.status IN ('ringing','active')
			OR (cs.status IN ('ended','cancelled') AND cs.ended_at >= $3)
		)`, job.ConversationID, job.TargetUserID, job.CreatedAt)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	calls := make([]callSession, 0)
	for rows.Next() {
		var call callSession
		if err := rows.Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType,
			&call.Status, &call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt); err != nil {
			return nil, err
		}
		calls = append(calls, call)
	}
	return calls, rows.Err()
}

func (p postgresRevocationStore) leftParticipantCall(ctx context.Context, job callRevocation) (callSession, bool, error) {
	var call callSession
	err := p.db.QueryRow(ctx, `
		SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,cs.livekit_room,
		       cs.created_at,cs.started_at,cs.ended_at
		FROM call_sessions cs
		JOIN call_participants p ON p.call_id=cs.id AND p.user_id=$2 AND p.left_at IS NOT NULL
		WHERE cs.id=$1`, job.CallID, job.TargetUserID).Scan(
		&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
		&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return call, false, nil
	}
	return call, err == nil, err
}

func (p postgresRevocationStore) finishedCall(ctx context.Context, job callRevocation) (callSession, []int64, bool, error) {
	var call callSession
	err := p.db.QueryRow(ctx, `
		SELECT id,conversation_id,created_by,media_type,status,livekit_room,
		       created_at,started_at,ended_at
		FROM call_sessions WHERE id=$1`, job.CallID).Scan(
		&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
		&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return call, nil, false, nil
	}
	if err != nil {
		return call, nil, false, err
	}
	rows, err := p.db.Query(ctx, `SELECT user_id FROM call_participants WHERE call_id=$1 ORDER BY user_id`, call.ID)
	if err != nil {
		return call, nil, false, err
	}
	defer rows.Close()
	users := make([]int64, 0)
	for rows.Next() {
		var userID int64
		if err := rows.Scan(&userID); err != nil {
			return call, nil, false, err
		}
		users = append(users, userID)
	}
	return call, users, true, rows.Err()
}

func (p postgresRevocationStore) markParticipantRevoked(ctx context.Context, callID string, userID int64) (bool, error) {
	tag, err := p.db.Exec(ctx, `
		UPDATE call_participants SET left_at=COALESCE(left_at,NOW())
		WHERE call_id=$1 AND user_id=$2 AND left_at IS NULL`, callID, userID)
	if err != nil {
		return false, err
	}
	return tag.RowsAffected() > 0, nil
}
