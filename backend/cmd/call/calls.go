package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"net/url"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

type callSession struct {
	ID             string     `json:"id"`
	ConversationID int64      `json:"conversationId"`
	CreatedBy      int64      `json:"createdBy"`
	MediaType      string     `json:"mediaType"`
	Status         string     `json:"status"`
	RoomName       string     `json:"-"`
	CreatedAt      time.Time  `json:"createdAt"`
	StartedAt      *time.Time `json:"startedAt,omitempty"`
	EndedAt        *time.Time `json:"endedAt,omitempty"`
}

type membership struct {
	ConversationType string
	Role             string
}

type participant struct {
	UserID     int64      `json:"userId"`
	Role       string     `json:"role"`
	InvitedAt  time.Time  `json:"invitedAt"`
	JoinedAt   *time.Time `json:"joinedAt,omitempty"`
	LeftAt     *time.Time `json:"leftAt,omitempty"`
	DeclinedAt *time.Time `json:"declinedAt,omitempty"`
}

type callView struct {
	callSession
	Role       string `json:"role"`
	Joined     bool   `json:"joined"`
	Incoming   bool   `json:"incoming"`
	CanEnd     bool   `json:"canEnd"`
	E2EEReady  bool   `json:"e2eeReady"`
	Configured bool   `json:"configured"`
}

