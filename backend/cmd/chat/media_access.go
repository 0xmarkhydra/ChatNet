package main

import (
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"io"
	"log"
	"mime"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/httpx"
)

// This is a per-viewer app capability, NOT a raw S3 URL. Authorization is
// rechecked against PostgreSQL on every GET, including Range requests.
const mediaTicketTTL = time.Hour

func (s *server) mediaTicket(ctx context.Context, id, viewerID int64) string {
	return s.chatMediaTicket(ctx, "chat-media", "", id, viewerID)
}
func (s *server) channelAvatarTicket(ctx context.Context, id, viewerID int64) string {
	return s.chatMediaTicket(ctx, "chat-channel-avatar", "", id, viewerID) + "&kind=channel-avatar"
}

// chatMediaTicket signs a URL for one purpose, so a ticket for one kind of
// media cannot open another. A ticket made for the viewer's own request also
// names that session, because locked chats open per session.
func (s *server) chatMediaTicket(ctx context.Context, purpose, path string, id, viewerID int64) string {
	expiry := time.Now().UTC().Add(mediaTicketTTL).Unix()
	session, suffix := "", ""
	if claims, ok := authx.ClaimsFromContext(ctx); ok && claims.UserID == viewerID && claims.SessionID != "" {
		session = authx.ChatLockSession(claims.SessionID)
		suffix = "&session=" + session
	}
	signature := mediaTicketSignature(s.jwtSecret, purpose, id, viewerID, expiry, session)
	origin := strings.TrimRight(config.Env("MEDIA_PUBLIC_ORIGIN", "https://api-chat.codelocal.cloud"), "/")
	return fmt.Sprintf("%s/api/media/chat/%s%d?viewer=%d&expires=%d&sig=%s%s", origin, path, id, viewerID, expiry, hex.EncodeToString(signature), suffix)
}

func (s *server) verifyMediaTicket(id int64, query url.Values) (int64, bool) {
	return s.verifyChatMediaTicket("chat-media", id, query)
}

func (s *server) verifyChatMediaTicket(purpose string, id int64, query url.Values) (int64, bool) {
	one := func(name string) string {
		values := query[name]
		if len(values) != 1 {
			return ""
		}
		return values[0]
	}
	viewer, err := strconv.ParseInt(one("viewer"), 10, 64)
	if err != nil || viewer <= 0 || id <= 0 {
		return 0, false
	}
	expiry, err := strconv.ParseInt(one("expires"), 10, 64)
	now := time.Now().UTC().Unix()
	if err != nil || expiry <= now || expiry > now+int64(mediaTicketTTL.Seconds())+1 {
		return 0, false
	}
	if len(query["session"]) > 1 {
		return 0, false
	}
	provided, err := hex.DecodeString(one("sig"))
	if err != nil {
		return 0, false
	}
	// Tickets signed before a JWT secret rotation stay valid until they expire.
	for _, secret := range authx.VerificationSecrets(s.jwtSecret) {
		if hmac.Equal(provided, mediaTicketSignature(secret, purpose, id, viewer, expiry, one("session"))) {
			return viewer, true
		}
	}
	return 0, false
}

func mediaTicketSignature(secret, purpose string, id, viewerID, expiry int64, session string) []byte {
	mac := hmac.New(sha256.New, []byte("media-access-v1:"+secret))
	_, _ = fmt.Fprintf(mac, "%s:%d:%d:%d", purpose, id, viewerID, expiry)
	if session != "" {
		_, _ = fmt.Fprintf(mac, ":%s", session)
	}
	return mac.Sum(nil)
}

// Any denied, removed, recalled or blocked attachment fails closed.
// Direct conversations additionally refuse access if the other peer is blocked.
const mediaAccessSQL = `
 SELECT ma.storage_ref, ma.content_type, ma.original_name, ma.kind, (cm.locked_at IS NOT NULL)
 FROM message_attachments ma
 JOIN active_chat_messages m ON m.id=ma.message_id AND m.deleted_at IS NULL
 JOIN conversations c ON c.id=m.conversation_id
 JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
 WHERE ma.id=$1 AND chat_channel_visible(m.conversation_id,m.channel_id,$2)
   AND NOT EXISTS (
    SELECT 1 FROM user_blocks b WHERE
      (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR
      (b.blocked_id=$2 AND b.blocker_id=m.user_id)
   )
   AND (c.type<>'direct' OR NOT EXISTS (
    SELECT 1 FROM conversation_members peer
    JOIN user_blocks b ON
      (b.blocker_id=$2 AND b.blocked_id=peer.user_id) OR
      (b.blocked_id=$2 AND b.blocker_id=peer.user_id)
    WHERE peer.conversation_id=c.id AND peer.user_id<>$2
   ))
`

