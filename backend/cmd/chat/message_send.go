package main

import (
	"context"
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

// Preserve existing fingerprints for old clients and bind silent to retries.
func withSilentFingerprint(base string, silent bool) string {
	if !silent {
		return base
	}
	digest := sha256.Sum256([]byte("silent:" + base))
	return hex.EncodeToString(digest[:])
}

func withMessageKindFingerprint(base, kind string) string {
	if kind == "" || kind == "text" {
		return base
	}
	digest := sha256.Sum256([]byte(kind + ":" + base))
	return hex.EncodeToString(digest[:])
}

// replyExistingMessage returns true once it wrote a response for an existing client ID.
func (s *server) replyExistingMessage(w http.ResponseWriter, r *http.Request, senderID, conversationID int64, clientID, text string, replyTo *int64, attachments []mediax.AttachmentInput, forwarded bool, channelID int64, storyID *int64, silent bool, expiresInSeconds int, forwardSourceID *int64, kind string) bool {
	var messageID int64
	var fingerprint *string
	var expired bool
	err := s.db.QueryRow(r.Context(), `
		SELECT id,request_fingerprint,COALESCE(expires_at<=statement_timestamp(),FALSE) FROM messages WHERE user_id=$1 AND client_id=$2
	`, senderID, clientID).Scan(&messageID, &fingerprint, &expired)
	if errors.Is(err, pgx.ErrNoRows) {
		return false
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot look up message retry")
		return true
	}
	if expired {
		httpx.Error(w, 410, "message expired")
		return true
	}
	m, err := s.loadMessage(r.Context(), messageID, senderID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "message not found")
		return true
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load message retry")
		return true
	}
	if fingerprint != nil {
		if *fingerprint != withMessageKindFingerprint(withForwardSourceFingerprint(withExpiryFingerprint(withSilentFingerprint(messageRequestFingerprintStory(conversationID, text, replyTo, attachments, forwarded, channelID, storyID), silent), expiresInSeconds), forwardSourceID), kind) {
			httpx.Error(w, http.StatusConflict, "client id was already used for another message")
			return true
		}
	} else if kind == "sticker" || kind == "sticker_vi" || forwardSourceID != nil || expiresInSeconds != 0 || m.Silent != silent || storyID != nil || m.ReplyToStoryID != nil || !sameMessageRequestForwarded(m, conversationID, text, replyTo, attachments, forwarded, channelID) {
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
		Kind                   string                   `json:"kind"`
		Text                   string                   `json:"text"`
		ClientID               string                   `json:"clientId"`
		ReplyToStoryID         *int64                   `json:"replyToStoryId"`
		ReplyToMessageID       *int64                   `json:"replyToMessageId"`
		Forwarded              bool                     `json:"forwarded"`
		ForwardSourceMessageID *int64                   `json:"forwardSourceMessageId"`
		Silent                 bool                     `json:"silent"`
		ExpiresInSeconds       int                      `json:"expiresInSeconds"`
		ChannelID              int64                    `json:"channelId"`
		Attachments            []mediax.AttachmentInput `json:"attachments"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	if body.ForwardSourceMessageID != nil && (!body.Forwarded || *body.ForwardSourceMessageID <= 0) {
		httpx.Error(w, 400, "invalid forwardSourceMessageId")
		return
	}
	// Older clients forward by sending the text and their own re-uploaded files
	// without naming the source. Those go through the checks of an ordinary send.
	fromSource := body.ForwardSourceMessageID != nil
	if !validMessageExpiry(body.ExpiresInSeconds) || (body.Forwarded && body.ExpiresInSeconds != 0) {
		httpx.Error(w, 400, "invalid message expiry")
		return
	}
	if body.ExpiresInSeconds != 0 && !s.messageExpiryEnabled {
		httpx.Error(w, 503, "message expiry not available")
		return
	}
	body.Text = strings.TrimSpace(body.Text)
	requestedText := body.Text
	requestedKind := body.Kind
	if requestedKind != "" && requestedKind != "text" && requestedKind != "sticker" && requestedKind != "sticker_vi" ||
		(requestedKind == "sticker" || requestedKind == "sticker_vi") && (!stickerSlugPattern.MatchString(body.Text) || len(body.Attachments) != 0 || body.ReplyToStoryID != nil || body.Forwarded || body.ForwardSourceMessageID != nil) {
		httpx.Error(w, 400, "invalid message kind")
		return
	}
	if body.ChannelID < 0 || (body.ChannelID > 0 && !s.groupChannelVisible(r.Context(), conversationID, body.ChannelID, claims.UserID)) {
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
	if body.ClientID != "" && s.replyExistingMessage(w, r, claims.UserID, conversationID, body.ClientID, requestedText, body.ReplyToMessageID, body.Attachments, body.Forwarded, body.ChannelID, body.ReplyToStoryID, body.Silent, body.ExpiresInSeconds, body.ForwardSourceMessageID, requestedKind) {
		return
	}
	if requestedKind == "sticker" || requestedKind == "sticker_vi" {
		var exists bool
		if err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM stickers st JOIN sticker_packs p ON p.id=st.pack_id WHERE st.slug=$1 AND st.is_active AND p.is_active)`, body.Text).Scan(&exists); err != nil {
			httpx.Error(w, 503, "cannot verify sticker")
			return
		}
		if !exists {
			httpx.Error(w, 400, "unknown sticker")
			return
		}
	}

	var attachments []mediax.Attachment
	var err error
	if !fromSource {
		// Another spelling of a path would take a different lock than its cleanup.
		for _, a := range body.Attachments {
			if !canonicalProfileAssetRef(strings.TrimSpace(a.StorageRef)) {
				httpx.Error(w, 400, "invalid attachment reference")
				return
			}
		}
		attachments, err = mediax.ValidateAttachments(r.Context(), s.storage, "chat", claims.UserID, body.Attachments, mediax.MaxChatAttachments)
		if err != nil {
			httpx.Error(w, 400, err.Error())
			return
		}
		if body.Text == "" && len(attachments) == 0 {
			httpx.Error(w, 400, "message text or attachment is required")
			return
		}
	}
	if body.ReplyToMessageID != nil {
		var replyConversationID int64
		if err := s.db.QueryRow(r.Context(), `
			SELECT m.conversation_id FROM active_chat_messages m WHERE m.id=$1 AND COALESCE(m.channel_id,0)=$3 AND chat_channel_visible(m.conversation_id,m.channel_id,$2) AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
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

	if body.ChannelID > 0 && !channelVisible(r.Context(), tx, conversationID, body.ChannelID, claims.UserID) {
		httpx.Error(w, 404, "channel not found")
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

	canMessage, err := directMessageAllowed(r.Context(), tx, conversationID, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot verify contact policy")
		return
	}
	if !canMessage {
		httpx.Error(w, 403, "direct contact unavailable")
		return
	}
	if fromSource {
		body.Text, body.Kind, attachments, err = s.loadForwardSource(r.Context(), tx, *body.ForwardSourceMessageID, claims.UserID, s.isChatLockUnlocked(r.Context(), claims), body.ChannelID)
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "forward source unavailable")
			return
		}
		if err != nil {
			httpx.Error(w, 503, "cannot verify forward source")
			return
		}
		if requestedText != "" && requestedText != strings.TrimSpace(body.Text) {
			httpx.Error(w, 409, "forward source changed")
			return
		}
		if len(body.Attachments) > 0 {
			if len(body.Attachments) != len(attachments) {
				httpx.Error(w, 409, "forward attachments changed")
				return
			}
			for i, a := range body.Attachments {
				if strings.TrimSpace(a.StorageRef) != attachments[i].StorageRef {
					httpx.Error(w, 409, "forward attachments changed")
					return
				}
			}
		}
		if body.Text == "" && len(attachments) == 0 {
			httpx.Error(w, 404, "forward source unavailable")
			return
		}
	}
	if err = checkExpiryMedia(r.Context(), tx, attachments); err != nil {
		if errors.Is(err, errExpiredMedia) {
			httpx.Error(w, 409, "expired attachment cannot be reused")
		} else {
			httpx.Error(w, 503, "cannot verify attachment")
		}
		return
	}
	if body.ReplyToStoryID != nil && !s.validateStoryReply(w, r, tx, conversationID, claims.UserID, *body.ReplyToStoryID) {
		return
	}

	m := message{
		Kind:             body.Kind,
		ReplyToStoryID:   body.ReplyToStoryID,
		ClientID:         body.ClientID,
		ConversationID:   conversationID,
		ChannelID:        body.ChannelID,
		SenderID:         claims.UserID,
		Sender:           claims.Username,
		ReplyToMessageID: body.ReplyToMessageID,
		Forwarded:        body.Forwarded,
		Silent:           body.Silent,
		Attachments:      attachments,
		Reactions:        []messageReaction{},
	}
	fingerprint := ""
	if body.ClientID != "" {
		fingerprint = withMessageKindFingerprint(withForwardSourceFingerprint(withExpiryFingerprint(withSilentFingerprint(messageRequestFingerprintStory(conversationID, requestedText, body.ReplyToMessageID, body.Attachments, body.Forwarded, body.ChannelID, body.ReplyToStoryID), body.Silent), body.ExpiresInSeconds), body.ForwardSourceMessageID), requestedKind)
	}
	if err := tx.QueryRow(r.Context(), "SELECT username,display_name FROM users WHERE id=$1", claims.UserID).Scan(&m.Sender, &m.SenderDisplayName); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load message sender")
		return
	}

	err = tx.QueryRow(r.Context(), `
		INSERT INTO messages(conversation_id,user_id,text,reply_to_message_id,client_id,request_fingerprint,channel_id,forwarded,reply_to_story_id,silent,expires_at,kind)
		VALUES($1,$2,$3,$4,NULLIF($5,''),NULLIF($6,''),NULLIF($7,0),$8,$9,$10,CASE WHEN $11::int=0 THEN NULL ELSE NOW()+$11::int*INTERVAL '1 second' END,COALESCE(NULLIF($12,''),'text'))
		ON CONFLICT (user_id,client_id) WHERE client_id IS NOT NULL DO NOTHING
		RETURNING id,text,created_at,expires_at`,
		conversationID, claims.UserID, body.Text, body.ReplyToMessageID, body.ClientID, fingerprint, body.ChannelID, body.Forwarded, body.ReplyToStoryID, body.Silent, body.ExpiresInSeconds, body.Kind,
	).Scan(&m.ID, &m.Text, &m.CreatedAt, &m.ExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		_ = tx.Rollback(r.Context())
		if !s.replyExistingMessage(w, r, claims.UserID, conversationID, body.ClientID, requestedText, body.ReplyToMessageID, body.Attachments, body.Forwarded, body.ChannelID, body.ReplyToStoryID, body.Silent, body.ExpiresInSeconds, body.ForwardSourceMessageID, requestedKind) {
			httpx.Error(w, http.StatusConflict, "message retry could not be resolved")
		}
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create message")
		return
	}

	if err := insertMessageAttachments(r.Context(), tx, m.ID, m.Attachments); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save message attachment")
		return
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
			SELECT u.username,u.display_name, CASE WHEN rm.deleted_at IS NOT NULL THEN '' WHEN rm.kind IN ('sticker','sticker_vi') THEN '[Sticker]' ELSE rm.text END
			FROM active_chat_messages rm
			JOIN users u ON u.id=rm.user_id
			WHERE rm.id=$1
		`, *m.ReplyToMessageID).Scan(&m.ReplyToSender, &m.ReplyToDisplayName, &m.ReplyToText)
	}

	memberIDs := s.channelRecipients(r.Context(), conversationID, body.ChannelID, s.memberIDs(r.Context(), conversationID))
	visibleIDs, visibilityErr := s.visibleRecipients(r.Context(), claims.UserID, memberIDs)
	if visibilityErr != nil {
		log.Printf("cannot filter message recipients: %v", visibilityErr)
		visibleIDs = []int64{claims.UserID} // Message persisted; never notify blocked peers on failure.
	}
	s.signChatAttachments(r.Context(), &m, claims.UserID)
	s.publishConversationEvent(r.Context(), visibleIDs, realtimeEvent{Type: "message", ConversationID: conversationID, Message: &m})
	s.notifyUnarchived(r.Context(), conversationID, unarchived)

	recipients := make([]int64, 0, len(visibleIDs))
	for _, uid := range visibleIDs {
		if uid != claims.UserID {
			recipients = append(recipients, uid)
		}
	}
	recipients = s.groupPushRecipients(r.Context(), conversationID, body.ChannelID, claims.UserID, recipients, body.Text)
	messageKey := "message"
	if m.ExpiresAt == nil && body.Text == "" && len(attachments) > 0 {
		switch attachments[0].Kind {
		case "image", "video", "audio":
			messageKey = "message." + attachments[0].Kind
		default:
			messageKey = "message.file"
		}
	}
	s.sendPushAsync(recipients, onesignalx.Notification{
		Title:      "ChatNet",
		MessageKey: messageKey,
		Silent:     m.Silent,
		URL:        fmt.Sprintf("https://chat.codelocal.cloud/?conversation=%d&message=%d", conversationID, m.ID),
		Data:       map[string]any{"type": "message", "conversationId": conversationID, "messageId": m.ID},
	})

	httpx.JSON(w, http.StatusCreated, m)
}

