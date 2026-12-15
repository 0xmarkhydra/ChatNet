package main

import (
	"net/http"
	"time"

	"chatnet/internal/httpx"
)

func (s *server) hubLocalPreference(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	uid := hubActor(r)
	if r.Method == "PUT" {
		var v struct {
			Enabled *bool `json:"enabled"`
		}
		if !hubDecode(w, r, &v) {
			return
		}
		if v.Enabled == nil {
			httpx.Error(w, 400, "invalid preference")
			return
		}
		if !s.allowFeedWrite(w, r, "hub-local", 20, time.Minute) {
			return
		}
		_, err := s.db.Exec(r.Context(), `INSERT INTO travel_local_preferences(user_id,enabled) VALUES($1,$2) ON CONFLICT(user_id) DO UPDATE SET enabled=EXCLUDED.enabled`, uid, *v.Enabled)
		if err != nil {
			hubError(w, err)
			return
		}
		w.WriteHeader(204)
		return
	}
	var enabled bool
	err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM travel_local_preferences WHERE user_id=$1 AND enabled)`, uid).Scan(&enabled)
	if err != nil {
		hubError(w, err)
		return
	}
	httpx.JSON(w, 200, map[string]bool{"enabled": enabled})
}

type hubLocal struct {
	UserID      int64  `json:"userId"`
	Username    string `json:"username"`
	Posts       int    `json:"posts"`
	ExamplePost int64  `json:"examplePost"`
}

func (s *server) hubLocals(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	if !s.allowFeedWrite(w, r, "hub-locals", 30, time.Minute) {
		return
	}
	place := r.URL.Query().Get("place")
	if place == "" || len(place) > 48 {
		httpx.Error(w, 400, "select a place")
		return
	}
	before, ok := hubCursor(w, r)
	if !ok {
		return
	}
	// Rank only consenting authors with public, non-community, explicitly tagged posts.
	// Never use GPS, a private trip, profile city or inferred residency.
	rows, err := s.db.Query(r.Context(), `SELECT u.id,u.username,count(*)::int,max(p.id)
 FROM travel_local_preferences lp JOIN users u ON u.id=lp.user_id JOIN posts p ON p.user_id=u.id JOIN places pl ON pl.id=p.place_id
 WHERE lp.enabled AND u.searchable_by_username AND u.id<>$2 AND ($3::bigint=0 OR u.id<$3)
 AND p.visibility='public' AND p.community_id IS NULL AND p.repost_of IS NULL
 AND (pl.id=$1 OR pl.province_code=(SELECT province_code FROM places WHERE id=$1 AND kind='province'))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))
 GROUP BY u.id,u.username HAVING count(*)>=1 ORDER BY u.id DESC LIMIT 31`, place, hubActor(r), before)
	if err != nil {
		hubError(w, err)
		return
	}
	defer rows.Close()
	items := []hubLocal{}
	for rows.Next() {
		var v hubLocal
		if err = rows.Scan(&v.UserID, &v.Username, &v.Posts, &v.ExamplePost); err != nil {
			hubError(w, err)
			return
		}
		items = append(items, v)
	}
	if err = rows.Err(); err != nil {
		hubError(w, err)
		return
	}
	more := len(items) > 30
	if more {
		items = items[:30]
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "hasMore": more})
}
