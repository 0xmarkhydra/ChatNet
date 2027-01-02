package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"io"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

const maxPackingItems = 200

type packingItem struct {
	ID       string `json:"id"`
	Name     string `json:"name"`
	Packed   bool   `json:"packed"`
	Position int    `json:"position"`
}
type packingList struct {
	Items       []packingItem `json:"items"`
	PackedCount int           `json:"packedCount"`
	TotalCount  int           `json:"totalCount"`
}

func (s *server) mountTravelPacking(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	for _, base := range []string{"/api/feed/travel/me/trips/{id}", "/api/feed/travel/shared/{username}/{id}"} {
		mux.Handle("GET "+base+"/packing", wrap(s.listTravelPacking))
		mux.Handle("PUT "+base+"/packing/{itemId}", wrap(s.putTravelPacking))
		mux.Handle("DELETE "+base+"/packing/{itemId}", wrap(s.deleteTravelPacking))
		mux.Handle("PUT "+base+"/packing/order", wrap(s.reorderTravelPacking))
	}
}
func packingError(w http.ResponseWriter, err error) {
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip or packing item not found")
	} else {
		httpx.Error(w, 503, "packing list unavailable")
	}
}
func packingLock(ctx context.Context, tx pgx.Tx, owner, viewer int64, trip string) error {
	_, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", fmt.Sprintf("travel:packing:%d:%s:%d", owner, trip, viewer))
	return err
}
func readPacking(ctx context.Context, tx pgx.Tx, owner, viewer int64, trip string) (packingList, error) {
	v := packingList{Items: []packingItem{}}
	rows, err := tx.Query(ctx, "SELECT id::text,name,packed,position FROM travel_packing_items WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3 ORDER BY position,id", owner, trip, viewer)
	if err != nil {
		return v, err
	}
	defer rows.Close()
	for rows.Next() {
		var i packingItem
		if err = rows.Scan(&i.ID, &i.Name, &i.Packed, &i.Position); err != nil {
			return v, err
		}
		v.Items = append(v.Items, i)
		if i.Packed {
			v.PackedCount++
		}
	}
	v.TotalCount = len(v.Items)
	return v, rows.Err()
}

func readPackingCounts(ctx context.Context, tx pgx.Tx, owner, viewer int64, trip string) (int, int, error) {
	var packed, total int
	err := tx.QueryRow(ctx, "SELECT COUNT(*) FILTER (WHERE packed),COUNT(*) FROM travel_packing_items WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3", owner, trip, viewer).Scan(&packed, &total)
	return packed, total, err
}

