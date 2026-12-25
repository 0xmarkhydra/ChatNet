package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

// inviteCall reopens an invitation only after any former connection's
// revocation has finished. Old tokens, keys and consent are never reused.
func (s *server) inviteCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	callID := strings.TrimSpace(r.PathValue("id"))
	if !validOpaqueID(callID, "call_") {
		httpx.Error(w, 404, "call not found")
		return
	}
	var body struct {
		UserIDs []int64 `json:"userIds"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF || len(body.UserIDs) == 0 || len(body.UserIDs) > maxCallParticipants {
		httpx.Error(w, 400, "userIds must contain 1 to 32 users")
		return
	}
	targets := make([]int64, 0, len(body.UserIDs))
	seen := map[int64]bool{}
	for _, id := range body.UserIDs {
		if id <= 0 || id == claims.UserID {
			httpx.Error(w, 400, "invalid invitation target")
			return
		}
		if !seen[id] {
			seen[id] = true
			targets = append(targets, id)
		}
	}
	if !s.allow(w, r, "call-invite", claims.UserID, 10, time.Minute) {
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 503, "cannot invite participants")
		return
	}
	defer tx.Rollback(r.Context())
	if _, err = tx.Exec(r.Context(), "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", callID); err != nil {
		httpx.Error(w, 503, "cannot invite participants")
		return
	}
	var call callSession
	var kind string
	err = tx.QueryRow(r.Context(), `SELECT cs.id,cs.conversation_id,cs.created_by,cs.media_type,cs.status,cs.livekit_room,cs.created_at,cs.started_at,cs.ended_at,c.type
        FROM call_sessions cs JOIN conversations c ON c.id=cs.conversation_id
        JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
        JOIN call_participants p ON p.call_id=cs.id AND p.user_id=$2
        WHERE cs.id=$1 AND p.joined_at IS NOT NULL AND p.left_at IS NULL AND p.declined_at IS NULL FOR UPDATE OF cs,p FOR KEY SHARE OF cm`, callID, claims.UserID).Scan(&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status, &call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt, &kind)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 403, "only joined members can invite")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify call membership")
		return
	}
	if kind != "group" || (call.Status != "ringing" && call.Status != "active") {
		httpx.Error(w, 409, "only ongoing group calls accept invitations")
		return
	}
	// Check the bounded list in one snapshot, retaining member row locks and
	// evaluating rejection decisions in the caller's original order.
	rows, err := tx.Query(r.Context(), `
		SELECT t.id,m.role,
			EXISTS(SELECT 1 FROM call_participants cp JOIN user_blocks b ON
				(b.blocker_id=t.id AND b.blocked_id=cp.user_id) OR (b.blocked_id=t.id AND b.blocker_id=cp.user_id)
				WHERE cp.call_id=$1 AND cp.user_id<>t.id AND cp.joined_at IS NOT NULL AND cp.left_at IS NULL AND cp.declined_at IS NULL),
			EXISTS(SELECT 1 FROM call_participants WHERE call_id=$1 AND user_id=t.id AND left_at IS NULL AND declined_at IS NULL),
			EXISTS(SELECT 1 FROM call_revocations r WHERE r.target_user_id=t.id AND r.processed_at IS NULL AND (
				(r.reason='participant_left' AND r.call_id=$1) OR
				(r.reason='member_removed' AND r.conversation_id=$3) OR
				(r.reason='block' AND EXISTS(SELECT 1 FROM call_participants p WHERE p.call_id=$1 AND p.user_id=r.actor_user_id))
			))
		FROM unnest($2::bigint[]) WITH ORDINALITY t(id,position)
		JOIN conversation_members m ON m.user_id=t.id AND m.conversation_id=$3
		ORDER BY t.position FOR KEY SHARE OF m`, call.ID, targets, call.ConversationID)
	if err != nil {
		httpx.Error(w, 503, "cannot verify invitation target")
		return
	}
	defer rows.Close()
	pending := make([]int64, 0, len(targets))
	roles := make([]string, 0, len(targets))
	seenTargets := 0
	for rows.Next() {
		var id int64
		var role string
		var blocked, current, revoking bool
		if err = rows.Scan(&id, &role, &blocked, &current, &revoking); err != nil {
			httpx.Error(w, 503, "cannot verify invitation target")
			return
		}
		if seenTargets >= len(targets) || id != targets[seenTargets] {
			httpx.Error(w, 403, "invitation target is not a group member")
			return
		}
		seenTargets++
		if blocked {
			httpx.Error(w, 403, "blocked participants cannot share a call")
			return
		}
		if current {
			continue
		}
		if revoking {
			httpx.Error(w, 409, "previous call access is still being revoked")
			return
		}
		callRole := "participant"
		if role == "owner" || role == "admin" {
			callRole = "cohost"
		}
		pending = append(pending, id)
		roles = append(roles, callRole)
	}
	if err = rows.Err(); err != nil {
		httpx.Error(w, 503, "cannot verify invitation target")
		return
	}
	rows.Close()
	if seenTargets != len(targets) {
		httpx.Error(w, 403, "invitation target is not a group member")
		return
	}
	var joined int
	if err = tx.QueryRow(r.Context(), `SELECT COUNT(*) FROM call_participants WHERE call_id=$1
        AND joined_at IS NOT NULL AND left_at IS NULL AND declined_at IS NULL`, call.ID).Scan(&joined); err != nil {
		httpx.Error(w, 503, "cannot check call capacity")
		return
	}
	if len(pending) > 0 && joined >= maxCallParticipants {
		httpx.Error(w, 409, "call participant limit reached")
		return
	}
	invited := make([]int64, 0, len(pending))
	if len(pending) > 0 {
		if err = s.cleanupCallCrypto(r.Context(), call.ID, pending); err != nil {
			httpx.Error(w, 503, "cannot reset call credentials")
			return
		}
		if err = s.cleanupCallTranslationConsents(r.Context(), call.ID, pending); err != nil {
			httpx.Error(w, 503, "cannot reset translation consent")
			return
		}
		rows, err := tx.Query(r.Context(), `
			INSERT INTO call_participants(call_id,user_id,role,invited_at,joined_at,left_at,declined_at)
			SELECT $1,t.id,t.role,NOW(),NULL,NULL,NULL FROM unnest($2::bigint[],$3::text[]) t(id,role)
			ON CONFLICT(call_id,user_id) DO UPDATE
			SET role=EXCLUDED.role,invited_at=NOW(),joined_at=NULL,left_at=NULL,declined_at=NULL
			WHERE call_participants.left_at IS NOT NULL OR call_participants.declined_at IS NOT NULL
			RETURNING user_id`, call.ID, pending, roles)
		if err != nil {
			httpx.Error(w, 503, "cannot invite participants")
			return
		}
		defer rows.Close()
		inserted := make(map[int64]bool, len(pending))
		for rows.Next() {
			var id int64
			if err = rows.Scan(&id); err != nil {
				httpx.Error(w, 503, "cannot invite participants")
				return
			}
			inserted[id] = true
		}
		if err = rows.Err(); err != nil {
			httpx.Error(w, 503, "cannot invite participants")
			return
		}
		rows.Close()
		for _, id := range pending {
			if inserted[id] {
				invited = append(invited, id)
			}
		}
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 503, "cannot invite participants")
		return
	}
	if len(invited) > 0 {
		s.publishCallEvent(r.Context(), invited, "call.created", call)
		s.sendPushAsync(invited, onesignalx.Notification{
			Title: "ChatNet", MessageKey: "call.invite",
			URL:  fmt.Sprintf("%s/?conversation=%d&call=%s", s.webURL, call.ConversationID, url.QueryEscape(call.ID)),
			Data: map[string]any{"type": "call.created", "callId": call.ID, "conversationId": call.ConversationID, "mediaType": call.MediaType},
		})
	}
	httpx.JSON(w, 200, map[string]any{"callId": call.ID, "invitedUserIds": invited})
}
