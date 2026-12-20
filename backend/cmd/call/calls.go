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

	invites := make([]callInvite, 0, len(members))
	memberIDs := make([]int64, 0, len(members))
	for _, item := range members {
		invite := callInvite{UserID: item.UserID, Role: "participant"}
		if item.UserID == claims.UserID {
			invite.Role, invite.Joined = "host", true
		} else if item.Role == "owner" || item.Role == "admin" {
			invite.Role = "cohost"
		}
		invites = append(invites, invite)
		memberIDs = append(memberIDs, item.UserID)
	}
	call, err := s.callLifecycle().create(r.Context(), callSession{
		ID: callID, ConversationID: body.ConversationID, CreatedBy: claims.UserID,
		MediaType: body.MediaType, RoomName: roomName,
	}, invites)
	switch {
	case errors.Is(err, errCallAlreadyActive):
		httpx.Error(w, http.StatusConflict, "conversation already has an active call")
		return
	case errors.Is(err, errCallInviteFailed):
		httpx.Error(w, http.StatusInternalServerError, "cannot invite call participants")
		return
	case err != nil:
		log.Printf("create call failed user=%d conversation=%d: %v", claims.UserID, body.ConversationID, err)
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

	switch err := s.callLifecycle().join(r.Context(), call.ID, claims.UserID); {
	case errors.Is(err, errJoinNotAllowed), errors.Is(err, errJoinBlockedConflict):
		httpx.Error(w, http.StatusForbidden, err.Error())
		return
	case err != nil:
		httpx.Error(w, http.StatusServiceUnavailable, err.Error())
		return
	}
	if claims.UserID != call.CreatedBy {
		s.callLifecycle().markActive(r.Context(), call.ID)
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
		if err := s.callLifecycle().decline(r.Context(), call.ID, claims.UserID); err != nil {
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
	if err := s.callLifecycle().finish(ctx, *call, status); err != nil {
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
