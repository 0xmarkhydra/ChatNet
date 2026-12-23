package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

func validPostViewSource(source string) bool {
	switch source {
	case "friends_following", "travel_community", "search_share":
		return true
	}
	return false
}

func (s *server) recordPostView(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in struct {
		Source string `json:"source"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || !validPostViewSource(in.Source) {
		httpx.Error(w, 400, "invalid view source")
		return
	}
	if !s.allowFeedWrite(w, r, "post-view", 180, time.Minute) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "post view unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var owner int64
	err = tx.QueryRow(ctx, `SELECT p.user_id FROM posts p WHERE p.id=$1 AND p.archived_at IS NULL AND `+feedAccessSQL+` FOR SHARE OF p`, id, c.UserID).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "post view unavailable")
		return
	}
	if owner != c.UserID {
		_, err = tx.Exec(ctx, `INSERT INTO post_views(post_id,viewer_id,view_day,source) VALUES($1,$2,(NOW() AT TIME ZONE 'UTC')::date,$3) ON CONFLICT DO NOTHING`, id, c.UserID, in.Source)
	}
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "post view unavailable")
		return
	}
	w.WriteHeader(204)
}

type postInsightCounts struct {
	Views          int64            `json:"views"`
	ViewsToday     int64            `json:"viewsToday"`
	ViewsYesterday int64            `json:"viewsYesterday"`
	Reactions      int64            `json:"reactions"`
	Comments       int64            `json:"comments"`
	Saves          int64            `json:"saves"`
	Reposts        int64            `json:"reposts"`
	Sources        map[string]int64 `json:"sources"`
}

func (s *server) postInsights(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var v postInsightCounts
	var friends, travel, search int64
	err := s.db.QueryRow(r.Context(), `SELECT
 counts.total,counts.today,counts.yesterday,counts.friends,counts.travel,counts.search,
 (SELECT count(*) FROM post_likes WHERE post_id=p.id),
 (SELECT count(*) FROM comments WHERE post_id=p.id AND moderation_removed_at IS NULL),
 (SELECT count(*) FROM saved_posts WHERE post_id=p.id),
 (SELECT count(*) FROM posts rp WHERE rp.repost_of=p.id AND rp.moderation_removed_at IS NULL)
 FROM posts p CROSS JOIN LATERAL (
 SELECT count(*) total,
 count(*) FILTER (WHERE view_day=(NOW() AT TIME ZONE 'UTC')::date) today,
 count(*) FILTER (WHERE view_day=(NOW() AT TIME ZONE 'UTC')::date-1) yesterday,
 count(*) FILTER (WHERE source='friends_following') friends,
 count(*) FILTER (WHERE source='travel_community') travel,
 count(*) FILTER (WHERE source='search_share') search
 FROM post_views WHERE post_id=p.id) counts
 WHERE p.id=$1 AND p.user_id=$2 AND `+directPostAccessSQL, id, c.UserID).Scan(&v.Views, &v.ViewsToday, &v.ViewsYesterday, &friends, &travel, &search, &v.Reactions, &v.Comments, &v.Saves, &v.Reposts)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "post insights unavailable")
		return
	}
	v.Sources = map[string]int64{"friends_following": friends, "travel_community": travel, "search_share": search}
	httpx.JSON(w, 200, v)
}
