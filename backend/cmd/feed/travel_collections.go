package main

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"

	traveldomain "chatnet/cmd/feed/internal/travel"
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

type travelCollection struct {
	ID            string `json:"id"`
	Title         string `json:"title"`
	Shared        bool   `json:"shared"`
	Visibility    string `json:"visibility"`
	GroupID       *int64 `json:"groupId,omitempty"`
	PlaceCount    int64  `json:"placeCount"`
	OwnerID       int64  `json:"ownerId"`
	OwnerUsername string `json:"ownerUsername"`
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
	Position  *int                `json:"position,omitempty"`
	UpdatedBy *int64              `json:"updatedBy"`
	UpdatedAt *time.Time          `json:"updatedAt"`
	Deleted   bool                `json:"deleted,omitempty"`
	ID        string              `json:"id"`
	Day       string              `json:"day"`
	StartsAt  *string             `json:"startsAt"`
	Name      *string             `json:"name"`
	Done      *bool               `json:"done"`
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
	rows, err := s.db.Query(ctx, collectionSelect+` WHERE u.username=$1 AND `+collectionAccessSQL+` AND ($3::uuid IS NULL OR c.id>$3::uuid) ORDER BY c.id LIMIT 51`, strings.ToLower(strings.TrimSpace(r.PathValue("username"))), claims.UserID, after)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelCollection{}
	for rows.Next() {
		c, scanErr := scanTravelCollection(rows)
		if err = scanErr; err != nil {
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
	var in collectionWriteInput
	if !travelDecode(w, r, &in) {
		return
	}
	in.Title = strings.TrimSpace(in.Title)
	if (in.ID != "" && in.ID != id) || !validTravelText(in.Title, 120) {
		httpx.Error(w, 400, "invalid collection")
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	c, ok := s.writeTravelCollectionScope(ctx, tx, w, claims.UserID, id, in)
	if !ok {
		return
	}
	if err = tx.Commit(ctx); err != nil {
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
 WHERE u.username=$1 AND c.id=$3 AND `+collectionAccessSQL, strings.ToLower(strings.TrimSpace(r.PathValue("username"))), claims.UserID, id).Scan(&owner)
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
	return traveldomain.ValidReference(place, post)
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
