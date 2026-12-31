package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strconv"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

func lockFollowPair(ctx context.Context, tx pgx.Tx, a, b int64) error {
	low, high := orderedUserPair(a, b)
	_, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", fmt.Sprintf("chatnet:follow:%d:%d", low, high))
	return err
}

func (s *server) registerUserFollows(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("PUT /api/users/{id}/follow", wrap(s.changeUserFollow))
	mux.Handle("DELETE /api/users/{id}/follow", wrap(s.changeUserFollow))
	mux.Handle("GET /api/users/{id}/followers", wrap(func(w http.ResponseWriter, r *http.Request) { s.listUserFollows(w, r, true) }))
	mux.Handle("GET /api/users/{id}/following", wrap(func(w http.ResponseWriter, r *http.Request) { s.listUserFollows(w, r, false) }))
}

func (s *server) changeUserFollow(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	target, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if target == claims.UserID {
		httpx.Error(w, 400, "cannot follow yourself")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot update follow")
		return
	}
	defer tx.Rollback(ctx)
	if err = lockFollowPair(ctx, tx, claims.UserID, target); err != nil {
		httpx.Error(w, 503, "cannot update follow")
		return
	}
	follow := r.Method == http.MethodPut
	var notified bool
	if follow {
		var exists, blocked bool
		err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM users WHERE id=$2),
   EXISTS(SELECT 1 FROM user_blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1))`, claims.UserID, target).Scan(&exists, &blocked)
		if err != nil {
			httpx.Error(w, 503, "cannot update follow")
			return
		}
		if !exists {
			httpx.Error(w, 404, "user not found")
			return
		}
		if blocked {
			httpx.Error(w, 403, "follow unavailable")
			return
		}
		if _, err = tx.Exec(ctx, "INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2) ON CONFLICT DO NOTHING", claims.UserID, target); err != nil {
			httpx.Error(w, 503, "cannot update follow")
			return
		}
		var id int64
		err = tx.QueryRow(ctx, "INSERT INTO user_follow_notifications(user_id,actor_id) VALUES($2,$1) ON CONFLICT(user_id,actor_id) DO NOTHING RETURNING id", claims.UserID, target).Scan(&id)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 503, "cannot update follow")
			return
		}
		notified = err == nil
	} else {
		if _, err = tx.Exec(ctx, "DELETE FROM user_follows WHERE follower_id=$1 AND followed_id=$2", claims.UserID, target); err != nil {
			httpx.Error(w, 503, "cannot update follow")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "cannot update follow")
		return
	}
	if notified {
		s.publishConversationEvent(ctx, []int64{target}, realtimeEvent{Type: "feed.notification.updated"})
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"userId": target, "isFollowing": follow})
}

type followProfileStats struct {
	FollowersCount int64 `json:"followersCount"`
	FollowingCount int64 `json:"followingCount"`
	IsFollowing    bool  `json:"isFollowing"`
}

func (s *server) followStats(ctx context.Context, target, viewer int64) (followProfileStats, error) {
	var result followProfileStats
	// Both ends of a follow or block are non-null; reuse the viewer block set
	// instead of probing it for every row of each count.
	err := s.db.QueryRow(ctx, `WITH viewer_blocks AS MATERIALIZED (
  SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
  UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id=$2
 ) SELECT
  (SELECT count(*) FROM user_follows f WHERE f.followed_id=$1 AND f.follower_id NOT IN (SELECT id FROM viewer_blocks)),
  (SELECT count(*) FROM user_follows f WHERE f.follower_id=$1 AND f.followed_id NOT IN (SELECT id FROM viewer_blocks)),
  EXISTS(SELECT 1 FROM user_follows WHERE follower_id=$2 AND followed_id=$1)`, target, viewer).Scan(&result.FollowersCount, &result.FollowingCount, &result.IsFollowing)
	return result, err
}

type followUser struct {
	ID                 int64  `json:"id"`
	Username           string `json:"username"`
	DisplayName        string `json:"displayName"`
	AvatarSet          bool   `json:"avatarSet"`
	MutualFriendsCount *int64 `json:"mutualFriendsCount,omitempty"`
}

func (s *server) listUserFollows(w http.ResponseWriter, r *http.Request, followers bool) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	target, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	limit := 20
	if raw := r.URL.Query().Get("limit"); raw != "" {
		v, err := strconv.Atoi(raw)
		if err != nil || v < 1 || v > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = v
	}
	var before int64
	if raw := r.URL.Query().Get("before"); raw != "" {
		v, err := strconv.ParseInt(raw, 10, 64)
		if err != nil || v <= 0 {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = v
	}
	ctx := r.Context()
	var visible bool
	if err := s.db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM users u WHERE u.id=$1 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
  (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocked_id=$2 AND b.blocker_id=u.id)))`, target, claims.UserID).Scan(&visible); err != nil {
		httpx.Error(w, 503, "cannot load follows")
		return
	}
	if !visible {
		httpx.Error(w, 404, "user not found")
		return
	}
	owner, other := "f.follower_id", "f.followed_id"
	if followers {
		owner, other = other, owner
	}
	rows, err := s.db.Query(ctx, `SELECT u.id,u.username,u.display_name,COALESCE(u.avatar_ref,'')<>''
 FROM user_follows f JOIN users u ON u.id=`+other+` WHERE `+owner+`=$1 AND ($3::bigint=0 OR u.id<$3)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocked_id=$2 AND b.blocker_id=u.id))
 ORDER BY u.id DESC LIMIT $4`, target, claims.UserID, before, limit+1)
	if err != nil {
		httpx.Error(w, 503, "cannot load follows")
		return
	}
	defer rows.Close()
	items := []followUser{}
	for rows.Next() {
		var u followUser
		if err = rows.Scan(&u.ID, &u.Username, &u.DisplayName, &u.AvatarSet); err != nil {
			httpx.Error(w, 503, "cannot load follows")
			return
		}
		items = append(items, u)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load follows")
		return
	}
	var next int64
	if len(items) > limit {
		items = items[:limit]
		next = items[limit-1].ID
	}
	w.Header().Set("Cache-Control", "no-store")
	rows.Close()
	page := make([]int64, 0, len(items))
	for _, item := range items {
		page = append(page, item.ID)
	}
	counts, err := database.MutualFriendsCounts(r.Context(), s.db, claims.UserID, page)
	if err != nil {
		httpx.Error(w, 503, "cannot load mutual friends")
		return
	}
	for i := range items {
		items[i].MutualFriendsCount = counts[items[i].ID]
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}
