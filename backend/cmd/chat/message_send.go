package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"net/http"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5"
)

func validClientID(id string) bool {
	return len(id) <= 64 && strings.IndexFunc(id, func(c rune) bool {
		return !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == '-')
	}) < 0
}

// messageRequestFingerprint is computed from the *original* validated request,
// not the mutable message row. An edit/recall cannot turn a valid retry into 409.
func messageRequestFingerprint(conversationID int64, text string, replyTo *int64, attachments []mediax.AttachmentInput, channelIDs ...int64) string {
	refs := make([]string, 0, len(attachments))
	for _, attachment := range attachments {
		refs = append(refs, strings.TrimSpace(attachment.StorageRef))
	}
	var channelID int64
	if len(channelIDs) > 0 {
		channelID = channelIDs[0]
	}
	payload, _ := json.Marshal(struct {
		ConversationID int64    `json:"conversationId"`
		Text           string   `json:"text"`
		ReplyTo        *int64   `json:"replyTo"`
		StorageRefs    []string `json:"storageRefs"`
		ChannelID      int64    `json:"channelId,omitempty"`
	}{conversationID, text, replyTo, refs, channelID})
	digest := sha256.Sum256(payload)
	return hex.EncodeToString(digest[:])
}

// The forwarded flag is part of the immutable request identity. Keep the
// original signature for callers validating ordinary chat messages.
func sameMessageRequest(m message, conversationID int64, text string, replyTo *int64, attachments []mediax.AttachmentInput, channelIDs ...int64) bool {
	var channelID int64
	if len(channelIDs) > 0 {
		channelID = channelIDs[0]
	}
	if m.ChannelID != channelID {
		return false
	}
	if m.ConversationID != conversationID || m.Text != text || len(m.Attachments) != len(attachments) {
		return false
	}
	if (m.ReplyToMessageID == nil) != (replyTo == nil) {
		return false
	}
	if replyTo != nil && *m.ReplyToMessageID != *replyTo {
		return false
	}
	for i, item := range attachments {
		if m.Attachments[i].StorageRef != strings.TrimSpace(item.StorageRef) {
			return false
		}
	}
	return true
}

func sameMessageRequestForwarded(m message, conversationID int64, text string, replyTo *int64, attachments []mediax.AttachmentInput, forwarded bool, channelID int64) bool {
	return m.Forwarded == forwarded && sameMessageRequest(m, conversationID, text, replyTo, attachments, channelID)
}

// Preserve the existing SHA-256 digest for ordinary sends and retries.
func messageRequestFingerprintForwarded(conversationID int64, text string, replyTo *int64, attachments []mediax.AttachmentInput, forwarded bool, channelID int64) string {
	base := messageRequestFingerprint(conversationID, text, replyTo, attachments, channelID)
	if !forwarded {
		return base
	}
	digest := sha256.Sum256([]byte("forwarded:" + base))
	return hex.EncodeToString(digest[:])
}

// replyExistingMessage returns true once it wrote a response for an existing client ID.
func (s *server) replyExistingMessage(w http.ResponseWriter, r *http.Request, senderID, conversationID int64, clientID, text string, replyTo *int64, attachments []mediax.AttachmentInput, forwarded bool, channelID int64, storyID *int64) bool {
	var messageID int64
	var fingerprint *string
	err := s.db.QueryRow(r.Context(), `
		SELECT id,request_fingerprint FROM messages WHERE user_id=$1 AND client_id=$2
	`, senderID, clientID).Scan(&messageID, &fingerprint)
	if errors.Is(err, pgx.ErrNoRows) {
		return false
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot look up message retry")
		return true
	}
	m, err := s.loadMessage(r.Context(), messageID, senderID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load message retry")
		return true
	}
	if fingerprint != nil {
		if *fingerprint != messageRequestFingerprintStory(conversationID, text, replyTo, attachments, forwarded, channelID, storyID) {
			httpx.Error(w, http.StatusConflict, "client id was already used for another message")
			return true
		}
	} else if storyID != nil || m.ReplyToStoryID != nil || !sameMessageRequestForwarded(m, conversationID, text, replyTo, attachments, forwarded, channelID) {
		// Compatibility for rows created before the additive fingerprint migration.
		httpx.Error(w, http.StatusConflict, "client id was already used for another message")
		return true
	}
	httpx.JSON(w, http.StatusOK, m)
	return true
}

