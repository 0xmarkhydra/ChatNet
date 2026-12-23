package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type tripCardInput struct {
	OwnerID  int64  `json:"ownerId"`
	TripID   string `json:"tripId"`
	ClientID string `json:"clientId"`
}
type tripCardStage struct {
	ID       string  `json:"id"`
	Day      string  `json:"day"`
	StartsAt *string `json:"startsAt"`
	Name     *string `json:"name"`
	Done     bool    `json:"done"`
}
type tripCardState struct {
	MessageID        int64           `json:"messageId"`
	Available        bool            `json:"available"`
	CanViewItinerary bool            `json:"canViewItinerary"`
	CanInvite        bool            `json:"canInvite"`
	OwnerID          *int64          `json:"ownerId,omitempty"`
	OwnerUsername    *string         `json:"ownerUsername,omitempty"`
	TripID           *string         `json:"tripId,omitempty"`
	Title            *string         `json:"title,omitempty"`
	Destination      *string         `json:"destination,omitempty"`
	StartDate        *string         `json:"startDate,omitempty"`
	EndDate          *string         `json:"endDate,omitempty"`
	Stages           []tripCardStage `json:"stages,omitempty"`
}

func (s *server) registerTripCards(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("POST /api/conversations/{id}/trip-cards", wrap(s.createTripCard))
	mux.Handle("GET /api/messages/{id}/trip-card", wrap(s.getTripCard))
}

