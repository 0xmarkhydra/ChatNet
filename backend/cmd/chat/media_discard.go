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

// Upload names are random, so a stored path ending in the name counts as a use,
// however the rest is spelled. JSON records count when the name appears anywhere.
const discardUnusedMediaSQL = `WITH files AS (SELECT DISTINCT ref,name FROM unnest($1::text[],$2::text[]) f(ref,name)),
 refs(ref) AS (
 SELECT avatar_ref FROM users UNION ALL SELECT cover_ref FROM users
 UNION ALL SELECT group_avatar_ref FROM conversations UNION ALL SELECT avatar_ref FROM group_channels
 UNION ALL SELECT storage_ref FROM message_attachments UNION ALL SELECT storage_ref FROM post_attachments
 UNION ALL SELECT storage_ref FROM stories UNION ALL SELECT storage_ref FROM travel_documents
 UNION ALL SELECT cover_url FROM social_events
 ), docs(doc) AS (
 SELECT group_snapshot::text FROM feed_reports UNION ALL SELECT snapshot_attachments::text FROM message_reports
 UNION ALL SELECT attachments::text FROM comments UNION ALL SELECT cover::text FROM travel_trips
 UNION ALL SELECT photos::text FROM travel_trip_stages UNION ALL SELECT photos::text FROM travel_journal_notes
 UNION ALL SELECT media::text FROM travel_memories UNION ALL SELECT images::text FROM market_products
 UNION ALL SELECT product_snapshot::text FROM market_product_reports
 ), used(name) AS (
 SELECT f.name FROM refs JOIN files f ON split_part(rtrim(refs.ref,'/.'),'/',-1)=f.name
 UNION SELECT f.name FROM docs JOIN files f ON docs.doc<>'[]' AND strpos(docs.doc,f.name)>0)
 INSERT INTO expired_message_media(storage_ref,owner_id)
 SELECT ref,$3::bigint FROM files WHERE name NOT IN (SELECT name FROM used)
 ON CONFLICT(storage_ref) DO UPDATE SET state='pending',owner_id=EXCLUDED.owner_id
 WHERE expired_message_media.state='shared'`
