package main

import (
	"net/http"
	"strconv"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
)

type reactionUser struct {
	UserID             int64  `json:"userId"`
	Username           string `json:"username"`
	DisplayName        string `json:"displayName"`
	Emoji              string `json:"emoji"`
	MutualFriendsCount *int64 `json:"mutualFriendsCount,omitempty"`
}

func (s *server) listPostReactionUsers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.canReadPost(r.Context(), id, claims.UserID) {
		httpx.Error(w, http.StatusNotFound, "post not found")
		return
	}

	offset := 0
	if raw := r.URL.Query().Get("offset"); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 0 || parsed > 10000 {
			httpx.Error(w, http.StatusBadRequest, "invalid offset")
			return
		}
		offset = parsed
	}

	emoji := r.URL.Query().Get("emoji")
	if len(emoji) > 32 {
		httpx.Error(w, http.StatusBadRequest, "invalid emoji")
		return
	}

	// Reaction authors and both block endpoints are non-null; hash the viewer's block set once rather than probing each reaction.
	rows, err := s.db.Query(r.Context(), `
    SELECT pl.user_id, u.username, u.display_name, pl.emoji
    FROM post_likes pl JOIN users u ON u.id=pl.user_id
    WHERE pl.post_id=$1 AND ($4 = '' OR pl.emoji = $4) AND pl.user_id NOT IN (
      SELECT blocked_id FROM user_blocks WHERE blocker_id=$2
      UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id=$2)
    ORDER BY pl.created_at DESC, pl.user_id DESC
    LIMIT 51 OFFSET $3
  `, id, claims.UserID, offset, emoji)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load reaction users")
		return
	}
	defer rows.Close()

	items := make([]reactionUser, 0, 50)
	hasMore := false
	for rows.Next() {
		var item reactionUser
		if err := rows.Scan(&item.UserID, &item.Username, &item.DisplayName, &item.Emoji); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot read reaction users")
			return
		}
		if len(items) == 50 {
			hasMore = true
			break
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot read reaction users")
		return
	}
	rows.Close()
	page := make([]int64, 0, len(items))
	for _, item := range items {
		page = append(page, item.UserID)
	}
	counts, e := database.MutualFriendsCounts(r.Context(), s.db, claims.UserID, page)
	if e != nil {
		httpx.Error(w, 503, "cannot load mutual friends")
		return
	}
	for i := range items {
		items[i].MutualFriendsCount = counts[items[i].UserID]
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"items": items, "hasMore": hasMore})
}
func (s *server) listCommentReactionUsers(w http.ResponseWriter, r *http.Request) {
	postID, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	commentID, ok := feedID(w, r.PathValue("commentId"))
	if !ok {
		return
	}
	offset := 0
	if raw := r.URL.Query().Get("offset"); raw != "" {
		parsed, err := strconv.Atoi(raw)
		if err != nil || parsed < 0 || parsed > 10000 {
			httpx.Error(w, http.StatusBadRequest, "invalid offset")
			return
		}
		offset = parsed
	}
	emoji := r.URL.Query().Get("emoji")
	if len(emoji) > 32 {
		httpx.Error(w, http.StatusBadRequest, "invalid emoji")
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), `
		SELECT COALESCE(participant.user_id,0), COALESCE(participant.username,''), COALESCE(participant.display_name,'')
		FROM comments c JOIN posts p ON p.id=c.post_id AND c.moderation_removed_at IS NULL
		LEFT JOIN LATERAL (
			SELECT l.user_id, u.username, u.display_name
			FROM comment_likes l JOIN users u ON u.id=l.user_id
			WHERE l.comment_id=c.id AND ($5='' OR $5='❤️')
			AND l.user_id NOT IN (
				SELECT blocked_id FROM user_blocks WHERE blocker_id=$2
				UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id=$2)
			ORDER BY l.user_id DESC LIMIT 51 OFFSET $4
		) participant ON true
		WHERE p.id=$1 AND c.id=$3 AND `+feedAccessSQL+`
		AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
			(b.blocker_id=$2 AND b.blocked_id=c.user_id) OR
			(b.blocked_id=$2 AND b.blocker_id=c.user_id))
		ORDER BY participant.user_id DESC
	`, postID, claims.UserID, commentID, offset, emoji)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load reaction users")
		return
	}
	defer rows.Close()
	items := make([]reactionUser, 0, 50)
	visible, hasMore := false, false
	for rows.Next() {
		visible = true
		var item reactionUser
		if err := rows.Scan(&item.UserID, &item.Username, &item.DisplayName); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot read reaction users")
			return
		}
		if item.UserID == 0 {
			continue
		}
		if len(items) == 50 {
			hasMore = true
			break
		}
		item.Emoji = "❤️"
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot read reaction users")
		return
	}
	if !visible {
		httpx.Error(w, http.StatusNotFound, "comment not found")
		return
	}
	rows.Close()
	page := make([]int64, 0, len(items))
	for _, item := range items {
		page = append(page, item.UserID)
	}
	counts, e := database.MutualFriendsCounts(r.Context(), s.db, claims.UserID, page)
	if e != nil {
		httpx.Error(w, 503, "cannot load mutual friends")
		return
	}
	for i := range items {
		items[i].MutualFriendsCount = counts[items[i].UserID]
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"items": items, "hasMore": hasMore})
}
