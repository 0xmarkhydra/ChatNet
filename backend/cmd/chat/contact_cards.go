package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

func (s *server) registerContactCards(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("POST /api/conversations/{id}/contact-cards", wrap(s.createContactCard))
	mux.Handle("GET /api/messages/{id}/contact-card", wrap(s.getContactCard))
	mux.Handle("GET /api/messages/{id}/contact-card/avatar", wrap(s.getContactCardAvatar))
}

type contactCardInput struct {
	UserID   int64  `json:"userId"`
	ClientID string `json:"clientId"`
}
type contactCardState struct {
	MessageID   int64      `json:"messageId"`
	Available   bool       `json:"available"`
	UserID      *int64     `json:"userId,omitempty"`
	Username    *string    `json:"username,omitempty"`
	DisplayName *string    `json:"displayName,omitempty"`
	AvatarSet   bool       `json:"avatarSet,omitempty"`
	AvatarURL   string     `json:"avatarUrl,omitempty"`
	UpdatedAt   *time.Time `json:"updatedAt,omitempty"`
}

func (s *server) createContactCard(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	room, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in contactCardInput
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || in.UserID < 1 || in.ClientID == "" || !validClientID(in.ClientID) {
		httpx.Error(w, 400, "invalid contact card")
		return
	}
	if !s.isMember(ctx, room, claims.UserID) {
		httpx.Error(w, 403, "not a conversation member")
		return
	}
	if s.rejectIfConversationLocked(w, r, room, claims) || !s.allowDirectConversation(w, r, room, claims.UserID) {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot send contact card")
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
	if err = lockFollowPair(ctx, tx, claims.UserID, in.UserID); err != nil {
		httpx.Error(w, 503, "cannot verify contact")
		return
	}
	var target int64
	err = tx.QueryRow(ctx, `SELECT u.id FROM users u WHERE u.id=$1 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocked_id=$2 AND b.blocker_id=u.id)) FOR SHARE OF u`, in.UserID, claims.UserID).Scan(&target)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "contact unavailable")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot verify contact")
		return
	}
	digest := sha256.Sum256([]byte(fmt.Sprintf("contact-card:%d:%d", room, target)))
	fingerprint := hex.EncodeToString(digest[:])
	var id int64
	err = tx.QueryRow(ctx, `INSERT INTO messages(conversation_id,user_id,text,kind,client_id,request_fingerprint)
 VALUES($1,$2,'Contact card','contact_card',$3,$4) ON CONFLICT(user_id,client_id) WHERE client_id IS NOT NULL DO NOTHING RETURNING id`, room, claims.UserID, in.ClientID, fingerprint).Scan(&id)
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
		httpx.Error(w, 503, "cannot send contact card")
		return
	}
	var unarchived []int64
	if fresh {
		if _, err = tx.Exec(ctx, "INSERT INTO message_structured_data(message_id,payload) VALUES($1,jsonb_build_object('userId',$2::bigint))", id, target); err != nil {
			httpx.Error(w, 503, "cannot save contact card")
			return
		}
		unarchived, err = unarchiveForMessage(ctx, tx, room, claims.UserID, 0)
		if err != nil {
			httpx.Error(w, 503, "cannot send contact card")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "cannot send contact card")
		return
	}
	msg, err := s.loadMessage(ctx, id, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load contact card")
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

// A card contains only a user ID. Read identity and avatar permission on every
// view. Deleted/blocked targets have exactly the same unavailable representation.
func (s *server) loadContactCard(ctx context.Context, id int64, claims *authx.Claims) (contactCardState, string, error) {
	result := contactCardState{MessageID: id}
	var ref string
	err := s.db.QueryRow(ctx, `SELECT u.id,u.username,u.display_name,COALESCE(u.avatar_ref,''),u.profile_updated_at
 FROM message_structured_data d JOIN active_chat_messages m ON m.id=d.message_id
 JOIN conversations c ON c.id=m.conversation_id
 JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
 LEFT JOIN users u ON u.id=(d.payload->>'userId')::bigint
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocked_id=$2 AND b.blocker_id=u.id))
 WHERE m.id=$1 AND m.kind='contact_card' AND m.deleted_at IS NULL AND m.id>cm.cleared_through_message_id
 AND (cm.locked_at IS NULL OR $3::boolean) AND (c.saved_owner_id IS NULL OR c.saved_owner_id=$2)
 AND (m.channel_id IS NULL OR EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.deleted_at IS NULL))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))
 AND (c.type<>'direct' OR NOT EXISTS(SELECT 1 FROM conversation_members peer JOIN user_blocks b ON
 (b.blocker_id=$2 AND b.blocked_id=peer.user_id) OR (b.blocked_id=$2 AND b.blocker_id=peer.user_id)
 WHERE peer.conversation_id=c.id AND peer.user_id<>$2))`, id, claims.UserID, s.isChatLockUnlocked(ctx, claims)).Scan(&result.UserID, &result.Username, &result.DisplayName, &ref, &result.UpdatedAt)
	if err != nil {
		return result, "", err
	}
	result.Available = result.UserID != nil
	result.AvatarSet = result.Available && ref != ""
	if result.AvatarSet {
		result.AvatarURL = fmt.Sprintf("/api/messages/%d/contact-card/avatar", id)
	}
	return result, ref, nil
}
func (s *server) getContactCard(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	result, _, err := s.loadContactCard(r.Context(), id, claims)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "contact card not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load contact card")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, result)
}
func (s *server) getContactCardAvatar(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	result, ref, err := s.loadContactCard(r.Context(), id, claims)
	if err != nil || !result.AvatarSet {
		httpx.Error(w, 404, "avatar unavailable")
		return
	}
	if !s.storage.Configured() || !s.storage.Owns(ref, "profile", *result.UserID) {
		httpx.Error(w, 404, "avatar unavailable")
		return
	}
	resp, err := s.storage.Open(r.Context(), ref, "")
	if err != nil {
		httpx.Error(w, 404, "avatar unavailable")
		return
	}
	defer resp.Body.Close()
	contentType := resp.Header.Get("Content-Type")
	if !strings.HasPrefix(strings.ToLower(contentType), "image/") {
		httpx.Error(w, 404, "avatar unavailable")
		return
	}
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	w.Header().Set("Content-Type", contentType)
	w.WriteHeader(200)
	_, _ = io.Copy(w, resp.Body)
}
