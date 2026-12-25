package main

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
	"github.com/redis/go-redis/v9"
)

func (s *server) suggestUsers(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())

	// Shared-group candidates outrank every fallback; do not scan all users when they fill the page.
	rows, err := s.db.Query(r.Context(), `
		WITH viewer_blocks AS MATERIALIZED (
			SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$1
			UNION ALL SELECT blocker_id AS id FROM user_blocks WHERE blocked_id=$1
		),
		viewer_friends AS MATERIALIZED (
			SELECT user_high AS id FROM friend_connections WHERE user_low=$1 AND status='accepted'
			UNION ALL SELECT user_low AS id FROM friend_connections WHERE user_high=$1 AND status='accepted'
		),
		my_groups AS (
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
		),
		excluded AS MATERIALIZED (
			SELECT id FROM viewer_blocks
			UNION ALL SELECT id FROM viewer_friends
			UNION ALL SELECT user_id FROM direct_contacts
		),
		shared_page AS MATERIALIZED (
			SELECT u.id,u.username,u.display_name,u.show_online_status,sg.mutual_groups,u.created_at
			FROM shared_groups sg JOIN users u ON u.id=sg.user_id
			WHERE u.id<>$1 AND (u.searchable_by_username OR u.searchable_by_name)
			  AND u.id NOT IN (SELECT id FROM excluded)
			ORDER BY sg.mutual_groups DESC,u.created_at DESC LIMIT 10
		),
		fallback AS (
			SELECT u.id,u.username,u.display_name,u.show_online_status,0 AS mutual_groups,u.created_at
			FROM users u
			WHERE u.id<>$1 AND (u.searchable_by_username OR u.searchable_by_name)
			  AND u.id NOT IN (SELECT id FROM excluded)
			  AND u.id NOT IN (SELECT id FROM shared_page)
			ORDER BY u.created_at DESC LIMIT (10-(SELECT count(*) FROM shared_page))
		)
		SELECT id,username,display_name,show_online_status,mutual_groups FROM (
			SELECT * FROM shared_page UNION ALL SELECT * FROM fallback
		) page ORDER BY mutual_groups DESC,created_at DESC`, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load friend suggestions")
		return
	}
	defer rows.Close()

	items := []map[string]any{}
	var presenceIndices []int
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

		if showOnline {
			presenceIndices = append(presenceIndices, len(items))
		}
		items = append(items, map[string]any{
			"id":           id,
			"username":     username,
			"displayName":  displayName,
			"online":       false,
			"mutualGroups": mutualGroups,
			"reason":       reason,
		})
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load people")
		return
	}
	rows.Close()
	s.addDiscoveryOnline(r.Context(), items, presenceIndices)
	if !s.addMutualFriendCounts(w, r, claims.UserID, items) {
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

// ASCII lower-case text has no characters in the Vietnamese fold map.
func userSearchFoldSQL(column string) string {
	lower := "lower(" + column + ")"
	return "(CASE WHEN current_setting('server_encoding')='UTF8' AND octet_length(" + lower + ")=char_length(" + lower + ") THEN " + lower +
		" ELSE translate(" + lower + ",(SELECT from_chars FROM search_map),(SELECT to_chars FROM search_map)) END)"
}

// The map contains only one-rune folds whose ASCII target occurs in the
// needle. Omitting other folds cannot change an exact substring position.
var userSearchTermSQL = `
		WITH search_term AS MATERIALIZED (
			SELECT ` + searchx.FoldSQL("$2") + ` AS folded
		), search_map AS MATERIALIZED (
			SELECT COALESCE(string_agg(substr('` + searchx.From + `',i,1),'' ORDER BY i),'') AS from_chars,
			       COALESCE(string_agg(substr('` + searchx.To + `',i,1),'' ORDER BY i),'') AS to_chars
			FROM generate_series(1,char_length('` + searchx.From + `')) g(i)
			WHERE strpos((SELECT folded FROM search_term),substr('` + searchx.To + `',i,1))>0
		)
`

var userSearchSQL = userSearchTermSQL + `
		SELECT id,username,display_name,show_online_status
		FROM users
		WHERE id<>$1
		  AND NOT EXISTS (
		    SELECT 1 FROM user_blocks b
		    WHERE (b.blocker_id=$1 AND b.blocked_id=users.id)
		       OR (b.blocker_id=users.id AND b.blocked_id=$1)
		  )
		  AND (
			(searchable_by_username AND strpos(` + userSearchFoldSQL("username") + `, (SELECT folded FROM search_term))>0)
			OR (searchable_by_email AND lower(email)=$2)
			OR (searchable_by_name AND strpos(` + userSearchFoldSQL("display_name") + `, (SELECT folded FROM search_term))>0)
		  )
		ORDER BY
		  CASE
			WHEN searchable_by_username AND lower(username)=$2 THEN 0
			WHEN searchable_by_email AND lower(email)=$2 THEN 1
			WHEN searchable_by_username AND strpos(` + userSearchFoldSQL("username") + `, (SELECT folded FROM search_term))=1 THEN 2
			WHEN searchable_by_username AND strpos(` + userSearchFoldSQL("username") + `, (SELECT folded FROM search_term))>0 THEN 3
			WHEN searchable_by_name AND strpos(` + userSearchFoldSQL("display_name") + `, (SELECT folded FROM search_term))=1 THEN 4
			ELSE 5
		  END,
		  username ASC
		LIMIT 20`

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

	rows, err := s.db.Query(r.Context(), userSearchSQL, claims.UserID, q)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot search users")
		return
	}
	defer rows.Close()

	items := []map[string]any{}
	var presenceIndices []int
	for rows.Next() {
		var id int64
		var username, displayName string
		var showOnline bool
		if rows.Scan(&id, &username, &displayName, &showOnline) == nil {
			if showOnline {
				presenceIndices = append(presenceIndices, len(items))
			}
			items = append(items, map[string]any{
				"id": id, "username": username, "displayName": displayName,
				"online": false,
			})
		}
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load people")
		return
	}
	rows.Close()
	s.addDiscoveryOnline(r.Context(), items, presenceIndices)
	if !s.addMutualFriendCounts(w, r, claims.UserID, items) {
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

// Only issue presence reads for rows that opted in, after releasing the SQL rows.
func (s *server) addDiscoveryOnline(ctx context.Context, items []map[string]any, eligible []int) {
	if len(eligible) == 0 {
		return
	}
	pipe := s.redis.Pipeline()
	commands := make([]*redis.IntCmd, 0, len(eligible))
	for _, i := range eligible {
		commands = append(commands, pipe.Exists(ctx, presenceKey(items[i]["id"].(int64))))
	}
	_, err := pipe.Exec(ctx)
	var replyErr redis.Error
	if ctx.Err() != nil || (err != nil && !errors.As(err, &replyErr)) {
		return
	}
	for j, cmd := range commands {
		items[eligible[j]]["online"] = cmd.Err() == nil && cmd.Val() > 0
	}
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
