package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"log"
	"math"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

type locationPoint struct {
	Latitude  *float64 `json:"latitude"`
	Longitude *float64 `json:"longitude"`
}

func (p locationPoint) valid() bool {
	return p.Latitude != nil && p.Longitude != nil && !math.IsNaN(*p.Latitude) && !math.IsNaN(*p.Longitude) && *p.Latitude >= -90 && *p.Latitude <= 90 && *p.Longitude >= -180 && *p.Longitude <= 180
}

type locationMessageInput struct {
	locationPoint
	Kind            string `json:"kind"`
	ClientID        string `json:"clientId"`
	DurationMinutes int    `json:"durationMinutes"`
}
type locationState struct {
	MessageID   int64          `json:"messageId"`
	Kind        string         `json:"kind"`
	Coordinates *locationPoint `json:"coordinates,omitempty"`
	Active      bool           `json:"active"`
	ExpiresAt   *time.Time     `json:"expiresAt,omitempty"`
	StoppedAt   *time.Time     `json:"stoppedAt,omitempty"`
	UpdatedAt   time.Time      `json:"updatedAt"`
}

const liveBlockedSQL = `EXISTS(SELECT 1 FROM conversation_members peer JOIN user_blocks b ON
 (b.blocker_id=m.user_id AND b.blocked_id=peer.user_id) OR (b.blocked_id=m.user_id AND b.blocker_id=peer.user_id)
 WHERE peer.conversation_id=m.conversation_id AND peer.user_id<>m.user_id)`
const liveInvalidSQL = `(d.expires_at IS NULL OR d.session_id IS NULL OR d.expires_at<=NOW() OR m.deleted_at IS NOT NULL OR NOT EXISTS(SELECT 1 FROM auth_sessions a WHERE a.session_id=d.session_id AND a.user_id=m.user_id AND a.expires_at>NOW())
 OR NOT EXISTS(SELECT 1 FROM conversation_members owner WHERE owner.conversation_id=m.conversation_id AND owner.user_id=m.user_id) OR ` + liveBlockedSQL + `)`

func (s *server) registerLocations(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("POST /api/conversations/{id}/locations", wrap(s.createLocation))
	mux.Handle("GET /api/messages/{id}/location", wrap(s.getLocation))
	mux.Handle("PUT /api/messages/{id}/location", wrap(s.updateLocation))
	mux.Handle("DELETE /api/messages/{id}/location", wrap(s.stopLocation))
}

func decodeLocation(w http.ResponseWriter, r *http.Request, v any) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	d.DisallowUnknownFields()
	if d.Decode(v) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid location")
		return false
	}
	return true
}

// Session deletion and member removal serialize against creation/update.
// Never hold a location row while waiting for the session row (logout trigger).
func lockLocationSession(ctx context.Context, tx pgx.Tx, claims *authx.Claims) bool {
	if !mlsRelayUUID.MatchString(claims.SessionID) {
		return false
	}
	var id string
	return tx.QueryRow(ctx, "SELECT session_id::text FROM auth_sessions WHERE session_id=$1::uuid AND user_id=$2 AND expires_at>NOW() FOR KEY SHARE", claims.SessionID, claims.UserID).Scan(&id) == nil
}

