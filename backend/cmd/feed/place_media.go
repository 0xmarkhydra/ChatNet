package main

import (
	"context"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

type placeMediaItem struct {
	ID     int64  `json:"id"`
	PostID int64  `json:"postId"`
	Author string `json:"author"`
	Kind   string `json:"kind"`
	URL    string `json:"url"`
}

// Exact place tags only. Return signed previews, never GPS, file names or raw storage references.
func (s *server) placeMedia(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	place := r.PathValue("place")
	var before int64
	if r.URL.Query().Has("before") {
		n, err := strconv.ParseInt(r.URL.Query().Get("before"), 10, 64)
		if err != nil || n < 1 {
			httpx.Error(w, 400, "invalid media cursor")
			return
		}
		before = n
	}
	if place == "" || len(place) > 48 {
		httpx.Error(w, 400, "invalid place")
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 4*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `
 SELECT a.id,p.id,u.username,a.kind,a.storage_ref,p.user_id
 FROM posts p JOIN post_attachments a ON a.post_id=p.id JOIN users u ON u.id=p.user_id
 WHERE p.place_id=$1 AND p.visibility='public' AND p.community_id IS NULL AND p.repost_of IS NULL
 AND ($3::bigint=0 OR a.id<$3)
 AND ((a.kind='image' AND a.content_type IN ('image/jpeg','image/webp','image/png','image/gif'))
   OR (a.kind='video' AND a.content_type IN ('video/mp4','video/webm','video/quicktime')))
 AND `+placeAllowedSQL+` AND `+feedAccessSQL+`
 ORDER BY a.id DESC LIMIT 13`, place, claims.UserID, before)
	if err != nil {
		httpx.Error(w, 500, "cannot load place media")
		return
	}
	defer rows.Close()
	items := make([]placeMediaItem, 0, 12)
	var next *int64
	var cursor int64
	scanned := 0
	for rows.Next() {
		var item placeMediaItem
		var ref string
		var owner int64
		if err = rows.Scan(&item.ID, &item.PostID, &item.Author, &item.Kind, &ref, &owner); err != nil {
			httpx.Error(w, 500, "cannot read place media")
			return
		}
		if scanned == 12 {
			next = &cursor
			break
		}
		scanned++
		cursor = item.ID
		if s.storage == nil || !s.storage.Owns(ref, "feed", owner) {
			continue
		}
		a := mediax.Attachment{StorageRef: ref}
		mediax.SignAttachment(s.storage, &a)
		if a.URL != "" {
			item.URL = a.URL
			items = append(items, item)
		}
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load place media")
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}
