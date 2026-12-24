package main

import (
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/languagecatalog"
	"github.com/jackc/pgx/v5"
)

const placeReviewAccessSQL = `v.removed_at IS NULL AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=v.user_id) OR (b.blocker_id=v.user_id AND b.blocked_id=$2))`

type placeReview struct {
	ID               int64     `json:"id"`
	UserID           int64     `json:"userId"`
	Username         string    `json:"username"`
	DisplayName      string    `json:"displayName"`
	Rating           int       `json:"rating"`
	Comment          string    `json:"comment"`
	OriginalLanguage string    `json:"originalLanguage,omitempty"`
	CreatedAt        time.Time `json:"createdAt"`
	UpdatedAt        time.Time `json:"updatedAt"`
}

const placeReviewColumns = `v.id,v.user_id,u.username,u.display_name,v.rating,v.comment,v.original_language,v.created_at,v.updated_at`

func scanPlaceReview(row interface{ Scan(...any) error }) (placeReview, error) {
	var v placeReview
	e := row.Scan(&v.ID, &v.UserID, &v.Username, &v.DisplayName, &v.Rating, &v.Comment, &v.OriginalLanguage, &v.CreatedAt, &v.UpdatedAt)
	return v, e
}
func (s *server) placeReviews(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id := r.PathValue("place")
	before, limit, ok := marketPage(r)
	if !ok || len(id) > 48 || id == "" {
		httpx.Error(w, 400, "invalid place or pagination")
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	tx, e := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if e != nil {
		httpx.Error(w, 503, "reviews unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var exists bool
	e = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM places WHERE id=$1)", id).Scan(&exists)
	if e != nil {
		httpx.Error(w, 503, "reviews unavailable")
		return
	}
	if !exists {
		httpx.Error(w, 404, "place not found")
		return
	}
	var count int64
	var avg *float64
	if e = tx.QueryRow(ctx, "SELECT count(*),avg(v.rating)::double precision FROM place_reviews v WHERE v.place_id=$1 AND "+placeReviewAccessSQL, id, claims.UserID).Scan(&count, &avg); e != nil {
		httpx.Error(w, 503, "reviews unavailable")
		return
	}
	rows, e := tx.Query(ctx, "SELECT "+placeReviewColumns+" FROM place_reviews v JOIN users u ON u.id=v.user_id WHERE v.place_id=$1 AND "+placeReviewAccessSQL+" AND v.id<$3 ORDER BY v.id DESC LIMIT $4", id, claims.UserID, before, limit+1)
	if e != nil {
		httpx.Error(w, 503, "reviews unavailable")
		return
	}
	items := []placeReview{}
	for rows.Next() {
		v, e := scanPlaceReview(rows)
		if e != nil {
			rows.Close()
			httpx.Error(w, 503, "reviews unavailable")
			return
		}
		items = append(items, v)
	}
	e = rows.Err()
	rows.Close()
	if e != nil {
		httpx.Error(w, 503, "reviews unavailable")
		return
	}
	var next *int64
	if len(items) > limit {
		items = items[:limit]
		next = &items[len(items)-1].ID
	}
	if e = tx.Commit(ctx); e != nil {
		httpx.Error(w, 503, "reviews unavailable")
		return
	}
	out := map[string]any{"reviews": items, "reviewCount": count, "nextBefore": next}
	if avg != nil {
		out["averageRating"] = *avg
	}
	httpx.JSON(w, 200, out)
}
func (s *server) placeReviewWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private,no-store")
	id := r.PathValue("place")
	if len(id) > 48 || id == "" {
		httpx.Error(w, 400, "invalid place")
		return
	}
	if !s.allowFeedWrite(w, r, "place-review-write", 20, time.Hour) {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	var exists bool
	if e := s.db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM places WHERE id=$1)", id).Scan(&exists); e != nil {
		httpx.Error(w, 503, "review unavailable")
		return
	}
	if !exists {
		httpx.Error(w, 404, "place not found")
		return
	}
	if r.Method == http.MethodDelete {
		// Moderated reviews remain tombstones so deletion cannot bypass removal.
		// Their text is cleared when the author explicitly deletes their review.
		tx, e := s.db.Begin(ctx)
		if e != nil {
			httpx.Error(w, 503, "review unavailable")
			return
		}
		defer tx.Rollback(ctx)
		if _, e = tx.Exec(ctx, "DELETE FROM place_reviews WHERE place_id=$1 AND user_id=$2 AND removed_at IS NULL", id, claims.UserID); e != nil {
			httpx.Error(w, 503, "review unavailable")
			return
		}
		if _, e = tx.Exec(ctx, "UPDATE place_reviews SET comment='',original_language='' WHERE place_id=$1 AND user_id=$2 AND removed_at IS NOT NULL", id, claims.UserID); e != nil || tx.Commit(ctx) != nil {
			httpx.Error(w, 503, "review unavailable")
			return
		}
		w.WriteHeader(204)
		return
	}
	var b struct {
		Rating           int    `json:"rating"`
		Comment          string `json:"comment"`
		OriginalLanguage string `json:"originalLanguage"`
	}
	if !marketBody(w, r, &b) {
		return
	}
	b.Comment = strings.TrimSpace(b.Comment)
	b.OriginalLanguage = languagecatalog.Normalize(b.OriginalLanguage)
	if b.Rating < 1 || b.Rating > 5 || !utf8.ValidString(b.Comment) || utf8.RuneCountInString(b.Comment) > 1000 || strings.ContainsRune(b.Comment, 0) || (b.OriginalLanguage != "" && !languagecatalog.Valid(b.OriginalLanguage)) || (b.Comment != "" && b.OriginalLanguage == "") {
		httpx.Error(w, 400, "invalid rating, comment or original language")
		return
	}
	tx, e := s.db.Begin(ctx)
	if e != nil {
		httpx.Error(w, 503, "review unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var reviewID int64
	e = tx.QueryRow(ctx, `INSERT INTO place_reviews(place_id,user_id,rating,comment,original_language) VALUES($1,$2,$3,$4,$5)
 ON CONFLICT(place_id,user_id) DO UPDATE SET rating=EXCLUDED.rating,comment=EXCLUDED.comment,original_language=EXCLUDED.original_language,updated_at=NOW()
 WHERE place_reviews.removed_at IS NULL RETURNING id`, id, claims.UserID, b.Rating, b.Comment, b.OriginalLanguage).Scan(&reviewID)
	if errors.Is(e, pgx.ErrNoRows) {
		httpx.Error(w, 409, "review removed by moderation")
		return
	}
	if e != nil {
		httpx.Error(w, 503, "review unavailable")
		return
	}
	v, e := scanPlaceReview(tx.QueryRow(ctx, "SELECT "+placeReviewColumns+" FROM place_reviews v JOIN users u ON u.id=v.user_id WHERE v.id=$1", reviewID))
	if e != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "review unavailable")
		return
	}
	httpx.JSON(w, 200, v)
}