func (s *server) createLocation(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var input locationMessageInput
	if !decodeLocation(w, r, &input) {
		return
	}
	live := input.Kind == "live_location"
	if !input.locationPoint.valid() || input.ClientID == "" || !validClientID(input.ClientID) || (input.Kind != "location" && !live) ||
		(live && input.DurationMinutes != 15 && input.DurationMinutes != 60 && input.DurationMinutes != 480) || (!live && input.DurationMinutes != 0) {
		httpx.Error(w, 400, "invalid location")
		return
	}
	if !s.isMember(ctx, room, claims.UserID) {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	if s.rejectIfConversationLocked(w, r, room, claims) || !s.allowDirectConversation(w, r, room, claims.UserID) {
		return
	}
	raw, _ := json.Marshal(input)
	hash := sha256.Sum256(raw)
	fingerprint := hex.EncodeToString(hash[:])
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot send location")
		return
	}
	defer tx.Rollback(ctx)
	if live && !lockLocationSession(ctx, tx, claims) {
		httpx.Error(w, 403, "active session required")
		return
	}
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
		httpx.Error(w, 503, "cannot verify permission")
		return
	}
	if !allowed {
		httpx.Error(w, 403, "direct contact unavailable")
		return
	}
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1,0))`, fmt.Sprintf("chatnet:location:%d:%d", room, claims.UserID)); err != nil {
		httpx.Error(w, 503, "cannot send location")
		return
	}
	var id, existingRoom int64
	var existingHash *string
	err = tx.QueryRow(ctx, "SELECT id,conversation_id,request_fingerprint FROM messages WHERE user_id=$1 AND client_id=$2", claims.UserID, input.ClientID).Scan(&id, &existingRoom, &existingHash)
	if err == nil {
		if existingRoom != room || existingHash == nil || *existingHash != fingerprint {
			httpx.Error(w, 409, "client id already used")
			return
		}
		_ = tx.Rollback(ctx)
		msg, err := s.loadMessage(ctx, id, claims.UserID)
		if err != nil {
			httpx.Error(w, 503, "cannot load location")
			return
		}
		httpx.JSON(w, 200, msg)
		return
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 503, "cannot send location")
		return
	}
	var rapid bool
	if err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM messages WHERE conversation_id=$1 AND user_id=$2 AND kind IN ('location','live_location') AND created_at>NOW()-interval '1 second')`, room, claims.UserID).Scan(&rapid); err != nil {
		httpx.Error(w, 503, "cannot send location")
		return
	}
	if rapid {
		w.Header().Set("Retry-After", "1")
		httpx.Error(w, 429, "location sent too quickly")
		return
	}
	if live {
		if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:live-location-owner:' || $1::bigint::text,0))`, claims.UserID); err != nil {
			httpx.Error(w, 503, "cannot send location")
			return
		}
		var blocked, saved bool
		err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM conversation_members peer JOIN user_blocks b ON
 (b.blocker_id=$2 AND b.blocked_id=peer.user_id) OR (b.blocked_id=$2 AND b.blocker_id=peer.user_id)
 WHERE peer.conversation_id=$1 AND peer.user_id<>$2), saved_owner_id IS NOT NULL FROM conversations WHERE id=$1`, room, claims.UserID).Scan(&blocked, &saved)
		if err != nil {
			httpx.Error(w, 503, "cannot send location")
			return
		}
		if blocked || saved {
			httpx.Error(w, 403, "live location unavailable")
			return
		}
	}
	text := "Location"
	if live {
		text = "Live location"
	}
	err = tx.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text,kind,client_id,request_fingerprint)
 VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT(user_id,client_id) WHERE client_id IS NOT NULL DO NOTHING RETURNING id`, room, claims.UserID, text, input.Kind, input.ClientID, fingerprint).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "client id already used")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot send location")
		return
	}
	payload, _ := json.Marshal(input.locationPoint)
	if live {
		_, err = tx.Exec(ctx, `INSERT INTO message_structured_data(message_id,payload,session_id,expires_at) VALUES($1,$2::jsonb,$3::uuid,NOW()+make_interval(mins=>$4::int))`, id, string(payload), claims.SessionID, input.DurationMinutes)
	} else {
		_, err = tx.Exec(ctx, "INSERT INTO message_structured_data(message_id,payload) VALUES($1,$2::jsonb)", id, string(payload))
	}
	if err != nil {
		httpx.Error(w, 503, "cannot save location")
		return
	}
	unarchived, err := unarchiveForMessage(ctx, tx, room, claims.UserID, 0)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot send location")
		return
	}
	msg, err := s.loadMessage(ctx, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load location")
		return
	}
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
	if s.push != nil && len(recipients) > 0 {
		recipients = s.groupPushRecipients(ctx, room, 0, claims.UserID, recipients, text)
		s.sendPushAsync(recipients, onesignalx.Notification{Title: "ChatNet", Body: "Bạn có tin nhắn mới.", Data: map[string]any{"type": "message", "conversationId": room, "messageId": id}})
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 201, msg)
}

