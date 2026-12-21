package main

import (
	"context"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/google/uuid"
)

type travelAlbumItem struct {
	ID        string            `json:"id"`
	Place     string            `json:"place"`
	CreatedAt time.Time         `json:"createdAt"`
	Media     mediax.Attachment `json:"media"`
}

func (s *server) listTravelMemories(w http.ResponseWriter, r *http.Request) {
	user, ok := s.travelPrivateUser(w, r, "travel-memories-read", 60)
	if !ok {
		return
	}
	limit, before, cursor, ok := travelPageParams(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT id::text,place,created_at,media FROM travel_memories
 WHERE user_id=$1 AND ($2::timestamptz IS NULL OR (created_at,id)<($2::timestamptz,$3::uuid))
 ORDER BY created_at DESC,id DESC LIMIT $4`, user, before, cursor, limit+1)
	if err != nil {
		httpx.Error(w, 503, "album unavailable")
		return
	}
	defer rows.Close()
	items := []travelAlbumItem{}
	var next *string
	for rows.Next() {
		if len(items) == limit {
			last := items[limit-1]
			value := last.CreatedAt.UTC().Format(time.RFC3339Nano) + "/" + last.ID
			next = &value
			break
		}
		var item travelAlbumItem
		if err := rows.Scan(&item.ID, &item.Place, &item.CreatedAt, &item.Media); err != nil {
			httpx.Error(w, 503, "album unavailable")
			return
		}
		if s.storage == nil || !s.storage.Owns(item.Media.StorageRef, "feed", user) {
			httpx.Error(w, 503, "album media unavailable")
			return
		}
		mediax.SignAttachment(s.storage, &item.Media)
		if item.Media.URL == "" {
			httpx.Error(w, 503, "album media unavailable")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "album unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}

func (s *server) saveTravelMemories(w http.ResponseWriter, r *http.Request) {
	user, ok := s.travelPrivateUser(w, r, "travel-memories-write", 30)
	if !ok {
		return
	}
	var body struct {
		Place       string                   `json:"place"`
		Attachments []mediax.AttachmentInput `json:"attachments"`
	}
	if !travelDecodeLimit(w, r, &body, 32768) {
		return
	}
	place := strings.TrimSpace(body.Place)
	if place == "" || utf8.RuneCountInString(place) > 120 || strings.IndexFunc(place, unicode.IsControl) >= 0 || len(body.Attachments) == 0 || len(body.Attachments) > mediax.MaxFeedAttachments {
		httpx.Error(w, 400, "invalid memory")
		return
	}
	if s.storage == nil || !s.storage.Configured() {
		httpx.Error(w, 503, "media storage unavailable")
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 30*time.Second)
	defer cancel()
	files, err := mediax.ValidateAttachments(ctx, s.storage, "feed", user, body.Attachments, mediax.MaxFeedAttachments)
	if err != nil {
		httpx.Error(w, 400, "invalid album media")
		return
	}
	for i := range files {
		if files[i].Kind != "image" && files[i].Kind != "video" {
			httpx.Error(w, 400, "unsupported album media")
			return
		}
		files[i].URL = ""
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "album unavailable")
		return
	}
	defer tx.Rollback(context.Background())
	for _, file := range files {
		// A retry with the same upload must not create a second album entry.
		id := uuid.NewSHA1(uuid.NameSpaceURL, []byte(file.StorageRef)).String()
		tag, err := tx.Exec(ctx, `INSERT INTO travel_memories(user_id,id,place,media) VALUES($1,$2,$3,$4::jsonb)
   ON CONFLICT(user_id,id) DO UPDATE SET place=EXCLUDED.place
   WHERE travel_memories.place=EXCLUDED.place AND travel_memories.media=EXCLUDED.media`, user, id, place, file)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if tag.RowsAffected() != 1 {
			httpx.Error(w, 409, "memory already exists")
			return
		}
	}
	if err := tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, user)
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) deleteTravelMemory(w http.ResponseWriter, r *http.Request) {
	user, ok := s.travelPrivateUser(w, r, "travel-memories-write", 30)
	if !ok {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tag, err := s.db.Exec(ctx, "DELETE FROM travel_memories WHERE user_id=$1 AND id=$2", user, id)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() > 0 {
		s.publishTravelUpdate(r.Context(), travelScopeResources, user)
	}
	w.WriteHeader(http.StatusNoContent)
}
