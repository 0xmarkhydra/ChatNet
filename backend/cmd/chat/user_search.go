package main

import (
	"fmt"
	"net/http"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
)

func (s *server) suggestUsers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())

	rows, err := s.db.Query(r.Context(), `
		WITH my_groups AS (
			SELECT cm.conversation_id
			FROM conversation_members cm
			JOIN conversations c ON c.id=cm.conversation_id
			WHERE cm.user_id=$1 AND c.type='group'
		),
		shared_groups AS (
			SELECT cm.user_id, COUNT(*)::int AS mutual_groups
			FROM conversation_members cm
			JOIN my_groups mg ON mg.conversation_id=cm.conversation_id
			WHERE cm.user_id<>$1
			GROUP BY cm.user_id
		),
		direct_contacts AS (
			SELECT other.user_id
			FROM conversations c
			JOIN conversation_members mine
				ON mine.conversation_id=c.id AND mine.user_id=$1
			JOIN conversation_members other
				ON other.conversation_id=c.id AND other.user_id<>$1
			WHERE c.type='direct'
		)
		SELECT u.id,u.username,u.display_name,u.show_online_status,COALESCE(sg.mutual_groups,0)
		FROM users u
		LEFT JOIN shared_groups sg ON sg.user_id=u.id
		WHERE u.id<>$1
		  AND (u.searchable_by_username OR u.searchable_by_name)
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b
		    WHERE (b.blocker_id=$1 AND b.blocked_id=u.id)
		       OR (b.blocker_id=u.id AND b.blocked_id=$1)
		  )
		  AND NOT EXISTS (
			SELECT 1 FROM direct_contacts dc WHERE dc.user_id=u.id
		  )
		  AND NOT EXISTS (
		    SELECT 1 FROM friend_connections f
		    WHERE f.user_low=LEAST($1,u.id) AND f.user_high=GREATEST($1,u.id)
		      AND f.status='accepted'
		  )
		ORDER BY COALESCE(sg.mutual_groups,0) DESC, u.created_at DESC
		LIMIT 10`, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load friend suggestions")
		return
	}
	defer rows.Close()

	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var username, displayName string
		var showOnline bool
		var mutualGroups int
		if rows.Scan(&id, &username, &displayName, &showOnline, &mutualGroups) != nil {
			continue
		}

		reason := "Gợi ý trên ChatNet"
		if mutualGroups == 1 {
			reason = "1 nhóm chung"
		} else if mutualGroups > 1 {
			reason = fmt.Sprintf("%d nhóm chung", mutualGroups)
		}

		items = append(items, map[string]any{
			"id":           id,
			"username":     username,
			"displayName":  displayName,
			"online":       showOnline && s.redis.Exists(r.Context(), presenceKey(id)).Val() > 0,
			"mutualGroups": mutualGroups,
			"reason":       reason,
		})
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load people")
		return
	}
	rows.Close()
	if !s.addMutualFriendCounts(w, r, claims.UserID, items) {
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) searchUsers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	q := strings.ToLower(strings.TrimSpace(r.URL.Query().Get("q")))
	q = strings.TrimPrefix(q, "@")
	if len(q) > 254 {
		httpx.Error(w, http.StatusBadRequest, "search query must be <= 254 bytes")
		return
	}
	if len(q) < 1 {
		httpx.JSON(w, http.StatusOK, []any{})
		return
	}

	rows, err := s.db.Query(r.Context(), `
		SELECT id,username,display_name,show_online_status
		FROM users
		WHERE id<>$1
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b
		    WHERE (b.blocker_id=$1 AND b.blocked_id=users.id)
		       OR (b.blocker_id=users.id AND b.blocked_id=$1)
		  )
		  AND (
			(searchable_by_username AND strpos(`+searchx.FoldSQL("username")+`, `+searchx.FoldSQL("$2")+`)>0)
			OR (searchable_by_email AND lower(email)=$2)
			OR (searchable_by_name AND strpos(`+searchx.FoldSQL("display_name")+`, `+searchx.FoldSQL("$2")+`)>0)
		  )
		ORDER BY
		  CASE
			WHEN searchable_by_username AND lower(username)=$2 THEN 0
			WHEN searchable_by_email AND lower(email)=$2 THEN 1
			WHEN searchable_by_username AND strpos(`+searchx.FoldSQL("username")+`, `+searchx.FoldSQL("$2")+`)=1 THEN 2
			WHEN searchable_by_username AND strpos(`+searchx.FoldSQL("username")+`, `+searchx.FoldSQL("$2")+`)>0 THEN 3
			WHEN searchable_by_name AND strpos(`+searchx.FoldSQL("display_name")+`, `+searchx.FoldSQL("$2")+`)=1 THEN 4
			ELSE 5
		  END,
		  username ASC
		LIMIT 20`, claims.UserID, q)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot search users")
		return
	}
	defer rows.Close()

	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var username, displayName string
		var showOnline bool
		if rows.Scan(&id, &username, &displayName, &showOnline) == nil {
			items = append(items, map[string]any{
				"id": id, "username": username, "displayName": displayName,
				"online": showOnline && s.redis.Exists(r.Context(), presenceKey(id)).Val() > 0,
			})
		}
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load people")
		return
	}
	rows.Close()
	if !s.addMutualFriendCounts(w, r, claims.UserID, items) {
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

// addMutualFriendCounts adds mutualFriendsCount to each listed person, in one
// query for the page. It answers 503 and false when the count is unavailable.
func (s *server) addMutualFriendCounts(w http.ResponseWriter, r *http.Request, viewerID int64, items []map[string]any) bool {
	page := make([]int64, 0, len(items))
	for _, item := range items {
		page = append(page, item["id"].(int64))
	}
	counts, err := database.MutualFriendsCounts(r.Context(), s.db, viewerID, page)
	if err != nil {
		httpx.Error(w, 503, "cannot load mutual friends")
		return false
	}
	for _, item := range items {
		if n := counts[item["id"].(int64)]; n != nil {
			item["mutualFriendsCount"] = *n
		}
	}
	return true
}