func (s *server) getLocation(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var state locationState
	var raw []byte
	err := s.db.QueryRow(ctx, `SELECT m.id,m.kind,CASE WHEN m.kind='live_location' AND `+liveInvalidSQL+` THEN NULL ELSE d.payload END,
 d.expires_at,d.stopped_at,d.updated_at FROM message_structured_data d JOIN messages m ON m.id=d.message_id JOIN conversations c ON c.id=m.conversation_id
 JOIN conversation_members cm ON cm.conversation_id=m.conversation_id AND cm.user_id=$2
 WHERE d.message_id=$1 AND m.deleted_at IS NULL AND m.id>cm.cleared_through_message_id AND (cm.locked_at IS NULL OR $3::boolean)
 AND m.kind IN ('location','live_location') AND (c.saved_owner_id IS NULL OR c.saved_owner_id=$2)
 AND chat_channel_visible(m.conversation_id,m.channel_id,$2)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE(b.blocker_id=$2 AND b.blocked_id=m.user_id) OR(b.blocked_id=$2 AND b.blocker_id=m.user_id))`, id, claims.UserID, s.isChatLockUnlocked(ctx, claims)).Scan(&state.MessageID, &state.Kind, &raw, &state.ExpiresAt, &state.StoppedAt, &state.UpdatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "location not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load location")
		return
	}
	if len(raw) > 0 && string(raw) != "null" {
		var point locationPoint
		if json.Unmarshal(raw, &point) != nil || !point.valid() {
			httpx.Error(w, 503, "cannot load location")
			return
		}
		state.Coordinates = &point
		state.Active = true
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, state)
}

func (s *server) updateLocation(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var point locationPoint
	if !decodeLocation(w, r, &point) {
		return
	}
	if !point.valid() {
		httpx.Error(w, 400, "invalid location")
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot update location")
		return
	}
	defer tx.Rollback(ctx)
	if !lockLocationSession(ctx, tx, claims) {
		httpx.Error(w, 403, "active session required")
		return
	}
	var inactive, rapid bool
	var room int64
	err = tx.QueryRow(ctx, `SELECT d.payload IS NULL OR `+liveInvalidSQL+`,d.updated_at>NOW()-interval '5 seconds',m.conversation_id
 FROM message_structured_data d JOIN messages m ON m.id=d.message_id
 WHERE d.message_id=$1 AND m.user_id=$2 AND m.kind='live_location' AND chat_channel_visible(m.conversation_id,m.channel_id,$2) AND d.session_id=$3::uuid FOR UPDATE OF d`, id, claims.UserID, claims.SessionID).Scan(&inactive, &rapid, &room)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "location not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot update location")
		return
	}
	if inactive {
		_, err = tx.Exec(ctx, "UPDATE message_structured_data SET payload=NULL,stopped_at=COALESCE(stopped_at,NOW()) WHERE message_id=$1", id)
		if err != nil || tx.Commit(ctx) != nil {
			httpx.Error(w, 503, "cannot update location")
			return
		}
		httpx.Error(w, 409, "live location ended")
		return
	}
	if rapid {
		w.Header().Set("Retry-After", "5")
		httpx.Error(w, 429, "location updated too quickly")
		return
	}
	payload, _ := json.Marshal(point)
	if _, err = tx.Exec(ctx, "UPDATE message_structured_data SET payload=$2::jsonb,updated_at=NOW() WHERE message_id=$1", id, string(payload)); err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot update location")
		return
	}
	s.publishConversationEvent(ctx, s.memberIDs(ctx, room), realtimeEvent{Type: "location.updated", ConversationID: room, MessageID: id})
	w.WriteHeader(204)
}

func (s *server) stopLocation(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var room int64
	err := s.db.QueryRow(r.Context(), `UPDATE message_structured_data d SET payload=NULL,stopped_at=COALESCE(stopped_at,NOW())
 FROM messages m WHERE d.message_id=m.id AND d.message_id=$1 AND m.user_id=$2 AND m.kind='live_location' AND chat_channel_visible(m.conversation_id,m.channel_id,$2) RETURNING m.conversation_id`, id, claims.UserID).Scan(&room)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "location not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot stop location")
		return
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), room), realtimeEvent{Type: "location.updated", ConversationID: room, MessageID: id})
	w.WriteHeader(204)
}

func (s *server) expireLiveLocations(ctx context.Context) error {
	_, err := s.db.Exec(ctx, `UPDATE message_structured_data d SET payload=NULL,stopped_at=COALESCE(stopped_at,NOW())
 FROM messages m WHERE d.message_id=m.id AND d.payload IS NOT NULL AND m.kind='live_location' AND `+liveInvalidSQL)
	return err
}
func (s *server) runLiveLocations(ctx context.Context) {
	tick := time.NewTicker(5 * time.Second)
	defer tick.Stop()
	for {
		if err := s.expireLiveLocations(ctx); err != nil {
			log.Printf("live location cleanup failed: %T", err)
		}
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
	}
}