func (s *server) createMessage(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	conversationID, ok := parseID(w, r.PathValue("id"))
	if !ok || !s.isMember(r.Context(), conversationID, claims.UserID) {
		if ok {
			httpx.Error(w, http.StatusForbidden, "not a conversation member")
		}
		return
	}
	if s.rejectIfConversationLocked(w, r, conversationID, claims) {
		return
	}
	if !s.allowDirectConversation(w, r, conversationID, claims.UserID) {
		return
	}

	var body struct {
		Text             string                   `json:"text"`
		ClientID         string                   `json:"clientId"`
		ReplyToStoryID   *int64                   `json:"replyToStoryId"`
		ReplyToMessageID *int64                   `json:"replyToMessageId"`
		Forwarded        bool                     `json:"forwarded"`
		ChannelID        int64                    `json:"channelId"`
		Attachments      []mediax.AttachmentInput `json:"attachments"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	body.Text = strings.TrimSpace(body.Text)
	if body.ChannelID < 0 || (body.ChannelID > 0 && !s.groupChannelExists(r.Context(), conversationID, body.ChannelID)) {
		httpx.Error(w, 404, "channel not found")
		return
	}
	if !validClientID(body.ClientID) {
		httpx.Error(w, http.StatusBadRequest, "invalid client id")
		return
	}
	if len(body.Text) > 4000 {
		httpx.Error(w, http.StatusBadRequest, "text must be <= 4000 characters")
		return
	}
	if body.ReplyToStoryID != nil && (*body.ReplyToStoryID <= 0 || body.ReplyToMessageID != nil || body.ChannelID != 0 || body.Forwarded || body.Text == "" || body.ClientID == "" || len(body.Attachments) != 0) {
		httpx.Error(w, http.StatusBadRequest, "invalid story reply")
		return
	}
	if body.ClientID != "" && s.replyExistingMessage(w, r, claims.UserID, conversationID, body.ClientID, body.Text, body.ReplyToMessageID, body.Attachments, body.Forwarded, body.ChannelID, body.ReplyToStoryID) {
		return
	}

	attachments, err := mediax.ValidateAttachments(
		r.Context(),
		s.storage,
		"chat",
		claims.UserID,
		body.Attachments,
		mediax.MaxChatAttachments,
	)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	if body.Text == "" && len(attachments) == 0 {
		httpx.Error(w, http.StatusBadRequest, "message text or attachment is required")
		return
	}
	if body.ReplyToMessageID != nil {
		var replyConversationID int64
		if err := s.db.QueryRow(r.Context(), `
			SELECT m.conversation_id FROM messages m WHERE m.id=$1 AND COALESCE(m.channel_id,0)=$3 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
			  (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))
		`, *body.ReplyToMessageID, claims.UserID, body.ChannelID).Scan(&replyConversationID); err != nil || replyConversationID != conversationID {
			httpx.Error(w, http.StatusBadRequest, "invalid reply message")
			return
		}
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create message")
		return
	}
	defer tx.Rollback(r.Context())
	if !s.guardPlaintextDuringMLS(w, r, tx, conversationID) {
		return
	}

	// Lock active membership until the message commits. A group removal cannot
	// race a slow S3 validation and leave a message sent after removal.
	var membership int64
	if err := tx.QueryRow(r.Context(), `
		SELECT conversation_id FROM conversation_members
		WHERE conversation_id=$1 AND user_id=$2 FOR SHARE
	`, conversationID, claims.UserID).Scan(&membership); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusForbidden, "not a conversation member")
		} else {
			httpx.Error(w, http.StatusInternalServerError, "cannot verify conversation membership")
		}
		return
	}

	allowed, err := groupSendAllowed(r.Context(), tx, conversationID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot verify send permission")
		return
	}
	if !allowed {
		httpx.Error(w, http.StatusForbidden, "group send permission required")
		return
	}

	if body.ReplyToStoryID != nil && !s.validateStoryReply(w, r, tx, conversationID, claims.UserID, *body.ReplyToStoryID) {
		return
	}

	m := message{
		ReplyToStoryID:   body.ReplyToStoryID,
		ClientID:         body.ClientID,
		ConversationID:   conversationID,
		ChannelID:        body.ChannelID,
		SenderID:         claims.UserID,
		Sender:           claims.Username,
		ReplyToMessageID: body.ReplyToMessageID,
		Forwarded:        body.Forwarded,
		Attachments:      attachments,
		Reactions:        []messageReaction{},
	}
	fingerprint := ""
	if body.ClientID != "" {
		fingerprint = messageRequestFingerprintStory(conversationID, body.Text, body.ReplyToMessageID, body.Attachments, body.Forwarded, body.ChannelID, body.ReplyToStoryID)
	}
	if err := tx.QueryRow(r.Context(), "SELECT username,display_name FROM users WHERE id=$1", claims.UserID).Scan(&m.Sender, &m.SenderDisplayName); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load message sender")
		return
	}

	err = tx.QueryRow(r.Context(), `
		INSERT INTO messages(conversation_id,user_id,text,reply_to_message_id,client_id,request_fingerprint,channel_id,forwarded,reply_to_story_id)
		VALUES($1,$2,$3,$4,NULLIF($5,''),NULLIF($6,''),NULLIF($7,0),$8,$9)
		ON CONFLICT (user_id,client_id) WHERE client_id IS NOT NULL DO NOTHING
		RETURNING id,text,created_at`,
		conversationID, claims.UserID, body.Text, body.ReplyToMessageID, body.ClientID, fingerprint, body.ChannelID, body.Forwarded, body.ReplyToStoryID,
	).Scan(&m.ID, &m.Text, &m.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		_ = tx.Rollback(r.Context())
		if !s.replyExistingMessage(w, r, claims.UserID, conversationID, body.ClientID, body.Text, body.ReplyToMessageID, body.Attachments, body.Forwarded, body.ChannelID, body.ReplyToStoryID) {
			httpx.Error(w, http.StatusConflict, "message retry could not be resolved")
		}
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create message")
		return
	}

	for position, attachment := range attachments {
		var savedID int64
		if err := tx.QueryRow(r.Context(), `
			INSERT INTO message_attachments(
				message_id,storage_ref,original_name,content_type,size_bytes,kind,position
			) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`,
			m.ID,
			attachment.StorageRef,
			attachment.Name,
			attachment.ContentType,
			attachment.SizeBytes,
			attachment.Kind,
			position,
		).Scan(&savedID); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot save message attachment")
			return
		}
		m.Attachments[position].ID = savedID
	}

	unarchived, err := unarchiveForMessage(r.Context(), tx, conversationID, claims.UserID, body.ChannelID)
	if err != nil {
		httpx.Error(w, 500, "cannot update conversation archive")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save message")
		return
	}
	if m.ReplyToMessageID != nil {
		_ = s.db.QueryRow(r.Context(), `
			SELECT u.username,u.display_name, CASE WHEN rm.deleted_at IS NULL THEN rm.text ELSE '' END
			FROM messages rm
			JOIN users u ON u.id=rm.user_id
			WHERE rm.id=$1
		`, *m.ReplyToMessageID).Scan(&m.ReplyToSender, &m.ReplyToDisplayName, &m.ReplyToText)
	}

	memberIDs := s.memberIDs(r.Context(), conversationID)
	visibleIDs, visibilityErr := s.visibleRecipients(r.Context(), claims.UserID, memberIDs)
	if visibilityErr != nil {
		log.Printf("cannot filter message recipients: %v", visibilityErr)
		visibleIDs = []int64{claims.UserID} // Message persisted; never notify blocked peers on failure.
	}
	s.signChatAttachments(&m, claims.UserID)
	s.publishConversationEvent(r.Context(), visibleIDs, realtimeEvent{Type: "message", ConversationID: conversationID, Message: &m})
	s.notifyUnarchived(r.Context(), conversationID, unarchived)

	recipients := make([]int64, 0, len(visibleIDs))
	for _, uid := range visibleIDs {
		if uid != claims.UserID {
			recipients = append(recipients, uid)
		}
	}
	recipients = s.groupPushRecipients(r.Context(), conversationID, body.ChannelID, claims.UserID, recipients, body.Text)
	notificationBody := "Bạn có một tin nhắn mới."
	if body.Text == "" && len(attachments) > 0 {
		notificationBody = "Bạn nhận được " + mediax.PreviewLabel(attachments[0].Kind) + "."
	}
	s.sendPushAsync(recipients, onesignalx.Notification{
		Title: "ChatNet",
		Body:  notificationBody,
		URL:   fmt.Sprintf("https://chat.codelocal.cloud/?conversation=%d&message=%d", conversationID, m.ID),
		Data:  map[string]any{"type": "message", "conversationId": conversationID, "messageId": m.ID},
	})

	httpx.JSON(w, http.StatusCreated, m)
}