func (s *server) createCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.liveKitConfigured() {
		httpx.Error(w, http.StatusServiceUnavailable, "secure calling is not configured")
		return
	}
	if !s.allow(w, r, "call-create", claims.UserID, 10, time.Minute) {
		return
	}

	var body struct {
		ConversationID int64  `json:"conversationId"`
		MediaType      string `json:"mediaType"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8<<10))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	body.MediaType = strings.ToLower(strings.TrimSpace(body.MediaType))
	if body.ConversationID <= 0 || (body.MediaType != "audio" && body.MediaType != "video") {
		httpx.Error(w, http.StatusBadRequest, "conversationId and mediaType=audio|video are required")
		return
	}
	creatorMember, err := s.membership(r.Context(), body.ConversationID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not a conversation member")
		return
	}

	members, err := s.conversationMembers(r.Context(), body.ConversationID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load call participants")
		return
	}
	// A group call can still reach C when A blocks B: exclude B from A's invite.
	eligible := make([]participant, 0, len(members))
	for _, item := range members {
		if item.UserID != claims.UserID {
			blocked, err := s.blockedPair(r.Context(), claims.UserID, item.UserID)
			if err != nil {
				httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
				return
			}
			if blocked {
				continue
			}
		}
		eligible = append(eligible, item)
	}
	members = eligible
	if len(members) < 2 {
		httpx.Error(w, http.StatusConflict, "call requires at least two unblocked members")
		return
	}

	callID, err := secureID("call_", 16)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}
	roomName, err := secureID("cn_", 16)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}
	defer tx.Rollback(r.Context())

	var call callSession
	err = tx.QueryRow(r.Context(), `
		INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room)
		VALUES($1,$2,$3,$4,'ringing',$5)
		ON CONFLICT DO NOTHING
		RETURNING id,conversation_id,created_by,media_type,status,livekit_room,created_at,started_at,ended_at`,
		callID, body.ConversationID, claims.UserID, body.MediaType, roomName,
	).Scan(
		&call.ID, &call.ConversationID, &call.CreatedBy, &call.MediaType, &call.Status,
		&call.RoomName, &call.CreatedAt, &call.StartedAt, &call.EndedAt,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusConflict, "conversation already has an active call")
		return
	}
	if err != nil {
		log.Printf("create call failed user=%d conversation=%d: %v", claims.UserID, body.ConversationID, err)
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}

	memberIDs := make([]int64, 0, len(members))
	for _, item := range members {
		role := "participant"
		joined := false
		if item.UserID == claims.UserID {
			role = "host"
			joined = true
		} else if item.Role == "owner" || item.Role == "admin" {
			role = "cohost"
		}
		var joinedAt any
		if joined {
			joinedAt = time.Now()
		}
		if _, err := tx.Exec(r.Context(), `
			INSERT INTO call_participants(call_id,user_id,role,joined_at,left_at,declined_at)
			VALUES($1,$2,$3,$4,NULL,NULL)`, call.ID, item.UserID, role, joinedAt); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot invite call participants")
			return
		}
		memberIDs = append(memberIDs, item.UserID)
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create call")
		return
	}

	s.publishCallEvent(r.Context(), memberIDs, "call.created", call)
	recipients := make([]int64, 0, len(memberIDs)-1)
	for _, id := range memberIDs {
		if id != claims.UserID {
			recipients = append(recipients, id)
		}
	}
	s.sendPushAsync(recipients, onesignalx.Notification{
		Title: "ChatNet",
		Body:  map[string]string{"audio": "Bạn có cuộc gọi thoại đến.", "video": "Bạn có cuộc gọi video đến."}[body.MediaType],
		URL:   fmt.Sprintf("%s/?conversation=%d&call=%s", s.webURL, body.ConversationID, url.QueryEscape(call.ID)),
		Data: map[string]any{
			"type": "call.created", "callId": call.ID, "conversationId": body.ConversationID, "mediaType": body.MediaType,
		},
	})

	_ = creatorMember
	httpx.JSON(w, http.StatusCreated, call)
}

func (s *server) joinCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if !s.allow(w, r, "call-join", claims.UserID, 30, time.Minute) {
		return
	}
	if !s.liveKitConfigured() {
		httpx.Error(w, http.StatusServiceUnavailable, "secure calling is not configured")
		return
	}

	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil || member.Role == "" {
		httpx.Error(w, http.StatusForbidden, "not allowed to join this call")
		return
	}
	if call.Status != "ringing" && call.Status != "active" {
		httpx.Error(w, http.StatusConflict, "call is no longer active")
		return
	}

	role, declined, err := s.callParticipantRole(r.Context(), call.ID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not invited to this call")
		return
	}
	if declined {
		httpx.Error(w, http.StatusConflict, "call invitation was declined")
		return
	}
	// Clear any consent from a previous connection before marking this join active.
	if err := s.revokeCallTranslationConsent(r.Context(), call.ID, claims.UserID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "call consent unavailable")
		return
	}

	// Serialize simultaneous joins to prevent blocked users joining the same
	// LiveKit room even when different service instances handle the requests.
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	defer tx.Rollback(r.Context())
	if _, err := tx.Exec(r.Context(), "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", call.ID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	var stillAllowed bool
	err = tx.QueryRow(r.Context(), `SELECT EXISTS(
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
	)`, call.ID, claims.UserID).Scan(&stillAllowed)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if !stillAllowed {
		httpx.Error(w, http.StatusForbidden, "not allowed to join this call")
		return
	}
	var conflict bool
	err = tx.QueryRow(r.Context(), `SELECT EXISTS(
      SELECT 1 FROM call_participants cp JOIN user_blocks b ON
        (b.blocker_id=$2 AND b.blocked_id=cp.user_id) OR
        (b.blocked_id=$2 AND b.blocker_id=cp.user_id)
      WHERE cp.call_id=$1 AND cp.user_id<>$2 AND cp.joined_at IS NOT NULL
        AND cp.left_at IS NULL AND cp.declined_at IS NULL)`, call.ID, claims.UserID).Scan(&conflict)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot verify call privacy")
		return
	}
	if conflict {
		httpx.Error(w, http.StatusForbidden, "blocked participants cannot join the same call")
		return
	}
	tag, err := tx.Exec(r.Context(), `
        UPDATE call_participants SET joined_at=COALESCE(joined_at,NOW()),left_at=NULL
        WHERE call_id=$1 AND user_id=$2 AND declined_at IS NULL`, call.ID, claims.UserID)
	if err != nil || tag.RowsAffected() == 0 || tx.Commit(r.Context()) != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot join call")
		return
	}
	if claims.UserID != call.CreatedBy {
		_, _ = s.db.Exec(r.Context(), `
			UPDATE call_sessions SET status='active',started_at=COALESCE(started_at,NOW())
			WHERE id=$1 AND status='ringing'`, call.ID)
		call.Status = "active"
	}

	identity := participantIdentity(claims.UserID)
	token, err := s.liveKitJoinToken(call.RoomName, identity)
	if err != nil {
		log.Printf("issue livekit token failed call=%s user=%d: %v", call.ID, claims.UserID, err)
		httpx.Error(w, http.StatusInternalServerError, "cannot issue call credentials")
		return
	}

	s.publishCallEvent(r.Context(), s.callUserIDs(r.Context(), call.ID), "call.updated", call)
	httpx.JSON(w, http.StatusOK, map[string]any{
		"callId":              call.ID,
		"serverUrl":           s.liveKitURL,
		"token":               token,
		"roomName":            call.RoomName,
		"participantIdentity": identity,
		"role":                role,
		"e2eeRequired":        true,
		"expiresInSeconds":    int(liveKitTokenTTL.Seconds()),
	})
}

func (s *server) declineCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	if call.Status != "ringing" && call.Status != "active" {
		httpx.JSON(w, http.StatusOK, call)
		return
	}
	if member.ConversationType == "direct" || claims.UserID == call.CreatedBy {
		if _, err := s.db.Exec(r.Context(), `
			UPDATE call_participants SET declined_at=COALESCE(declined_at,NOW()),left_at=COALESCE(left_at,NOW())
			WHERE call_id=$1 AND user_id=$2`, call.ID, claims.UserID); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot decline call")
			return
		}
		if err := s.finishCall(r.Context(), &call, "cancelled"); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot cancel call")
			return
		}
		s.afterCallFinished(call)
	} else {
		if err := s.markParticipantLeftAndQueue(r.Context(), call, claims.UserID, true); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot decline call")
			return
		}
		s.publishCallEvent(r.Context(), s.callUserIDs(r.Context(), call.ID), "call.updated", call)
	}
	httpx.JSON(w, http.StatusOK, call)
}

func (s *server) leaveCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	if member.ConversationType == "direct" && (call.Status == "ringing" || call.Status == "active") {
		if err := s.finishCall(r.Context(), &call, "ended"); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot leave call")
			return
		}
		s.afterCallFinished(call)
		httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
		return
	}
	if err := s.markParticipantLeftAndQueue(r.Context(), call, claims.UserID, false); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot leave call")
		return
	}
	s.publishCallEvent(r.Context(), s.callUserIDs(r.Context(), call.ID), "call.updated", call)
	httpx.JSON(w, http.StatusOK, map[string]any{"ok": true})
}

func (s *server) endCall(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	call, member, err := s.authorizedCall(r.Context(), strings.TrimSpace(r.PathValue("id")), claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "call not found")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusForbidden, "not allowed to access this call")
		return
	}
	canEnd := member.ConversationType == "direct" || claims.UserID == call.CreatedBy || member.Role == "owner" || member.Role == "admin"
	if !canEnd {
		httpx.Error(w, http.StatusForbidden, "only the call host or group admin can end this call")
		return
	}
	if call.Status == "ended" || call.Status == "cancelled" {
		httpx.JSON(w, http.StatusOK, call)
		return
	}
	if err := s.finishCall(r.Context(), &call, "ended"); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot end call")
		return
	}
	s.afterCallFinished(call)
	httpx.JSON(w, http.StatusOK, call)
}

func (s *server) finishCall(ctx context.Context, call *callSession, status string) error {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	if _, err := tx.Exec(ctx, `UPDATE call_sessions SET status=$2,ended_at=NOW() WHERE id=$1`, call.ID, status); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `UPDATE call_participants SET left_at=COALESCE(left_at,NOW()) WHERE call_id=$1`, call.ID); err != nil {
		return err
	}
	if _, err := tx.Exec(ctx, `
		INSERT INTO call_revocations(reason,conversation_id,call_id,actor_user_id,target_user_id)
		VALUES('call_finished',$1,$2,$3,$3)
		ON CONFLICT DO NOTHING`, call.ConversationID, call.ID, call.CreatedBy); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return err
	}
	call.Status = status
	now := time.Now()
	call.EndedAt = &now
	return nil
}

func (s *server) afterCallFinished(call callSession) {
	users := s.callUserIDs(context.Background(), call.ID)
	s.publishCallEvent(context.Background(), users, "call.ended", call)
}