func (s *server) listTravelPacking(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		packingError(w, err)
		return
	}
	defer tx.Rollback(r.Context())
	owner, trip, err := expenseTripAccess(r.Context(), tx, r, claims.UserID)
	if err != nil {
		packingError(w, err)
		return
	}
	v, err := readPacking(r.Context(), tx, owner, claims.UserID, trip)
	if err != nil || tx.Commit(r.Context()) != nil {
		httpx.Error(w, 503, "packing list unavailable")
		return
	}
	httpx.JSON(w, 200, v)
}
func (s *server) putTravelPacking(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	if !s.allowFeedWrite(w, r, "travel-packing-write", 240, time.Minute) {
		return
	}
	id, err := uuid.Parse(r.PathValue("itemId"))
	if err != nil {
		httpx.Error(w, 400, "invalid item id")
		return
	}
	var body struct {
		Name     *string `json:"name"`
		Packed   *bool   `json:"packed"`
		Position *int    `json:"position"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid packing item")
		return
	}
	if body.Name != nil {
		*body.Name = strings.TrimSpace(*body.Name)
		if !utf8.ValidString(*body.Name) || utf8.RuneCountInString(*body.Name) < 1 || utf8.RuneCountInString(*body.Name) > 120 || strings.IndexFunc(*body.Name, unicode.IsControl) >= 0 {
			httpx.Error(w, 400, "invalid packing name")
			return
		}
	}
	if body.Position != nil && (*body.Position < 0 || *body.Position > 1000000000) {
		httpx.Error(w, 400, "invalid packing position")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		packingError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		packingError(w, err)
		return
	}
	if err = packingLock(ctx, tx, owner, claims.UserID, trip); err != nil {
		packingError(w, err)
		return
	}
	var existing bool
	if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM travel_packing_items WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3 AND id=$4::uuid)", owner, trip, claims.UserID, id.String()).Scan(&existing); err != nil {
		packingError(w, err)
		return
	}
	var item packingItem
	if !existing {
		if body.Name == nil {
			httpx.Error(w, 400, "name is required for a new item")
			return
		}
		var count, next int
		if err = tx.QueryRow(ctx, "SELECT COUNT(*),COALESCE(MAX(position),-1)+1 FROM travel_packing_items WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3", owner, trip, claims.UserID).Scan(&count, &next); err != nil {
			packingError(w, err)
			return
		}
		if count >= maxPackingItems {
			httpx.Error(w, 409, "packing list limit reached")
			return
		}
		if body.Position != nil {
			next = *body.Position
		}
		err = tx.QueryRow(ctx, `INSERT INTO travel_packing_items(trip_owner_id,trip_id,user_id,id,name,packed,position) VALUES($1,$2::uuid,$3,$4::uuid,$5,COALESCE($6::bool,FALSE),$7)
RETURNING id::text,name,packed,position`, owner, trip, claims.UserID, id.String(), *body.Name, body.Packed, next).Scan(&item.ID, &item.Name, &item.Packed, &item.Position)
	} else {
		err = tx.QueryRow(ctx, `UPDATE travel_packing_items SET name=COALESCE($5::text,name),packed=COALESCE($6::bool,packed),position=COALESCE($7::int,position),updated_at=NOW()
WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3 AND id=$4::uuid RETURNING id::text,name,packed,position`, owner, trip, claims.UserID, id.String(), body.Name, body.Packed, body.Position).Scan(&item.ID, &item.Name, &item.Packed, &item.Position)
	}
	if err != nil {
		packingError(w, err)
		return
	}
	packed, total, err := readPackingCounts(ctx, tx, owner, claims.UserID, trip)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot save packing item")
		return
	}
	httpx.JSON(w, 200, map[string]any{"item": item, "packedCount": packed, "totalCount": total})
}
func (s *server) deleteTravelPacking(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	if !s.allowFeedWrite(w, r, "travel-packing-write", 240, time.Minute) {
		return
	}
	id, e := uuid.Parse(r.PathValue("itemId"))
	if e != nil {
		httpx.Error(w, 400, "invalid item id")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		packingError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		packingError(w, err)
		return
	}
	if err = packingLock(ctx, tx, owner, claims.UserID, trip); err != nil {
		packingError(w, err)
		return
	}
	if _, err = tx.Exec(ctx, "DELETE FROM travel_packing_items WHERE trip_owner_id=$1 AND trip_id=$2::uuid AND user_id=$3 AND id=$4::uuid", owner, trip, claims.UserID, id.String()); err != nil {
		packingError(w, err)
		return
	}
	packed, total, err := readPackingCounts(ctx, tx, owner, claims.UserID, trip)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot delete packing item")
		return
	}
	httpx.JSON(w, 200, map[string]any{"id": id.String(), "deleted": true, "packedCount": packed, "totalCount": total})
}
func (s *server) reorderTravelPacking(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	if !s.allowFeedWrite(w, r, "travel-packing-write", 240, time.Minute) {
		return
	}
	var body struct {
		IDs []string `json:"itemIds"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF || body.IDs == nil || len(body.IDs) > maxPackingItems {
		httpx.Error(w, 400, "invalid packing order")
		return
	}
	seen := map[string]bool{}
	for j, raw := range body.IDs {
		id, e := uuid.Parse(raw)
		if e != nil || seen[id.String()] {
			httpx.Error(w, 400, "invalid packing order")
			return
		}
		body.IDs[j] = id.String()
		seen[id.String()] = true
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		packingError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		packingError(w, err)
		return
	}
	if err = packingLock(ctx, tx, owner, claims.UserID, trip); err != nil {
		packingError(w, err)
		return
	}
	v, err := readPacking(ctx, tx, owner, claims.UserID, trip)
	if err != nil {
		packingError(w, err)
		return
	}
	if len(v.Items) != len(body.IDs) {
		httpx.Error(w, 409, "packing list changed; reload before reordering")
		return
	}
	for _, item := range v.Items {
		if !seen[item.ID] {
			httpx.Error(w, 409, "packing list changed; reload before reordering")
			return
		}
	}
	if _, err = tx.Exec(ctx, `UPDATE travel_packing_items i SET position=(v.ordinality-1)::int,updated_at=NOW()
FROM unnest($4::text[]) WITH ORDINALITY v(id,ordinality) WHERE i.trip_owner_id=$1 AND i.trip_id=$2::uuid AND i.user_id=$3 AND i.id=v.id::uuid`, owner, trip, claims.UserID, body.IDs); err != nil {
		packingError(w, err)
		return
	}
	v, err = readPacking(ctx, tx, owner, claims.UserID, trip)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot reorder packing")
		return
	}
	httpx.JSON(w, 200, v)
}
