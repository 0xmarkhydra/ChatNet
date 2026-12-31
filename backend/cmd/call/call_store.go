package main

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
)

// A direct call must never be created or resumed across a blocked pair.
func (s *server) blockedPair(ctx context.Context, a, b int64) (bool, error) {
	var blocked bool
	err := s.db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM user_blocks ub WHERE
        (ub.blocker_id=$1 AND ub.blocked_id=$2) OR (ub.blocker_id=$2 AND ub.blocked_id=$1))`, a, b).Scan(&blocked)
	return blocked, err
}

func (s *server) authorizedActiveCall(ctx context.Context, callID string, userID int64) (callSession, membership, error) {
	call, member, err := s.authorizedCall(ctx, callID, userID)
	if err != nil {
		return call, member, err
	}
	if call.Status != "ringing" && call.Status != "active" {
		return call, member, errors.New("call is inactive")
	}
	joined, err := s.joinedCallParticipant(ctx, call.ID, userID)
	if err != nil || !joined {
		return call, member, errors.New("participant has not joined or already left")
	}
	return call, member, nil
}

func (s *server) joinedCallParticipant(ctx context.Context, callID string, userID int64) (bool, error) {
	var joined bool
	err := s.db.QueryRow(ctx, `SELECT EXISTS (
		SELECT 1 FROM call_participants p
		JOIN call_sessions cs ON cs.id=p.call_id
		JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=p.user_id
		WHERE p.call_id=$1 AND p.user_id=$2 AND p.joined_at IS NOT NULL
		AND p.left_at IS NULL AND p.declined_at IS NULL
	)`, callID, userID).Scan(&joined)
	return joined, err
}

// Only joined participants may receive a wrapped E2EE media key.
func (s *server) joinedCallUserIDs(ctx context.Context, callID string) ([]int64, error) {
	rows, err := s.db.Query(ctx, `SELECT p.user_id FROM call_participants p
		JOIN call_sessions cs ON cs.id=p.call_id
		JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=p.user_id
		WHERE p.call_id=$1 AND p.joined_at IS NOT NULL AND p.left_at IS NULL
		AND p.declined_at IS NULL ORDER BY p.user_id`, callID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		ids = append(ids, id)
	}
	return ids, rows.Err()
}

func (s *server) authorizedCall(ctx context.Context, callID string, userID int64) (callSession, membership, error) {
	if !validOpaqueID(callID, "call_") {
		return callSession{}, membership{}, pgx.ErrNoRows
	}
	call, err := s.loadCall(ctx, callID)
	if err != nil {
		return callSession{}, membership{}, err
	}
	member, err := s.membership(ctx, call.ConversationID, userID)
	if err != nil {
		return callSession{}, membership{}, err
	}
	return call, member, nil
}

func (s *server) loadCall(ctx context.Context, callID string) (callSession, error) {
	var call callSession
	err := s.db.QueryRow(ctx, `
		SELECT id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at
		FROM call_sessions WHERE id=$1`, callID,
	).Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
		&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt)
	return call, err
}

func (s *server) membership(ctx context.Context, conversationID, userID int64) (membership, error) {
	var member membership
	err := s.db.QueryRow(ctx, `
		SELECT c.type,cm.role FROM conversation_members cm
		JOIN conversations c ON c.id=cm.conversation_id
		WHERE cm.conversation_id=$1 AND cm.user_id=$2
          AND (c.type <> 'direct' OR NOT EXISTS(
            SELECT 1 FROM conversation_members other JOIN user_blocks b ON
              (b.blocker_id=$2 AND b.blocked_id=other.user_id) OR
              (b.blocked_id=$2 AND b.blocker_id=other.user_id)
            WHERE other.conversation_id=c.id AND other.user_id<>$2))`, conversationID, userID,
	).Scan(&member.ConversationType, &member.Role)
	return member, err
}

func (s *server) conversationMembers(ctx context.Context, conversationID int64) ([]participant, error) {
	rows, err := s.db.Query(ctx, `SELECT user_id,role,joined_at FROM conversation_members WHERE conversation_id=$1 ORDER BY user_id`, conversationID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := []participant{}
	for rows.Next() {
		var item participant
		var joined time.Time
		if err := rows.Scan(&item.UserID, &item.Role, &joined); err != nil {
			return nil, err
		}
		items = append(items, item)
	}
	return items, rows.Err()
}

// Check both block directions for the captured invitation candidates in one snapshot.
func (s *server) blockedCallMembers(ctx context.Context, actor int64, candidates []int64) (map[int64]struct{}, error) {
	if len(candidates) == 0 {
		return nil, nil
	}
	rows, err := s.db.Query(ctx, `
		SELECT blocked_id FROM user_blocks WHERE blocker_id=$1 AND blocked_id=ANY($2::bigint[])
		UNION ALL
		SELECT blocker_id FROM user_blocks WHERE blocked_id=$1 AND blocker_id=ANY($2::bigint[])`,
		actor, candidates)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	blocked := make(map[int64]struct{})
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		blocked[id] = struct{}{}
	}
	return blocked, rows.Err()
}

func (s *server) callParticipantRole(ctx context.Context, callID string, userID int64) (string, bool, error) {
	var role string
	var declinedAt *time.Time
	err := s.db.QueryRow(ctx, `SELECT role,declined_at FROM call_participants WHERE call_id=$1 AND user_id=$2`, callID, userID).Scan(&role, &declinedAt)
	return role, declinedAt != nil, err
}

func (s *server) callUserIDs(ctx context.Context, callID string) []int64 {
	rows, err := s.db.Query(ctx, `SELECT user_id FROM call_participants WHERE call_id=$1 ORDER BY user_id`, callID)
	if err != nil {
		return nil
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var id int64
		if rows.Scan(&id) == nil {
			ids = append(ids, id)
		}
	}
	return ids
}