func (s *server) serveChatMedia(w http.ResponseWriter, r *http.Request) {
	if r.URL.Query().Get("kind") == "channel-avatar" {
		s.servePrivateChannelAvatar(w, r)
		return
	}
	w.Header().Set("Cache-Control", "private, no-store, max-age=0")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || id <= 0 {
		httpx.Error(w, http.StatusNotFound, "media not found")
		return
	}
	viewer, valid := s.verifyMediaTicket(id, r.URL.Query())
	if !valid {
		httpx.Error(w, http.StatusForbidden, "media link expired or invalid")
		return
	}
	var storageRef, contentType, name, kind string
	var locked bool
	if err = s.db.QueryRow(r.Context(), mediaAccessSQL, id, viewer).Scan(&storageRef, &contentType, &name, &kind, &locked); err != nil {
		var private bool
		_ = s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM message_attachments a JOIN messages m ON m.id=a.message_id JOIN group_channels gc ON gc.id=m.channel_id WHERE a.id=$1 AND gc.private)`, id).Scan(&private)
		if private {
			httpx.Error(w, 404, "media not found")
			return
		}
		httpx.Error(w, http.StatusForbidden, "media access revoked or unavailable")
		return
	}
	if locked && !authx.ChatLockUnlocked(r.Context(), s.redis, viewer, r.URL.Query().Get("session")) {
		httpx.JSON(w, http.StatusLocked, map[string]any{"error": "chat_locked"})
		return
	}
	if s.storage == nil || !s.storage.Configured() {
		httpx.Error(w, http.StatusServiceUnavailable, "media storage unavailable")
		return
	}
	// Limit Range input before making an upstream request. S3 handles byte bounds.
	byteRange := strings.TrimSpace(r.Header.Get("Range"))
	if len(byteRange) > 128 || (byteRange != "" && (!strings.HasPrefix(byteRange, "bytes=") || strings.Contains(byteRange, ","))) {
		httpx.Error(w, http.StatusRequestedRangeNotSatisfiable, "invalid range")
		return
	}
	resp, err := s.storage.Open(r.Context(), storageRef, byteRange)
	if err != nil {
		log.Printf("chat media fetch failed: %v", err)
		httpx.Error(w, http.StatusBadGateway, "media unavailable")
		return
	}
	defer resp.Body.Close()
	if kind == "file" {
		w.Header().Set("Content-Disposition", mime.FormatMediaType("attachment", map[string]string{"filename": name}))
	}
	w.Header().Set("Content-Type", contentType)
	for _, header := range []string{"Content-Length", "Content-Range", "Accept-Ranges", "ETag"} {
		if value := resp.Header.Get(header); value != "" {
			w.Header().Set(header, value)
		}
	}
	w.WriteHeader(resp.StatusCode)
	if _, err := io.Copy(w, resp.Body); err != nil && r.Context().Err() == nil {
		log.Printf("chat media stream interrupted: %v", err)
	}
}

func (s *server) signChatAttachments(ctx context.Context, message *message, viewerID int64) {
	if message == nil {
		return
	}
	for i := range message.Attachments {
		item := &message.Attachments[i]
		// An attachment without a persisted ID must never receive a download URL.
		item.URL = ""
		if item.ID > 0 {
			item.URL = s.mediaTicket(ctx, item.ID, viewerID)
		}
	}
}

func (s *server) servePrivateChannelAvatar(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private,no-store,max-age=0")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	id, e := strconv.ParseInt(r.PathValue("id"), 10, 64)
	viewer, ok := s.verifyChatMediaTicket("chat-channel-avatar", id, r.URL.Query())
	if e != nil || !ok {
		httpx.Error(w, 404, "image not found")
		return
	}
	var ref string
	var locked bool
	e = s.db.QueryRow(r.Context(), `SELECT gc.avatar_ref,(cm.locked_at IS NOT NULL) FROM group_channels gc
 JOIN conversation_members cm ON cm.conversation_id=gc.conversation_id AND cm.user_id=$2
 WHERE gc.id=$1 AND gc.private AND gc.avatar_ref<>'' AND chat_channel_visible(gc.conversation_id,gc.id,$2)`, id, viewer).Scan(&ref, &locked)
	if e != nil {
		httpx.Error(w, 404, "image not found")
		return
	}
	if locked && !authx.ChatLockUnlocked(r.Context(), s.redis, viewer, r.URL.Query().Get("session")) {
		httpx.Error(w, 423, "chat_locked")
		return
	}
	if s.storage == nil || !s.storage.Configured() {
		httpx.Error(w, 503, "media storage unavailable")
		return
	}
	resp, e := s.storage.Open(r.Context(), ref, "")
	if e != nil {
		httpx.Error(w, 502, "image unavailable")
		return
	}
	defer resp.Body.Close()
	content := resp.Header.Get("Content-Type")
	if content != "image/png" && content != "image/jpeg" && content != "image/webp" && content != "image/gif" {
		httpx.Error(w, 415, "image unavailable")
		return
	}
	w.Header().Set("Content-Type", content)
	if size := resp.Header.Get("Content-Length"); size != "" {
		w.Header().Set("Content-Length", size)
	}
	w.WriteHeader(resp.StatusCode)
	_, _ = io.Copy(w, resp.Body)
}
