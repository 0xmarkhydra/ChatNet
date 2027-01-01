package main

import (
	"context"
	"net/http"
	"time"

	traveldomain "chatnet/cmd/feed/internal/travel"
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// Ẩm thực (Master, 22/12/2026): 15 public check-in posts tagged #amthuc.
const travelFoodTag = "#amthuc"

// travelFoodSQL lists the first check-ins that carry the tag as a whole
// word, oldest first; $1 is the owner, $2 the viewer, $3 the target.
var travelFoodSQL = `SELECT p.created_at FROM posts p
 WHERE p.user_id=$1 AND p.visibility='public' AND p.community_id IS NULL AND p.repost_of IS NULL
 AND (p.publish_location IS NOT NULL OR p.content LIKE '📍 %')
 AND p.content ~* '(^|[^[:alnum:]_])` + travelFoodTag + `([^[:alnum:]_]|$)'
 AND ` + feedAccessSQL + ` ORDER BY p.created_at, p.id LIMIT $3`

func (s *server) updateTravelPinnedBadge(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	var body struct {
		Badge string `json:"badge"`
	}
	if !travelDecode(w, r, &body) {
		return
	}
	if body.Badge != "" && !traveldomain.ValidBadgeID(body.Badge) {
		httpx.Error(w, 400, "invalid badge")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-settings", 30, time.Minute) {
		return
	}
	// Pinning a locked badge is harmless: the summary only shows a pin
	// while that badge is unlocked, so no geography lookup is needed here.
	var pinned *string
	if body.Badge != "" {
		pinned = &body.Badge
	}
	_, err := s.db.Exec(r.Context(), `INSERT INTO travel_passport_settings(user_id,pinned_badge) VALUES($1,$2)
 ON CONFLICT(user_id) DO UPDATE SET pinned_badge=EXCLUDED.pinned_badge`, claims.UserID, pinned)
	if err != nil {
		httpx.Error(w, 503, "travel settings unavailable")
		return
	}
	httpx.JSON(w, 200, body)
}

func travelFoodPosts(ctx context.Context, tx pgx.Tx, owner, viewer int64) ([]time.Time, error) {
	rows, err := tx.Query(ctx, travelFoodSQL, owner, viewer, traveldomain.FoodTarget)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []time.Time
	for rows.Next() {
		var t time.Time
		if err := rows.Scan(&t); err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, rows.Err()
}
