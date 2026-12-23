package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5"
)

// This endpoint allows clients to detect whether the deployed chat service
// supports persistent group avatars before uploading bytes to object storage.
// Older deployments return 404, avoiding orphan S3 objects.
func (s *server) groupAvatarCapability(w http.ResponseWriter, r *http.Request) {
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, http.StatusUnauthorized, "authentication required")
		return
	}
	groupID, valid := parseID(w, r.PathValue("id"))
	if !valid {
		return
	}
	role, settings, err := s.groupGovernance(r.Context(), groupID, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusNotFound, "group not found")
		return
	}
	if !groupPermission(role, settings, "edit") {
		httpx.Error(w, http.StatusForbidden, "group edit permission required")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]bool{"canUpdateAvatar": true})
}

// Group photos use the verified S3 profile image upload pipeline.
// The stored image is readable only to group members through signed URLs.
type groupAvatarUpdate struct {
	Attachment *mediax.AttachmentInput `json:"attachment"`
}

func (s *server) updateGroupAvatar(w http.ResponseWriter, r *http.Request) {
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, http.StatusUnauthorized, "authentication required")
		return
	}
	groupID, valid := parseID(w, r.PathValue("id"))
	if !valid {
		return
	}
	role, settings, err := s.groupGovernance(r.Context(), groupID, claims.UserID)
	if err != nil || !groupPermission(role, settings, "edit") {
		httpx.Error(w, http.StatusForbidden, "group edit permission required")
		return
	}

	var body groupAvatarUpdate
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid image request")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update image")
		return
	}
	defer tx.Rollback(r.Context())
	role, settings, err = groupGovernanceTx(r.Context(), tx, groupID, claims.UserID, true)
	if err != nil || !groupPermission(role, settings, "edit") {
		httpx.Error(w, http.StatusForbidden, "group edit permission required")
		return
	}

	storageRef, err := s.validateProfileImage(r.Context(), tx, claims.UserID, body.Attachment, "group avatar")
	if err != nil {
		profileImageError(w, err)
		return
	}
	tag, err := tx.Exec(r.Context(), `UPDATE conversations SET group_avatar_ref=$1 WHERE id=$2 AND type='group'`, storageRef, groupID)
	if err != nil || tag.RowsAffected() == 0 {
		status := http.StatusInternalServerError
		if err == nil {
			status = http.StatusNotFound
		}
		httpx.Error(w, status, "group or channel not found")
		return
	}
	if err := writeGroupAudit(r.Context(), tx, groupID, claims.UserID, "group.avatar.updated", nil,
		map[string]any{"removed": storageRef == ""}); err != nil {
		httpx.Error(w, 500, "cannot record image update")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot save image")
		return
	}
	url := ""
	if storageRef != "" && s.storage != nil && s.storage.Configured() {
		url, _ = s.storage.SignedGetURL(storageRef, time.Hour)
	}
	s.publishConversationEvent(r.Context(), s.memberIDs(r.Context(), groupID),
		realtimeEvent{Type: "conversation.updated", ConversationID: groupID})
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]any{
		"conversationId": groupID, "avatarUrl": url,
		"avatarSet": storageRef != "",
	})
}

// All profile-scope image writers serialize validation and persistence against
// failed-create cleanup of the same object. Validate inside the lock so a
// request cannot attach a reference deleted after an earlier HEAD request.
func lockProfileAsset(ctx context.Context, tx pgx.Tx, ref string) error {
	_, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended('chatnet:profile-asset:'||$1::text,0))", ref)
	return err
}

var errProfileAssetLock = errors.New("cannot lock profile asset")

// The object store's URL encoder collapses empty path segments. Never accept
// equivalent spellings that could bypass a reference lock or cleanup check.
func canonicalProfileAssetRef(ref string) bool {
	if !strings.HasPrefix(ref, "s3://") {
		return false
	}
	for _, segment := range strings.Split(strings.TrimPrefix(ref, "s3://"), "/") {
		if segment == "" || segment == "." || segment == ".." {
			return false
		}
	}
	return true
}

func (s *server) validateProfileImage(ctx context.Context, tx pgx.Tx, user int64, in *mediax.AttachmentInput, label string) (string, error) {
	if in == nil {
		return "", nil
	}
	ref := strings.TrimSpace(in.StorageRef)
	if !canonicalProfileAssetRef(ref) {
		return "", errors.New("invalid image reference")
	}
	if err := lockProfileAsset(ctx, tx, ref); err != nil {
		return "", errProfileAssetLock
	}
	items, err := mediax.ValidateAttachments(ctx, s.storage, "profile", user, []mediax.AttachmentInput{*in}, 1)
	if err != nil {
		return "", err
	}
	if len(items) != 1 || items[0].Kind != "image" {
		return "", errors.New(label + " must be an image")
	}
	return items[0].StorageRef, nil
}
func profileImageError(w http.ResponseWriter, err error) {
	if errors.Is(err, errProfileAssetLock) {
		httpx.Error(w, 503, err.Error())
		return
	}
	httpx.Error(w, 400, err.Error())
}

func (s *server) cleanupFailedGroupAvatar(owner int64, ref string) {
	ref = strings.TrimSpace(ref)
	if !canonicalProfileAssetRef(ref) || !s.storage.Configured() || !s.storage.Owns(ref, "profile", owner) {
		return
	}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		log.Print("failed group avatar cleanup unavailable")
		return
	}
	defer tx.Rollback(ctx)
	if err = lockProfileAsset(ctx, tx, ref); err != nil {
		log.Print("failed group avatar cleanup lock unavailable")
		return
	}
	var referenced bool
	// Conservatively recognize historical path aliases as references as well.
	err = tx.QueryRow(ctx, `WITH refs(ref) AS (
 SELECT avatar_ref FROM users UNION ALL SELECT cover_ref FROM users
 UNION ALL SELECT group_avatar_ref FROM conversations
 UNION ALL SELECT avatar_ref FROM group_channels
 UNION ALL SELECT group_snapshot->>'avatarRef' FROM feed_reports WHERE target_type='community'
 UNION ALL SELECT storage_ref FROM message_attachments
 UNION ALL SELECT storage_ref FROM post_attachments
 UNION ALL SELECT storage_ref FROM stories)
 SELECT EXISTS(SELECT 1 FROM refs WHERE
 regexp_replace(regexp_replace(rtrim(ref,'/.'), '/+', '/', 'g'), '/(\./)+', '/', 'g')
 = regexp_replace($1, '/+', '/', 'g'))`, ref).Scan(&referenced)
	if err != nil {
		log.Print("failed group avatar cleanup reference check unavailable")
		return
	}
	if referenced {
		return
	}
	// Storage deletion is retried with a bounded context; an uncertain failure
	// never results in deleting another owner's objects or a referenced image.
	for range 2 {
		if err = s.storage.Delete(ctx, ref); err == nil {
			_ = tx.Commit(ctx)
			return
		}
		if ctx.Err() != nil {
			break
		}
	}
	log.Print("failed group avatar cleanup storage unavailable")
}
