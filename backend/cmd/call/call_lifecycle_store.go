package main

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var (
	errCallAlreadyActive      = errors.New("conversation already has an active call")
	errCallInviteFailed       = errors.New("cannot invite call participants")
	errJoinPrivacyCheck       = errors.New("cannot verify call privacy")
	errJoinNotAllowed         = errors.New("not allowed to join this call")
	errJoinBlockedConflict    = errors.New("blocked participants cannot join the same call")
	errJoinFailed             = errors.New("cannot join call")
	errCallCapacityCheck      = errors.New("cannot check call capacity")
	errCallFull               = errors.New("call participant limit reached")
	errCallConsentUnavailable = errors.New("call consent unavailable")
)

// callInvite is one row of call_participants written when a call starts.
type callInvite struct {
	UserID int64
	Role   string
	Joined bool
}

// callLifecycleStore writes the call_sessions and call_participants rows for
// start, join, decline and finish. HTTP status mapping stays in calls.go.
type callLifecycleStore struct {
	db *pgxpool.Pool
}

func (s *server) callLifecycle() callLifecycleStore { return callLifecycleStore{db: s.db} }

func (c callLifecycleStore) create(ctx context.Context, call callSession, invites []callInvite) (callSession, error) {
	tx, err := c.db.Begin(ctx)
	if err != nil {
		return call, err
	}
	defer tx.Rollback(ctx)
	err = tx.QueryRow(ctx, `
		INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room)
		VALUES($1,$2,$3,$4,'ringing',$5)
		ON CONFLICT DO NOTHING
		RETURNING id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at`,
		call.ID, call.ConversationID, call.CreatedBy, call.MediaType, call.RoomName,
	).Scan(
		&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
		&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return call, errCallAlreadyActive
	}
	if err != nil {
		return call, err
	}
	// One statement for every invite keeps large group calls to a single round trip.
	userIDs := make([]int64, 0, len(invites))
	roles := make([]string, 0, len(invites))
	joined := make([]bool, 0, len(invites))
	for _, invite := range invites {
		userIDs = append(userIDs, invite.UserID)
		roles = append(roles, invite.Role)
		joined = append(joined, invite.Joined)
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO call_participants(call_id,user_id,role,joined_at,left_at,declined_at)
		SELECT $1,m.user_id,m.role,CASE WHEN m.joined THEN NOW() END,NULL,NULL
		FROM unnest($2::bigint[],$3::text[],$4::boolean[]) AS m(user_id,role,joined)`,
		call.ID, userIDs, roles, joined); err != nil {
		return call, errCallInviteFailed
	}
	return call, tx.Commit(ctx)
}

// join marks the participant joined under a per-call advisory lock, so two
// blocked users can never be admitted to the same LiveKit room at once and the
// last slot cannot be taken twice, even across service instances. admit runs
// under the lock once every check has passed, before the row is updated.
func (c callLifecycleStore) join(ctx context.Context, callID string, userID int64, admit func(context.Context) error) error {
	tx, err := c.db.Begin(ctx)
	if err != nil {
		return errJoinPrivacyCheck
	}
	defer tx.Rollback(ctx)
	if _, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", callID); err != nil {
		return errJoinPrivacyCheck
	}
	var stillAllowed bool
	err = tx.QueryRow(ctx, `SELECT EXISTS(
		SELECT 1 FROM call_sessions cs
		JOIN conversations c ON c.id=cs.conversation_id
		JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=$2
		WHERE cs.id=$1 AND cs.status IN ('ringing','active')
		  AND (c.type<>'direct' OR NOT EXISTS(
		    SELECT 1 FROM conversation_members other JOIN user_blocks b ON
		      (b.blocker_id=$2 AND b.blocked_id=other.user_id) OR
		      (b.blocked_id=$2 AND b.blocker_id=other.user_id)
		    WHERE other.conversation_id=c.id AND other.user_id<>$2
		  ))
	)`, callID, userID).Scan(&stillAllowed)
	if err != nil {
		return errJoinPrivacyCheck
	}
	if !stillAllowed {
		return errJoinNotAllowed
	}
	var conflict bool
	err = tx.QueryRow(ctx, `SELECT EXISTS(
      SELECT 1 FROM call_participants cp JOIN user_blocks b ON
        (b.blocker_id=$2 AND b.blocked_id=cp.user_id) OR
        (b.blocked_id=$2 AND b.blocker_id=cp.user_id)
      WHERE cp.call_id=$1 AND cp.user_id<>$2 AND cp.joined_at IS NOT NULL
        AND cp.left_at IS NULL AND cp.declined_at IS NULL)`, callID, userID).Scan(&conflict)
	if err != nil {
		return errJoinPrivacyCheck
	}
	if conflict {
		return errJoinBlockedConflict
	}
	// Rejoining an existing active identity does not consume another slot.
	var others int
	err = tx.QueryRow(ctx, `SELECT COUNT(*) FROM call_participants
		WHERE call_id=$1 AND user_id<>$2 AND joined_at IS NOT NULL
		AND left_at IS NULL AND declined_at IS NULL`, callID, userID).Scan(&others)
	if err != nil {
		return errCallCapacityCheck
	}
	if others >= maxCallParticipants {
		return errCallFull
	}
	if admit != nil {
		if err := admit(ctx); err != nil {
			return err
		}
	}
	tag, err := tx.Exec(ctx, `
        UPDATE call_participants SET joined_at=COALESCE(joined_at,NOW()),left_at=NULL
        WHERE call_id=$1 AND user_id=$2 AND declined_at IS NULL`, callID, userID)
	if err != nil || tag.RowsAffected() == 0 || tx.Commit(ctx) != nil {
		return errJoinFailed
	}
	return nil
}

// markActive is best effort: the call already works once the join committed.
func (c callLifecycleStore) markActive(ctx context.Context, callID string) {
	_, _ = c.db.Exec(ctx, `
		UPDATE call_sessions SET status='active',started_at=COALESCE(started_at,NOW())
		WHERE id=$1 AND status='ringing'`, callID)
}

func (c callLifecycleStore) decline(ctx context.Context, callID string, userID int64) error {
	_, err := c.db.Exec(ctx, `
		UPDATE call_participants SET declined_at=COALESCE(declined_at,NOW()),left_at=COALESCE(left_at,NOW())
		WHERE call_id=$1 AND user_id=$2`, callID, userID)
	return err
}

// finish ends the call, closes every participant row and queues the cleanup
// job in one transaction.
// Only the winning active-to-finished transition changes ended_at. A
// concurrent caller observes the persisted result and still ensures cleanup.
func (c callLifecycleStore) finish(ctx context.Context, call *callSession, status string) (bool, error) {
	tx, err := c.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	var persistedStatus string
	var endedAt *time.Time
	changed := true
	err = tx.QueryRow(ctx, `
		UPDATE call_sessions SET status=$2,ended_at=NOW()
		WHERE id=$1 AND status IN ('ringing','active')
		RETURNING status,ended_at`, call.ID, status).Scan(&persistedStatus, &endedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		changed = false
		err = tx.QueryRow(ctx, "SELECT status,ended_at FROM call_sessions WHERE id=$1", call.ID).Scan(&persistedStatus, &endedAt)
	}
	if err != nil {
		return false, err
	}
	if _, err := tx.Exec(ctx, `UPDATE call_participants SET left_at=NOW() WHERE call_id=$1 AND left_at IS NULL`, call.ID); err != nil {
		return false, err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
		VALUES('call_finished',$1,$2,$3,$3)
		ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, call.CreatedBy); err != nil {
		return false, err
	}
	if err := tx.Commit(ctx); err != nil {
		return false, err
	}
	call.Status, call.EndedAt = persistedStatus, endedAt
	return changed, nil
}
