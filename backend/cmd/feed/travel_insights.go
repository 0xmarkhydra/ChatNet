package main

import (
	"context"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
)

// Explicit check-ins use the first line produced by composePostContent.
// Device publication coordinates alone are not a journal memory.
const travelMemorySQL = `p.moderation_removed_at IS NULL AND p.community_id IS NULL AND p.repost_of IS NULL AND
	btrim(split_part(p.content, chr(10), 1)) LIKE '📍 %' AND
	char_length(btrim(split_part(p.content, chr(10), 1))) > 2`

func travelReadFilters(r *http.Request) (string, int, bool) {
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	if q != "" && !validTravelText(q, 120) {
		return "", 0, false
	}
	var year int
	if raw := r.URL.Query().Get("year"); raw != "" {
		var err error
		year, err = strconv.Atoi(raw)
		if err != nil || year < 1900 || year > 2100 {
			return "", 0, false
		}
	}
	return q, year, true
}

type travelMemory struct {
	PostID     int64     `json:"postId"`
	Content    string    `json:"content"`
	CreatedAt  time.Time `json:"createdAt"`
	MediaCount int       `json:"mediaCount"`
}

func (s *server) listTravelCheckins(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-read", 60)
	if !ok {
		return
	}
	q, year, ok := travelReadFilters(r)
	if !ok {
		httpx.Error(w, 400, "invalid travel filters")
		return
	}
	limit := 20
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	var before int64
	if raw := r.URL.Query().Get("before"); raw != "" {
		n, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || n <= 0 {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = n
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	// Search literal text, not SQL LIKE wildcards. Scope before pagination.
	rows, err := s.db.Query(ctx, `SELECT p.id,p.content,p.created_at,
		(SELECT count(*) FROM post_attachments a WHERE a.post_id=p.id AND a.kind IN ('image','video'))
		FROM posts p WHERE p.user_id=$1 AND `+travelMemorySQL+`
		AND ($2::bigint=0 OR p.id<$2)
		AND ($3::int=0 OR extract(year FROM p.created_at AT TIME ZONE 'UTC')=$3)
		AND ($4='' OR strpos(`+searchx.FoldSQL("p.content")+`,`+searchx.FoldSQL("$4")+`)>0)
		ORDER BY p.id DESC LIMIT $5`, userID, before, year, q, limit+1)
	if err != nil {
		httpx.Error(w, 503, "travel check-ins unavailable")
		return
	}
	defer rows.Close()
	items := []travelMemory{}
	for rows.Next() {
		var item travelMemory
		if err := rows.Scan(&item.PostID, &item.Content, &item.CreatedAt, &item.MediaCount); err != nil {
			httpx.Error(w, 503, "travel check-ins unavailable")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "travel check-ins unavailable")
		return
	}
	var next *int64
	if len(items) > limit {
		items = items[:limit]
		value := items[len(items)-1].PostID
		next = &value
	}
	httpx.JSON(w, 200, map[string]any{"checkins": items, "nextCursor": next})
}

type travelAnnualRow struct {
	Year          int `json:"year"`
	TripsCount    int `json:"tripsCount"`
	CheckinsCount int `json:"checkinsCount"`
	MemoriesCount int `json:"memoriesCount"`
}

// Aggregate complete owner history, independent of loaded pages. First-visit
// country/province years remain available in the existing passport response.
func (s *server) travelAnnual(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-read", 60)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `WITH trips AS (
		SELECT extract(year FROM start_date)::int AS year,count(*) AS trips
		FROM travel_trips WHERE user_id=$1 GROUP BY 1
	), media_sources AS (
		SELECT extract(year FROM p.created_at AT TIME ZONE 'UTC')::int AS year,
			count(*) AS checkins, sum((SELECT count(*) FROM post_attachments a WHERE a.post_id=p.id AND a.kind IN ('image','video')))::bigint AS media
		FROM posts p WHERE p.user_id=$1 AND `+travelMemorySQL+` GROUP BY 1
    UNION ALL
    SELECT extract(year FROM created_at AT TIME ZONE 'UTC')::int, 0, count(*)
    FROM travel_memories WHERE user_id=$1 GROUP BY 1
  ), memories AS (
    SELECT year,sum(checkins)::bigint AS checkins,sum(media)::bigint AS media FROM media_sources GROUP BY year
  ) SELECT coalesce(t.year,m.year),coalesce(t.trips,0),coalesce(m.checkins,0),coalesce(m.media,0)
	FROM trips t FULL OUTER JOIN memories m ON m.year=t.year ORDER BY 1 DESC`, userID)
	if err != nil {
		httpx.Error(w, 503, "travel annual summary unavailable")
		return
	}
	defer rows.Close()
	items := []travelAnnualRow{}
	for rows.Next() {
		var item travelAnnualRow
		if err := rows.Scan(&item.Year, &item.TripsCount, &item.CheckinsCount, &item.MemoriesCount); err != nil {
			httpx.Error(w, 503, "travel annual summary unavailable")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "travel annual summary unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"years": items})
}
