package main

import (
	"context"
	"encoding/json"
	"io"
	"net/http"
	"path"
	"sort"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/ratelimit"
)

// discardMedia lets the sender give up chat uploads that were never sent. It
// only marks them: the expiry worker checks again, deletes and retries, and the
// mark makes a send that arrives late fail instead of losing its file.
func (s *server) discardMedia(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var body struct {
		StorageRefs []string `json:"storageRefs"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(&struct{}{}) != io.EOF || len(body.StorageRefs) < 1 || len(body.StorageRefs) > mediax.MaxChatAttachments {
		httpx.Error(w, 400, "invalid media references")
		return
	}
	if s.storage == nil || !s.storage.Configured() {
		httpx.Error(w, 503, "media unavailable")
		return
	}
	for _, ref := range body.StorageRefs {
		if !canonicalProfileAssetRef(ref) || !s.storage.Owns(ref, "chat", claims.UserID) {
			httpx.Error(w, 400, "invalid media references")
			return
		}
	}
	ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
	defer cancel()
	if s.redis == nil {
		httpx.Error(w, 503, "media unavailable")
		return
	}
	allowed, _, err := (ratelimit.Limiter{Redis: s.redis}).Allow(ctx, "media-discard", strconv.FormatInt(claims.UserID, 10), 30, time.Minute)
	if err != nil {
		httpx.Error(w, 503, "media unavailable")
		return
	}
	if !allowed {
		httpx.Error(w, 429, "too many requests")
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "media unavailable")
		return
	}
	defer tx.Rollback(ctx)
	sort.Strings(body.StorageRefs)
	for _, ref := range body.StorageRefs {
		if err = lockExpiryMedia(ctx, tx, ref); err != nil {
			httpx.Error(w, 503, "media unavailable")
			return
		}
	}
	names := make([]string, len(body.StorageRefs))
	for i, ref := range body.StorageRefs {
		names[i] = path.Base(ref)
	}
	// A deleted mark must stay, or the worker would delete the file again.
	if _, err = tx.Exec(ctx, discardUnusedMediaSQL, body.StorageRefs, names, claims.UserID); err != nil {
		httpx.Error(w, 503, "media unavailable")
		return
	}
	if tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "media unavailable")
		return
	}
	w.WriteHeader(204)
}

// Only messages accept chat uploads, and a report keeps its own copy of the
// references as evidence. Names are random, so a match on the name counts as a
// use even when an older row spells the path differently. Marked refs are left
// alone: the worker may hold their row while it waits for the file lock.
const discardUnusedMediaSQL = `WITH files AS (SELECT DISTINCT ref,name FROM unnest($1::text[],$2::text[]) f(ref,name)),
 used(name) AS (
 SELECT f.name FROM message_attachments a JOIN files f ON split_part(rtrim(a.storage_ref,'/.'),'/',-1)=f.name
 UNION SELECT f.name FROM message_reports r JOIN files f ON strpos(r.snapshot_attachments::text,f.name)>0)
 INSERT INTO expired_message_media(storage_ref,owner_id)
 SELECT ref,$3::bigint FROM files WHERE name NOT IN (SELECT name FROM used)
 AND NOT EXISTS (SELECT 1 FROM expired_message_media e WHERE e.storage_ref=ref AND e.state<>'shared')
 ORDER BY ref
 ON CONFLICT(storage_ref) DO UPDATE SET state='pending',owner_id=EXCLUDED.owner_id
 WHERE expired_message_media.state='shared'`
