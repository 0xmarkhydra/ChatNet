package main

import (
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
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
	configured := s.liveKitConfigured()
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
			Configured: configured,
		})
	}
	rows.Close()
	// Read the same readiness keys after releasing the database connection.
	// Keep the one-call path direct and preserve false on Redis read errors.
	if len(items) == 1 {
		items[0].E2EEReady = s.redis.Exists(r.Context(), publicKeyRedisKey(items[0].ID, claims.UserID)).Val() > 0
	} else if len(items) > 1 {
		pipe := s.redis.Pipeline()
		commands := make([]*redis.IntCmd, len(items))
		for i := range items {
			commands[i] = pipe.Exists(r.Context(), publicKeyRedisKey(items[i].ID, claims.UserID))
		}
		_, _ = pipe.Exec(r.Context())
		for i, command := range commands {
			items[i].E2EEReady = command.Val() > 0
		}
	}
	httpx.JSON(w, http.StatusOK, items)
}

// callHistory exposes finished calls only within conversations the user can still access.
func (s *server) callHistory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	params := r.URL.Query()
	modern := params.Has("conversationId") || params.Has("missed") || params.Has("limit") || params.Has("before") || params.Has("beforeId")
	var conversation int64
	var err error
	if params.Has("conversationId") {
		conversation, err = strconv.ParseInt(params.Get("conversationId"), 10, 64)
		if err != nil || conversation < 1 {
			httpx.Error(w, 400, "invalid conversationId")
			return
		}
	}
	missedOnly := false
	if params.Has("missed") {
		switch params.Get("missed") {
		case "true":
			missedOnly = true
		case "false":
		default:
			httpx.Error(w, 400, "invalid missed filter")
			return
		}
	}
	limit := 100
	if params.Has("limit") {
		limit, err = strconv.Atoi(params.Get("limit"))
		if err != nil || limit < 1 || limit > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
	}
	var before *time.Time
	beforeID := params.Get("beforeId")
	if params.Has("before") != params.Has("beforeId") {
		httpx.Error(w, 400, "cursor requires before and beforeId")
		return
	}
	if params.Has("before") {
		v, e := time.Parse(time.RFC3339Nano, params.Get("before"))
		if e != nil || v.IsZero() || beforeID == "" || len(beforeID) > 40 || strings.ContainsRune(beforeID, 0) {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = &v
	}
	const missedSQL = `(cs.created_by<>$1 AND cp.joined_at IS NULL AND cp.declined_at IS NULL)`
	const visibleSQL = `
		FROM call_sessions cs
		JOIN call_participants cp ON cp.call_id=cs.id AND cp.user_id=$1
		JOIN conversations c ON c.id=cs.conversation_id
		JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$1
		WHERE cs.status IN ('ended','cancelled')
		  AND ($2::bigint=0 OR cs.conversation_id=$2)
		  AND (c.type <> 'direct' OR NOT EXISTS (
		    SELECT 1 FROM conversation_members other
		    JOIN user_blocks b ON (b.blocker_id=$1 AND b.blocked_id=other.user_id)
		      OR (b.blocked_id=$1 AND b.blocker_id=other.user_id)
		    WHERE other.conversation_id=c.id AND other.user_id<>$1))`
	rows, err := s.db.Query(r.Context(), `
		SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,
		       cs.created_at,cs.started_at,cs.ended_at,
		       cp.joined_at IS NOT NULL,cp.declined_at IS NOT NULL,c.type='group',
		       (SELECT COUNT(*) FROM call_participants other
		        WHERE other.call_id=cs.id AND other.joined_at IS NOT NULL)
		`+visibleSQL+`
		  AND (NOT $3::boolean OR `+missedSQL+`)
		  AND ($4::timestamptz IS NULL OR (cs.created_at,cs.id)<($4::timestamptz,$5::varchar))
		ORDER BY cs.created_at DESC,cs.id DESC LIMIT $6`, claims.UserID, conversation, missedOnly, before, beforeID, limit+1)
	if err != nil {
		httpx.Error(w, 500, "cannot load call history")
		return
	}
	defer rows.Close()
	type historyEntry struct {
		callSession
		Joined           bool   `json:"joined"`
		Declined         bool   `json:"declined"`
		IsGroup          bool   `json:"isGroup"`
		ParticipantCount int64  `json:"participantCount"`
		Missed           *bool  `json:"missed,omitempty"`
		DurationSeconds  *int64 `json:"durationSeconds,omitempty"`
	}
	items := []historyEntry{}
	for rows.Next() {
		var item historyEntry
		if err = rows.Scan(&item.ID, &item.ConversationID, &item.CreatedBy, &item.MediaType, &item.Status, &item.CreatedAt, &item.StartedAt, &item.EndedAt, &item.Joined, &item.Declined, &item.IsGroup, &item.ParticipantCount); err != nil {
			httpx.Error(w, 500, "cannot load call history")
			return
		}
		if modern {
			missed := item.CreatedBy != claims.UserID && !item.Joined && !item.Declined
			var seconds int64
			if item.Joined && item.StartedAt != nil && item.EndedAt != nil && item.EndedAt.After(*item.StartedAt) {
				seconds = int64(item.EndedAt.Sub(*item.StartedAt) / time.Second)
			}
			item.Missed = &missed
			item.DurationSeconds = &seconds
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load call history")
		return
	}
	rows.Close()
	var nextBefore *time.Time
	var nextBeforeID *string
	if len(items) > limit {
		items = items[:limit]
		last := items[len(items)-1]
		nextBefore = &last.CreatedAt
		nextBeforeID = &last.ID
	}
	if !modern {
		httpx.JSON(w, 200, items)
		return
	}
	// Missed count is scoped to the selected conversation/access filter, never to a page.
	var missedCount int64
	if err = s.db.QueryRow(r.Context(), "SELECT count(*) "+visibleSQL+" AND "+missedSQL, claims.UserID, conversation).Scan(&missedCount); err != nil {
		httpx.Error(w, 500, "cannot load call history count")
		return
	}
	httpx.JSON(w, 200, map[string]any{"calls": items, "missedCount": missedCount, "nextBefore": nextBefore, "nextBeforeId": nextBeforeID})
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
