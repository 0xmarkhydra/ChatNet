package main

import (
	"context"
	"net/http"
	"sort"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// Sovo design page 07b: six travel badges, each worth XP by rarity. Progress
// is derived from the same verified check-ins as the passport counts, so no
// badge state is stored except the owner's pinned choice.
type travelBadge struct {
	ID         string     `json:"id"`
	Rarity     string     `json:"rarity"`
	XP         int        `json:"xp"`
	Current    int        `json:"current"`
	Target     int        `json:"target"`
	Unlocked   bool       `json:"unlocked"`
	UnlockedAt *time.Time `json:"unlockedAt,omitempty"`
	// RulePending marks a badge whose earning rule is not approved yet; it
	// is shown as coming soon and never unlocks. No badge uses it today.
	RulePending bool `json:"rulePending,omitempty"`
}

type travelLevel struct {
	XP        int `json:"xp"`
	Level     int `json:"level"`
	LevelAt   int `json:"levelAt"`
	NextLevel int `json:"nextLevelAt,omitempty"`
}

const (
	badgeDeparture     = "departure"
	badgeCrossVietnam  = "cross_vietnam"
	badgeEastAsia      = "east_asia"
	badgeTenCountries  = "ten_countries"
	badgeLocalFood     = "local_food"
	badgeGlobalExplore = "global_explorer"
)

var travelBadgeOrder = []string{badgeDeparture, badgeCrossVietnam, badgeEastAsia, badgeTenCountries, badgeLocalFood, badgeGlobalExplore}

// East Asia as in the design sample (JP · KR · TW) plus the rest of the
// region. TW resolves under CN in the bundled boundaries but stays listed for
// operator-supplied data.
var travelEastAsia = map[string]bool{"CN": true, "HK": true, "JP": true, "KP": true, "KR": true, "MN": true, "MO": true, "TW": true}

// Ẩm thực (Master, 22/12/2026): 15 public check-in posts tagged #amthuc.
const travelFoodTag = "#amthuc"
const travelFoodTarget = 15

// travelFoodSQL lists the first check-ins that carry the tag as a whole
// word, oldest first; $1 is the owner, $2 the viewer, $3 the target.
var travelFoodSQL = `SELECT p.created_at FROM posts p
 WHERE p.user_id=$1 AND p.visibility='public' AND p.community_id IS NULL AND p.repost_of IS NULL
 AND (p.publish_location IS NOT NULL OR p.content LIKE '📍 %')
 AND p.content ~* '(^|[^[:alnum:]_])` + travelFoodTag + `([^[:alnum:]_]|$)'
 AND ` + feedAccessSQL + ` ORDER BY p.created_at, p.id LIMIT $3`

// Level thresholds from the XP meter: Lv.1 Đồng 500 … Lv.5 Kim cương 5000.
var travelLevelThresholds = []int{500, 1200, 2000, 3000, 5000}

func validTravelBadgeID(id string) bool {
	for _, b := range travelBadgeOrder {
		if b == id {
			return true
		}
	}
	return false
}

// nthVisit returns when the n-th distinct place (1-based) was first reached.
func nthVisit(visits []travelVisit, n int) *time.Time {
	if n < 1 || len(visits) < n {
		return nil
	}
	times := make([]time.Time, len(visits))
	for i, v := range visits {
		times[i] = v.FirstVisitedAt
	}
	sort.Slice(times, func(i, j int) bool { return times[i].Before(times[j]) })
	t := times[n-1]
	return &t
}

func countBadge(id, rarity string, xp int, visits []travelVisit, target int) travelBadge {
	b := travelBadge{ID: id, Rarity: rarity, XP: xp, Current: min(len(visits), target), Target: target}
	if at := nthVisit(visits, target); at != nil {
		b.Unlocked, b.UnlockedAt = true, at
	}
	return b
}

func travelBadgeProgress(provinces, countries []travelVisit, foodPosts []time.Time) []travelBadge {
	var eastAsia []travelVisit
	for _, c := range countries {
		if travelEastAsia[c.Code] {
			eastAsia = append(eastAsia, c)
		}
	}
	return []travelBadge{
		countBadge(badgeDeparture, "common", 100, countries, 1),
		countBadge(badgeCrossVietnam, "rare", 250, provinces, 10),
		countBadge(badgeEastAsia, "epic", 500, eastAsia, 3),
		countBadge(badgeTenCountries, "epic", 500, countries, 10),
		foodBadge(foodPosts),
		countBadge(badgeGlobalExplore, "legendary", 1000, countries, 25),
	}
}

func foodBadge(posts []time.Time) travelBadge {
	b := travelBadge{ID: badgeLocalFood, Rarity: "rare", XP: 250, Current: min(len(posts), travelFoodTarget), Target: travelFoodTarget}
	if len(posts) >= travelFoodTarget {
		at := posts[travelFoodTarget-1]
		b.Unlocked, b.UnlockedAt = true, &at
	}
	return b
}

func travelLevelFor(badges []travelBadge) travelLevel {
	out := travelLevel{}
	for _, b := range badges {
		if b.Unlocked {
			out.XP += b.XP
		}
	}
	for i, at := range travelLevelThresholds {
		if out.XP >= at {
			out.Level, out.LevelAt = i+1, at
		} else {
			out.NextLevel = at
			break
		}
	}
	return out
}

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
	if body.Badge != "" && !validTravelBadgeID(body.Badge) {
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
	rows, err := tx.Query(ctx, travelFoodSQL, owner, viewer, travelFoodTarget)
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
