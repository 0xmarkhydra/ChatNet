package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"encoding/json"
	"errors"
	"github.com/jackc/pgx/v5"
	"io"
	"net/http"
	"strings"
	"time"
)

// Reviewers can add a verified search alias. Coordinates and boundaries only
// change through a sourced migration, never by copying a user's suggestion.
func (s *server) reviewPlaces(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	allowed, err := s.isFeedModerator(r, claims.UserID)
	fail := func() { httpx.Error(w, 503, "place review unavailable") }
	if err != nil {
		fail()
		return
	}
	if !allowed {
		httpx.Error(w, 403, "moderator required")
		return
	}
	ctx := r.Context()
	if r.Method == http.MethodGet {
		type feedback struct {
			ID       int64     `json:"id"`
			Revision int64     `json:"revision"`
			PlaceID  string    `json:"placeId"`
			Name     string    `json:"name"`
			Note     string    `json:"note"`
			Updated  time.Time `json:"updatedAt"`
		}
		rows, err := s.db.Query(ctx, `SELECT f.id,f.revision,f.place_id,l.name,f.note,f.updated_at
 FROM place_feedback f JOIN places l ON l.id=f.place_id
 WHERE f.reviewed_at IS NULL ORDER BY f.updated_at,f.id LIMIT 50`)
		if err != nil {
			fail()
			return
		}
		defer rows.Close()
		result := []feedback{}
		for rows.Next() {
			var item feedback
			if rows.Scan(&item.ID, &item.Revision, &item.PlaceID, &item.Name, &item.Note, &item.Updated) != nil {
				fail()
				return
			}
			result = append(result, item)
		}
		if rows.Err() != nil {
			fail()
			return
		}
		httpx.JSON(w, 200, result)
		return
	}
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var body struct {
		Revision int64  `json:"revision"`
		Decision string `json:"decision"`
		Alias    string `json:"alias"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF || body.Revision < 1 {
		httpx.Error(w, 400, "invalid review")
		return
	}
	alias := strings.TrimSpace(body.Alias)
	if (body.Decision != "alias" && body.Decision != "verified" && body.Decision != "dismiss") ||
		(body.Decision == "alias") != (alias != "") || (alias != "" && !validTravelText(alias, 80)) {
		httpx.Error(w, 400, "invalid decision")
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		fail()
		return
	}
	defer tx.Rollback(ctx)
	var place string
	err = tx.QueryRow(ctx, `UPDATE place_feedback SET reviewed_by=$1,reviewed_at=now(),decision=$2
 WHERE id=$3 AND revision=$4 AND reviewed_at IS NULL RETURNING place_id`, claims.UserID, body.Decision, id, body.Revision).Scan(&place)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "stale feedback")
		return
	}
	if err != nil {
		fail()
		return
	}
	if alias != "" {
		result, err := tx.Exec(ctx, `UPDATE places SET aliases=trim(aliases||' '||$2::text)
 WHERE id=$1 AND char_length(aliases||' '||$2)<=640
 AND strpos(lower(' '||aliases||' '),lower(' '||$2||' '))=0`, place, alias)
		if err != nil {
			fail()
			return
		}
		if result.RowsAffected() == 0 {
			httpx.Error(w, 409, "duplicate or excessive aliases")
			return
		}
	}
	if tx.Commit(ctx) != nil {
		fail()
		return
	}
	w.WriteHeader(204)
}
