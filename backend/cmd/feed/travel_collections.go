package main

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type travelCollection struct {
	ID     string `json:"id"`
	Title  string `json:"title"`
	Shared bool   `json:"shared"`
}
type travelCollectionItem struct {
	ID        string  `json:"id"`
	PlaceID   *string `json:"placeId"`
	PostID    *int64  `json:"postId"`
	PlaceName string  `json:"placeName,omitempty"`
}
type travelStage struct {
	Photos    []mediax.Attachment `json:"photos"`
	Version   int64               `json:"version"`
	ID        string              `json:"id"`
	Day       string              `json:"day"`
	Note      string              `json:"note"`
	PlaceID   *string             `json:"placeId"`
	PostID    *int64              `json:"postId"`
	PlaceName string              `json:"placeName,omitempty"`
}

func travelResourceID(w http.ResponseWriter, raw string) (string, bool) {
	id, err := uuid.Parse(raw)
	if err != nil || id == uuid.Nil {
		httpx.Error(w, 400, "invalid id")
		return "", false
	}
	return id.String(), true
}
func travelPageCursor(w http.ResponseWriter, r *http.Request) (*string, bool) {
	raw := r.URL.Query().Get("after")
	if raw == "" {
		return nil, true
	}
	id, ok := travelResourceID(w, raw)
	return &id, ok
}
func travelWriteError(w http.ResponseWriter, err error) {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		switch pgErr.Code {
		case "23503":
			httpx.Error(w, 404, "travel resource not found")
			return
		case "23505":
			httpx.Error(w, 409, "travel item already exists")
			return
		case "23514":
			httpx.Error(w, 400, "invalid travel resource")
			return
		}
	}
	httpx.Error(w, 503, "travel resource unavailable")
}
func (s *server) travelCollections(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-collections", 60, time.Minute) {
		return
	}
	after, ok := travelPageCursor(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT c.id::text,c.title,c.shared FROM travel_collections c JOIN users u ON u.id=c.user_id
 WHERE u.username=$1 AND (u.id=$2 OR c.shared)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))
 AND ($3::uuid IS NULL OR c.id>$3::uuid) ORDER BY c.id LIMIT 51`, strings.ToLower(strings.TrimSpace(r.PathValue("username"))), claims.UserID, after)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelCollection{}
	for rows.Next() {
		var c travelCollection
		if err = rows.Scan(&c.ID, &c.Title, &c.Shared); err != nil {
			travelWriteError(w, err)
			return
		}
		items = append(items, c)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	var next *string
	if len(items) > 50 {
		items = items[:50]
		next = &items[49].ID
	}
	httpx.JSON(w, 200, map[string]any{"collections": items, "nextCursor": next})
}
func (s *server) travelCollectionWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-collection-write", 30, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	if r.Method == "DELETE" {
		tag, err := s.db.Exec(ctx, `DELETE FROM travel_collections WHERE user_id=$1 AND id=$2`, claims.UserID, id)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if tag.RowsAffected() > 0 {
			s.publishTravelUpdate(r.Context(), travelScopeResources, claims.UserID)
		}
		w.WriteHeader(204)
		return
	}
	var c travelCollection
	if !travelDecode(w, r, &c) {
		return
	}
	c.Title = strings.TrimSpace(c.Title)
	if (c.ID != "" && c.ID != id) || !validTravelText(c.Title, 120) {
		httpx.Error(w, 400, "invalid collection")
		return
	}
	c.ID = id
	_, err := s.db.Exec(ctx, `INSERT INTO travel_collections(user_id,id,title,shared) VALUES($1,$2,$3,$4)
 ON CONFLICT(user_id,id) DO UPDATE SET title=EXCLUDED.title,shared=EXCLUDED.shared`, claims.UserID, id, c.Title, c.Shared)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, claims.UserID)
	httpx.JSON(w, 200, c)
}

// Filter linked posts at read time; a collection never grants post access.
func (s *server) travelCollectionItems(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-collection-items", 60, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	after, ok := travelPageCursor(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	var owner int64
	err = tx.QueryRow(ctx, `SELECT c.user_id FROM travel_collections c JOIN users u ON u.id=c.user_id
 WHERE u.username=$1 AND c.id=$3 AND (c.user_id=$2 OR c.shared)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))`, strings.ToLower(strings.TrimSpace(r.PathValue("username"))), claims.UserID, id).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "collection not found")
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	rows, err := tx.Query(ctx, `SELECT i.id::text,i.place_id,i.post_id,COALESCE(l.name,'') FROM travel_collection_items i
 LEFT JOIN places l ON l.id=i.place_id LEFT JOIN posts p ON p.id=i.post_id
 WHERE i.user_id=$1 AND i.collection_id=$3 AND ($4::uuid IS NULL OR i.id>$4::uuid)
 AND (i.post_id IS NULL OR (p.id IS NOT NULL AND `+feedAccessSQL+`))
 ORDER BY i.id LIMIT 51`, owner, claims.UserID, id, after)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelCollectionItem{}
	for rows.Next() {
		var i travelCollectionItem
		if err = rows.Scan(&i.ID, &i.PlaceID, &i.PostID, &i.PlaceName); err != nil {
			travelWriteError(w, err)
			return
		}
		items = append(items, i)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	rows.Close()
	var next *string
	if len(items) > 50 {
		items = items[:50]
		next = &items[49].ID
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}
func validTravelReference(place *string, post *int64) bool {
	return (place == nil || validTravelText(*place, 120)) && (post == nil || *post > 0)
}
func (s *server) travelCollectionItemWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-collection-item-write", 60, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	item, ok := travelResourceID(w, r.PathValue("item"))
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	if r.Method == "DELETE" {
		tag, err := s.db.Exec(ctx, `DELETE FROM travel_collection_items WHERE user_id=$1 AND collection_id=$2 AND id=$3`, claims.UserID, id, item)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if tag.RowsAffected() > 0 {
			s.publishTravelUpdate(r.Context(), travelScopeResources, claims.UserID)
		}
		w.WriteHeader(204)
		return
	}
	var b travelCollectionItem
	if !travelDecode(w, r, &b) {
		return
	}
	if (b.ID != "" && b.ID != item) || (b.PlaceID == nil) == (b.PostID == nil) || !validTravelReference(b.PlaceID, b.PostID) {
		httpx.Error(w, 400, "invalid collection item")
		return
	}
	tag, err := s.db.Exec(ctx, `INSERT INTO travel_collection_items(user_id,collection_id,id,place_id,post_id)
 SELECT $2,$3,$4,$5,$1 WHERE EXISTS(SELECT 1 FROM travel_collections WHERE user_id=$2 AND id=$3)
 AND ($5::text IS NULL OR EXISTS(SELECT 1 FROM places WHERE id=$5))
 AND ($1::bigint IS NULL OR EXISTS(SELECT 1 FROM posts p WHERE p.id=$1 AND `+feedAccessSQL+`))
 ON CONFLICT(user_id,collection_id,id) DO UPDATE SET place_id=EXCLUDED.place_id,post_id=EXCLUDED.post_id`, b.PostID, claims.UserID, id, item, b.PlaceID)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "travel resource not found")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, claims.UserID)
	w.WriteHeader(204)
}

// Stages stay private even when a trip summary is shared. A recap is a separate post.
func (s *server) travelStages(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-stages", 60, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	after, ok := travelPageCursor(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT i.id::text,i.day::text,i.note,i.place_id,CASE WHEN p.id IS NOT NULL AND `+feedAccessSQL+` THEN i.post_id END,COALESCE(l.name,''),i.photos,i.version
 FROM travel_trip_stages i LEFT JOIN places l ON l.id=i.place_id LEFT JOIN posts p ON p.id=i.post_id
 WHERE i.trip_id=$1 AND i.user_id=$2 AND ($3::uuid IS NULL OR i.id>$3::uuid) ORDER BY i.id LIMIT 51`, id, claims.UserID, after)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelStage{}
	for rows.Next() {
		var i travelStage
		if err = rows.Scan(&i.ID, &i.Day, &i.Note, &i.PlaceID, &i.PostID, &i.PlaceName, &i.Photos, &i.Version); err != nil {
			travelWriteError(w, err)
			return
		}
		for j := range i.Photos {
			mediax.SignAttachment(s.storage, &i.Photos[j])
		}
		items = append(items, i)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	var next *string
	if len(items) > 50 {
		items = items[:50]
		next = &items[49].ID
	}
	httpx.JSON(w, 200, map[string]any{"stages": items, "nextCursor": next})
}
func validTravelStage(b travelStage) bool {
	d, err := time.Parse("2006-01-02", b.Day)
	return err == nil && d.Year() >= 1900 && d.Year() <= 2100 && utf8.ValidString(b.Note) && utf8.RuneCountInString(b.Note) <= 2000 && strings.IndexByte(b.Note, 0) < 0 && validTravelReference(b.PlaceID, b.PostID) && (strings.TrimSpace(b.Note) != "" || b.PlaceID != nil || b.PostID != nil || len(b.Photos) > 0) && len(b.Photos) <= 4 && b.Version >= 0
}
func (s *server) travelStageWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-stage-write", 60, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	item, ok := travelResourceID(w, r.PathValue("item"))
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	if r.Method == "DELETE" {
		tag, err := s.db.Exec(ctx, `DELETE FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$2 AND id=$3`, claims.UserID, id, item)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if tag.RowsAffected() > 0 {
			s.publishTravelStageUpdate(r.Context(), claims.UserID, id)
		}
		w.WriteHeader(204)
		return
	}
	var b travelStage
	if !travelDecodeLimit(w, r, &b, 16384) {
		return
	}
	b.Note = strings.TrimSpace(b.Note)
	if (b.ID != "" && b.ID != item) || !validTravelStage(b) {
		httpx.Error(w, 400, "invalid stage")
		return
	}
	inputs := make([]mediax.AttachmentInput, 0, len(b.Photos))
	for _, a := range b.Photos {
		inputs = append(inputs, mediax.AttachmentInput{StorageRef: a.StorageRef, Name: a.Name, ContentType: a.ContentType, SizeBytes: a.SizeBytes, Kind: a.Kind})
	}
	photos, err := mediax.ValidateAttachments(ctx, s.storage, "feed", claims.UserID, inputs, 4)
	if err != nil {
		httpx.Error(w, 400, "invalid stage photos")
		return
	}
	for j := range photos {
		if photos[j].Kind != "image" {
			httpx.Error(w, 400, "only images allowed")
			return
		}
		photos[j].URL = ""
	}
	tag, err := s.db.Exec(ctx, `INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,post_id,photos)
 SELECT $2,$3,$4,$5::date,$6,$7,$1,$8::jsonb WHERE EXISTS(SELECT 1 FROM travel_trips WHERE user_id=$2 AND id=$3 AND $5::date BETWEEN start_date AND end_date)
 AND ($9::bigint=0 OR EXISTS(SELECT 1 FROM travel_trip_stages WHERE user_id=$2 AND trip_id=$3 AND id=$4))
 AND ($7::text IS NULL OR EXISTS(SELECT 1 FROM places WHERE id=$7))
 AND ($1::bigint IS NULL OR EXISTS(SELECT 1 FROM posts p WHERE p.id=$1 AND `+feedAccessSQL+`))
 ON CONFLICT(user_id,trip_id,id) DO UPDATE SET day=EXCLUDED.day,note=EXCLUDED.note,place_id=EXCLUDED.place_id,post_id=EXCLUDED.post_id,photos=EXCLUDED.photos,version=travel_trip_stages.version+1 WHERE (travel_trip_stages.version=$9 OR ($9=0 AND travel_trip_stages.day=EXCLUDED.day AND travel_trip_stages.note=EXCLUDED.note AND travel_trip_stages.place_id IS NOT DISTINCT FROM EXCLUDED.place_id AND travel_trip_stages.post_id IS NOT DISTINCT FROM EXCLUDED.post_id AND travel_trip_stages.photos=EXCLUDED.photos))`, b.PostID, claims.UserID, id, item, b.Day, b.Note, b.PlaceID, photos, b.Version)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		if b.Version > 0 {
			httpx.Error(w, 409, "stage changed; reload")
			return
		}
		httpx.Error(w, 404, "travel resource or trip date not found")
		return
	}
	s.publishTravelStageUpdate(r.Context(), claims.UserID, id)
	w.WriteHeader(204)
}
