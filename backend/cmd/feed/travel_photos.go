package main

import (
	"context"
	"encoding/json"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

const (
	maxPassportPhotos       = 4
	maxPassportPhotoCaption = 40
)

type passportPhoto struct {
	Slot    int    `json:"slot"`
	Caption string `json:"caption"`
	URL     string `json:"url"`
}

type storedPassportPhoto struct {
	Slot    int               `json:"slot"`
	Caption string            `json:"caption"`
	Image   mediax.Attachment `json:"image"`
}

func parsePassportPhotoSlot(raw string) (int, bool) {
	n, err := strconv.Atoi(strings.TrimSpace(raw))
	if err != nil || n < 1 || n > maxPassportPhotos {
		return 0, false
	}
	return n, true
}

func normalizePassportPhotoCaption(raw string) (string, bool) {
	caption := strings.TrimSpace(raw)
	if !utf8.ValidString(caption) || utf8.RuneCountInString(caption) > maxPassportPhotoCaption || strings.IndexFunc(caption, unicode.IsControl) >= 0 {
		return "", false
	}
	return caption, true
}

func decodeStoredPassportPhotos(raw []byte) []storedPassportPhoto {
	if len(raw) == 0 {
		return nil
	}
	var list []storedPassportPhoto
	if json.Unmarshal(raw, &list) != nil {
		return nil
	}
	out := make([]storedPassportPhoto, 0, len(list))
	seen := make(map[int]bool, len(list))
	for _, item := range list {
		if item.Slot < 1 || item.Slot > maxPassportPhotos || seen[item.Slot] || item.Image.Kind != "image" || item.Image.StorageRef == "" {
			continue
		}
		caption, ok := normalizePassportPhotoCaption(item.Caption)
		if !ok {
			continue
		}
		item.Caption = caption
		item.Image.URL = ""
		seen[item.Slot] = true
		out = append(out, item)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Slot < out[j].Slot })
	return out
}

func (s *server) passportPhotosRead(userID int64, raw []byte) []passportPhoto {
	stored := decodeStoredPassportPhotos(raw)
	if len(stored) == 0 || s.storage == nil {
		return []passportPhoto{}
	}
	out := make([]passportPhoto, 0, len(stored))
	for i := range stored {
		if !s.storage.Owns(stored[i].Image.StorageRef, "feed", userID) {
			continue
		}
		mediax.SignAttachment(s.storage, &stored[i].Image)
		if stored[i].Image.URL == "" {
			continue
		}
		out = append(out, passportPhoto{
			Slot:    stored[i].Slot,
			Caption: stored[i].Caption,
			URL:     stored[i].Image.URL,
		})
	}
	return out
}

func (s *server) upsertTravelPhoto(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	slot, ok := parsePassportPhotoSlot(r.PathValue("slot"))
	if !ok {
		httpx.Error(w, 400, "invalid photo slot")
		return
	}
	var body struct {
		Image   *mediax.AttachmentInput `json:"image"`
		Caption string                  `json:"caption"`
	}
	if !travelDecodeLimit(w, r, &body, 8192) {
		return
	}
	caption, ok := normalizePassportPhotoCaption(body.Caption)
	if !ok || body.Image == nil {
		httpx.Error(w, 400, "invalid passport photo")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-settings", 30, time.Minute) {
		return
	}
	if s.storage == nil || !s.storage.Configured() {
		httpx.Error(w, 503, "media storage unavailable")
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
	defer cancel()
	items, err := mediax.ValidateAttachments(ctx, s.storage, "feed", claims.UserID,
		[]mediax.AttachmentInput{*body.Image}, 1)
	if err != nil || len(items) != 1 || items[0].Kind != "image" {
		httpx.Error(w, 400, "invalid passport photo")
		return
	}
	img := items[0]
	img.URL = ""

	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "passport photos unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var raw []byte
	if err := tx.QueryRow(ctx, `
		INSERT INTO travel_passport_settings(user_id, photos_json)
		VALUES($1, '[]'::jsonb)
		ON CONFLICT(user_id) DO UPDATE SET user_id = EXCLUDED.user_id
		RETURNING photos_json`, claims.UserID).Scan(&raw); err != nil {
		httpx.Error(w, 503, "passport photos unavailable")
		return
	}
	existing := decodeStoredPassportPhotos(raw)
	next := make([]storedPassportPhoto, 0, len(existing)+1)
	for _, p := range existing {
		if p.Slot != slot {
			next = append(next, p)
		}
	}
	next = append(next, storedPassportPhoto{Slot: slot, Caption: caption, Image: img})
	sort.Slice(next, func(i, j int) bool { return next[i].Slot < next[j].Slot })
	encoded, err := json.Marshal(next)
	if err != nil {
		httpx.Error(w, 500, "cannot encode passport photos")
		return
	}
	if _, err := tx.Exec(ctx, `UPDATE travel_passport_settings SET photos_json = $2::jsonb WHERE user_id = $1`, claims.UserID, encoded); err != nil {
		httpx.Error(w, 503, "passport photos unavailable")
		return
	}
	if err := tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "passport photos unavailable")
		return
	}
	mediax.SignAttachment(s.storage, &img)
	s.publishTravelUpdate(r.Context(), travelScopeTrips, claims.UserID)
	httpx.JSON(w, 200, passportPhoto{Slot: slot, Caption: caption, URL: img.URL})
}

func (s *server) deleteTravelPhoto(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	slot, ok := parsePassportPhotoSlot(r.PathValue("slot"))
	if !ok {
		httpx.Error(w, 400, "invalid photo slot")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-settings", 30, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "passport photos unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var raw []byte
	err = tx.QueryRow(ctx, `SELECT photos_json FROM travel_passport_settings WHERE user_id = $1 FOR UPDATE`, claims.UserID).Scan(&raw)
	if err != nil {
		w.WriteHeader(http.StatusNoContent)
		return
	}
	existing := decodeStoredPassportPhotos(raw)
	next := make([]storedPassportPhoto, 0, len(existing))
	for _, p := range existing {
		if p.Slot != slot {
			next = append(next, p)
		}
	}
	encoded, err := json.Marshal(next)
	if err != nil {
		httpx.Error(w, 500, "cannot encode passport photos")
		return
	}
	if _, err := tx.Exec(ctx, `UPDATE travel_passport_settings SET photos_json = $2::jsonb WHERE user_id = $1`, claims.UserID, encoded); err != nil {
		httpx.Error(w, 503, "passport photos unavailable")
		return
	}
	if err := tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "passport photos unavailable")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeTrips, claims.UserID)
	w.WriteHeader(http.StatusNoContent)
}
