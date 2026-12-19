package main

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const currentCallsSQL = `
	SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,cs.livekit_room,
	       cs.created_at,cs.started_at,cs.ended_at,cp.role,cp.joined_at,
	       c.type,cm.role
	FROM call_sessions cs
	JOIN call_participants cp ON cp.call_id=cs.id AND cp.user_id=$1
	JOIN conversations c ON c.id=cs.conversation_id
	JOIN conversation_members cm ON cm.conversation_id=cs.conversation_id AND cm.user_id=$1
	WHERE cs.status IN ('ringing','active') AND cp.declined_at IS NULL AND cp.left_at IS NULL
      AND (c.type <> 'direct' OR NOT EXISTS(
        SELECT 1 FROM conversation_members other JOIN user_blocks b ON
        (b.blocker_id=$1 AND b.blocked_id=other.user_id) OR
        (b.blocked_id=$1 AND b.blocker_id=other.user_id)
        WHERE other.conversation_id=c.id AND other.user_id<>$1))
	ORDER BY cs.created_at DESC
	LIMIT 20`

func (s *server) currentCalls(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), currentCallsSQL, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load calls")
		return
	}
	defer rows.Close()

	items := []callView{}
	for rows.Next() {
		var call callSession
		var role, conversationType, memberRole string
		var joinedAt *time.Time
		if rows.Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status, &call.RoomName,
			&call.CreatedAt, &call.StartedAt, &call.EndedAt, &role, &joinedAt, &conversationType, &memberRole) != nil {
			continue
		}
		items = append(items, callView{
			callSession: call,
			Role:        role, Joined: joinedAt != nil,
			Incoming:   call.CreatedBy != claims.UserID && joinedAt == nil,
			CanEnd:     conversationType == "direct" || call.CreatedBy == claims.UserID || memberRole == "owner" || memberRole == "admin",
			E2EEReady:  s.redis.Exists(r.Context(), publicKeyRedisKey(call.ID, claims.UserID)).Val() > 0,
			Configured: s.liveKitConfigured(),
		})
	}
	httpx.JSON(w, http.StatusOK, items)
}

// callHistory exposes finished calls only within conversations the user can still access.
func (s *server) callHistory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), `
		SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,
		       cs.created_at,cs.started_at,cs.ended_at,
		       cp.joined_at IS NOT NULL,cp.declined_at IS NOT NULL,c.type='group',
		       (SELECT COUNT(*) FROM call_participants other
		        WHERE other.call_id=cs.id AND other.joined_at IS NOT NULL)
		FROM call_sessions cs
		JOIN call_participants cp ON cp.call_id=cs.id AND cp.user_id=$1
		JOIN conversations c ON c.id=cs.conversation_id
		JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$1
		WHERE cs.status IN ('ended','cancelled')
		  AND (c.type <> 'direct' OR NOT EXISTS (
		    SELECT 1 FROM conversation_members other
		    JOIN user_blocks b ON (b.blocker_id=$1 AND b.blocked_id=other.user_id)
		      OR (b.blocked_id=$1 AND b.blocker_id=other.user_id)
		    WHERE other.conversation_id=c.id AND other.user_id<>$1))
		ORDER BY cs.created_at DESC,cs.id DESC
		LIMIT 100`, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load call history")
		return
	}
	defer rows.Close()
	type historyEntry struct {
		callSession
		Joined           bool  `json:"joined"`
		Declined         bool  `json:"declined"`
		IsGroup          bool  `json:"isGroup"`
		ParticipantCount int64 `json:"participantCount"`
	}
	items := []historyEntry{}
	for rows.Next() {
		var item historyEntry
		if err := rows.Scan(&item.ID, &item.ConversationID, &item.CreatedBy,
			&item.MediaType, &item.Status, &item.CreatedAt, &item.StartedAt, &item.EndedAt,
			&item.Joined, &item.Declined, &item.IsGroup, &item.ParticipantCount); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot load call history")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load call history")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) getCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil || member.Role == "" {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	httpx.JSON(w, http.StatusOK, call)
}

func (s *server) listParticipants(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, _, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT user_id,role,invited_at,joined_at,left_at,declined_at
		FROM call_participants WHERE call_id=$1 ORDER BY invited_at,user_id`, call.ID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load call participants")
		return
	}
	defer rows.Close()
	items := []participant{}
	for rows.Next() {
		var item participant
		if rows.Scan(&item.UserID, &item.Role, &item.InvitedAt, &item.JoinedAt, &item.LeftAt, &item.DeclinedAt) == nil {
			items = append(items, item)
		}
	}
	httpx.JSON(w, http.StatusOK, items)
}
