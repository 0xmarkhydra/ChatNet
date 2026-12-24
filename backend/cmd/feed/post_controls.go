package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

func (s *server) setPostComments(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in struct {
		Enabled *bool `json:"enabled"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || in.Enabled == nil {
		httpx.Error(w, 400, "invalid comment setting")
		return
	}
	var enabled bool
	err := s.db.QueryRow(r.Context(), `UPDATE posts p SET comments_enabled=$3 WHERE p.id=$1 AND p.user_id=$2
 AND p.repost_kind IS DISTINCT FROM 'quick' AND `+directPostAccessSQL+` RETURNING comments_enabled`, id, c.UserID, *in.Enabled).Scan(&enabled)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "comment setting unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]bool{"commentsEnabled": enabled})
}

// Archiving is independent of the original visibility so restoring never
// rewrites the audience or strips the post's existing engagement.
func (s *server) setPostArchive(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var in struct {
		Archived *bool `json:"archived"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || in.Archived == nil {
		httpx.Error(w, 400, "invalid archive setting")
		return
	}
	var archived bool
	var communityID *int64
	err := s.db.QueryRow(r.Context(), `UPDATE posts p SET archived_at=CASE WHEN $3 THEN COALESCE(p.archived_at,NOW()) ELSE NULL END
 WHERE p.id=$1 AND p.user_id=$2 AND `+directPostAccessSQL+` RETURNING archived_at IS NOT NULL,community_id`, id, c.UserID, *in.Archived).Scan(&archived, &communityID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "post archive unavailable")
		return
	}
	if communityID == nil {
		s.publishTravelUpdate(r.Context(), travelScopePosts, c.UserID)
	}
	httpx.JSON(w, 200, map[string]bool{"archived": archived})
}