// A bounded five-row batch avoids the extra buffers of larger INSERTs.
func insertMessageAttachments(ctx context.Context, tx pgx.Tx, messageID int64, attachments []mediax.Attachment) error {
	position := 0
	for ; position+5 <= len(attachments); position += 5 {
		args := make([]any, 1, 31)
		args[0] = messageID
		for i, a := range attachments[position : position+5] {
			args = append(args, a.StorageRef, a.Name, a.ContentType, a.SizeBytes, a.Kind, position+i)
		}
		rows, err := tx.Query(ctx, `INSERT INTO message_attachments(message_id,storage_ref,original_name,content_type,size_bytes,kind,position)
			VALUES ($1,$2,$3,$4,$5,$6,$7),($1,$8,$9,$10,$11,$12,$13),($1,$14,$15,$16,$17,$18,$19),
			($1,$20,$21,$22,$23,$24,$25),($1,$26,$27,$28,$29,$30,$31) RETURNING id,position`, args...)
		if err != nil {
			return err
		}
		var seen [5]bool
		count := 0
		for rows.Next() {
			var id int64
			var savedPosition int
			if err := rows.Scan(&id, &savedPosition); err != nil {
				rows.Close()
				return err
			}
			i := savedPosition - position
			if i < 0 || i >= len(seen) || seen[i] {
				rows.Close()
				return errors.New("invalid saved attachment position")
			}
			seen[i] = true
			count++
			attachments[savedPosition].ID = id
		}
		rows.Close()
		if err := rows.Err(); err != nil {
			return err
		}
		if count != len(seen) {
			return errors.New("missing saved attachment")
		}
	}
	for ; position < len(attachments); position++ {
		a := &attachments[position]
		if err := tx.QueryRow(ctx, `INSERT INTO message_attachments(
			message_id,storage_ref,original_name,content_type,size_bytes,kind,position
		) VALUES($1,$2,$3,$4,$5,$6,$7) RETURNING id`, messageID, a.StorageRef, a.Name, a.ContentType, a.SizeBytes, a.Kind, position).Scan(&a.ID); err != nil {
			return err
		}
	}
	return nil
}