func (s *server) createTripCard(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in tripCardInput
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || in.OwnerID < 1 || in.ClientID == "" || !validClientID(in.ClientID) {
		httpx.Error(w, 400, "invalid trip card")
		return
	}
	trip, err := uuid.Parse(in.TripID)
	if err != nil || trip == uuid.Nil {
		httpx.Error(w, 400, "invalid trip id")
		return
	}
	in.TripID = trip.String()
	if !s.isMember(ctx, room, claims.UserID) {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	if s.rejectIfConversationLocked(w, r, room, claims) || !s.allowDirectConversation(w, r, room, claims.UserID) {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot send trip card")
		return
	}
	defer tx.Rollback(ctx)
	if !s.guardPlaintextDuringMLS(w, r, tx, room) {
		return
	}
	var member int64
	if err = tx.QueryRow(ctx, "SELECT conversation_id FROM conversation_members WHERE conversation_id=$1 AND user_id=$2 FOR SHARE", room, claims.UserID).Scan(&member); err != nil {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	allowed, err := groupSendAllowed(ctx, tx, room, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot verify permission")
		return
	}
	if !allowed {
		httpx.Error(w, 403, "group send permission required")
		return
	}
	allowed, err = directMessageAllowed(ctx, tx, room, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot verify contact policy")
		return
	}
	if !allowed {
		httpx.Error(w, 403, "direct contact unavailable")
		return
	}
	if err = lockFollowPair(ctx, tx, claims.UserID, in.OwnerID); err != nil {
		httpx.Error(w, 503, "cannot verify trip access")
		return
	}
	var owner int64
	err = tx.QueryRow(ctx, `SELECT t.user_id FROM travel_trips t WHERE t.user_id=$1 AND t.id=$2::uuid
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=$3) OR (b.blocker_id=$3 AND b.blocked_id=$1))
 FOR SHARE OF t`, in.OwnerID, in.TripID, claims.UserID).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip unavailable")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify trip access")
		return
	}
	if owner != claims.UserID {
		err = tx.QueryRow(ctx, "SELECT member_id FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3 AND accepted FOR SHARE", owner, in.TripID, claims.UserID).Scan(&member)
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "trip unavailable")
			return
		}
		if err != nil {
			httpx.Error(w, 503, "cannot verify trip access")
			return
		}
	}
	digest := sha256.Sum256([]byte(fmt.Sprintf("trip-card:%d:%d:%s", room, owner, in.TripID)))
	fingerprint := hex.EncodeToString(digest[:])
	var id int64
	err = tx.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text,kind,client_id,request_fingerprint)
 VALUES($1,$2,'Trip card','trip_card',$3,$4) ON CONFLICT(user_id,client_id) WHERE client_id IS NOT NULL DO NOTHING RETURNING id`, room, claims.UserID, in.ClientID, fingerprint).Scan(&id)
	fresh := err == nil
	if errors.Is(err, pgx.ErrNoRows) {
		var old *string
		err = tx.QueryRow(ctx, "SELECT id,request_fingerprint FROM messages WHERE user_id=$1 AND client_id=$2 AND conversation_id=$3", claims.UserID, in.ClientID, room).Scan(&id, &old)
		if errors.Is(err, pgx.ErrNoRows) || err == nil && (old == nil || *old != fingerprint) {
			httpx.Error(w, 409, "client id already used")
			return
		}
	}
	if err != nil {
		httpx.Error(w, 503, "cannot send trip card")
		return
	}
	var unarchived []int64
	if fresh {
		if _, err = tx.Exec(ctx, "INSERT INTO message_structured_data(message_id,payload) VALUES($1,jsonb_build_object('ownerId',$2::bigint,'tripId',$3::text))", id, owner, in.TripID); err != nil {
			httpx.Error(w, 503, "cannot save trip card")
			return
		}
		unarchived, err = unarchiveForMessage(ctx, tx, room, claims.UserID, 0)
		if err != nil {
			httpx.Error(w, 503, "cannot send trip card")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "cannot send trip card")
		return
	}
	msg, err := s.loadMessage(ctx, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load trip card")
		return
	}
	if fresh {
		visible, err := s.visibleRecipients(ctx, claims.UserID, s.memberIDs(ctx, room))
		if err != nil {
			visible = []int64{claims.UserID}
		}
		s.publishConversationEvent(ctx, visible, realtimeEvent{Type: "message", ConversationID: room, Message: &msg})
		s.notifyUnarchived(ctx, room, unarchived)
		recipients := []int64{}
		for _, v := range visible {
			if v != claims.UserID {
				recipients = append(recipients, v)
			}
		}
		recipients = s.groupPushRecipients(ctx, room, 0, claims.UserID, recipients, msg.Text)
		s.sendPushAsync(recipients, onesignalx.Notification{Title: "ChatNet", Body: "You have a new message.", Data: map[string]any{"type": "message", "conversationId": room, "messageId": id}})
	}
	w.Header().Set("Cache-Control", "no-store")
	status := 200
	if fresh {
		status = 201
	}
	httpx.JSON(w, status, msg)
}

func (s *server) getTripCard(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	result := tripCardState{MessageID: id}
	var owner *int64
	var username, trip, title, destination, start, end *string
	var member, shared bool
	var stages []byte
	err := s.db.QueryRow(r.Context(), `SELECT t.user_id,u.username,t.id::text,t.title,t.destination,t.start_date::text,t.end_date::text,
 COALESCE(t.shared,FALSE),COALESCE(t.user_id=$2 OR EXISTS(SELECT 1 FROM travel_trip_members tm WHERE tm.user_id=t.user_id AND tm.trip_id=t.id AND tm.member_id=$2 AND tm.accepted),FALSE),
 CASE WHEN t.user_id=$2 OR EXISTS(SELECT 1 FROM travel_trip_members tm WHERE tm.user_id=t.user_id AND tm.trip_id=t.id AND tm.member_id=$2 AND tm.accepted)
 THEN (SELECT COALESCE(jsonb_agg(jsonb_build_object('id',i.id,'day',i.day,'startsAt',to_char(i.starts_at,'HH24:MI'),'name',i.name,'done',i.done) ORDER BY i.day,i.position,i.starts_at NULLS LAST,i.id),'[]'::jsonb)
 FROM travel_trip_stages i WHERE i.user_id=t.user_id AND i.trip_id=t.id AND i.deleted_at IS NULL) END
 FROM message_structured_data d JOIN active_chat_messages m ON m.id=d.message_id
 JOIN conversations c ON c.id=m.conversation_id AND (c.saved_owner_id IS NULL OR c.saved_owner_id=$2)
 JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
 LEFT JOIN travel_trips t ON t.user_id=(d.payload->>'ownerId')::bigint AND t.id=(d.payload->>'tripId')::uuid
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=t.user_id) OR (b.blocker_id=t.user_id AND b.blocked_id=$2))
 LEFT JOIN users u ON u.id=t.user_id
 WHERE m.id=$1 AND m.kind='trip_card' AND m.deleted_at IS NULL AND m.id>cm.cleared_through_message_id
 AND (cm.locked_at IS NULL OR $3::boolean)
 AND chat_channel_visible(m.conversation_id,m.channel_id,$2)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocker_id=m.user_id AND b.blocked_id=$2))
 AND (c.type<>'direct' OR NOT EXISTS(SELECT 1 FROM conversation_members peer JOIN user_blocks b ON
 (b.blocker_id=$2 AND b.blocked_id=peer.user_id) OR (b.blocker_id=peer.user_id AND b.blocked_id=$2)
 WHERE peer.conversation_id=c.id AND peer.user_id<>$2))`, id, claims.UserID, s.isChatLockUnlocked(r.Context(), claims)).Scan(&owner, &username, &trip, &title, &destination, &start, &end, &shared, &member, &stages)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip card not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load trip card")
		return
	}
	result.Available = owner != nil && (member || shared)
	if result.Available {
		result.Title = title
		result.StartDate = start
		result.EndDate = end
		if member {
			result.CanViewItinerary = true
			result.CanInvite = *owner == claims.UserID
			result.OwnerID = owner
			result.OwnerUsername = username
			result.TripID = trip
			result.Destination = destination
			if len(stages) > 0 && json.Unmarshal(stages, &result.Stages) != nil {
				httpx.Error(w, 503, "cannot load trip card")
				return
			}
		}
	}
	// Outsiders get only the shared title and dates, never private destinations,
	// member lists, identifiers or stages. No membership is changed by the card.
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, result)
}
