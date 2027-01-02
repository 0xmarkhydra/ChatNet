package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
	"encoding/json"
	"io"
	"net/http"
	"strconv"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Topic communities are public post collections, independent of chat groups.
func cleanTopic(value string) string {
	return strings.Join(strings.Fields(strings.TrimLeft(strings.TrimSpace(value), "# \t")), " ")
}
func normalizeTopic(value string) string { return strings.ToLower(cleanTopic(value)) }
func validTopic(value string) bool {
	if utf8.RuneCountInString(value) > 80 {
		return false
	}
	for _, r := range value {
		if unicode.IsControl(r) {
			return false
		}
	}
	return true
}

const maxPostTopics = 5

func normalizeTopics(raw []string) ([]string, []string, bool) {
	names, keys := []string{}, []string{}
	if len(raw) > maxPostTopics {
		return nil, nil, false
	}
	seen := map[string]bool{}
	for _, value := range raw {
		name := cleanTopic(value)
		key := normalizeTopic(name)
		if name == "" || key == "" || !validTopic(name) || !validTopic(key) {
			return nil, nil, false
		}
		if seen[key] {
			continue
		}
		seen[key] = true
		names = append(names, name)
		keys = append(keys, key)
	}
	return names, keys, true
}

type topicSummary struct {
	Key         string `json:"key"`
	Name        string `json:"name"`
	PostCount   int    `json:"postCount"`
	AuthorCount int    `json:"authorCount"`
	Category    string `json:"category,omitempty"`
	Description string `json:"description,omitempty"`
	Curated     bool   `json:"curated"`
	Preference  string `json:"preference,omitempty"`
	RecentCount int    `json:"recentCount"`
}

var topicListSQL = buildTopicListSQL(false)
var topicListExactSQL = buildTopicListSQL(true)

func buildTopicListSQL(exact bool) string {
	// Exact lookups retain the indexed canonical-key statement; broad discovery
	// scopes candidate topics and viewer relationships before aggregating posts.
	topicFilter := `NOT EXISTS (SELECT 1 FROM topic_aliases a WHERE a.alias_key=c.key)
 AND (NOT $6::boolean OR c.key=COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$1),$1)) AND ($7='' OR c.category_key=$7)
 AND ($1='' OR strpos(` + searchx.FoldSQL("c.key") + `,` + searchx.FoldSQL("$1") + `)>0 OR EXISTS (
  SELECT 1 FROM topic_aliases a WHERE a.topic_key=c.key AND strpos(` + searchx.FoldSQL("a.alias_key") + `,` + searchx.FoldSQL("$1") + `)>0))`
	scope := ""
	joins := ""
	source := "topics"
	access := feedAccessSQL + " AND t.topic_key=COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$1),$1)"
	outerFilter := "(c.curated OR v.authors >= $4) AND " + topicFilter
	if !exact {
		scope = `viewer_blocks AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
 UNION ALL SELECT blocker_id AS id FROM user_blocks WHERE blocked_id=$2
 ), viewer_friends AS MATERIALIZED (
 SELECT user_high AS id FROM friend_connections WHERE user_low=$2 AND status='accepted'
 UNION ALL SELECT user_low AS id FROM friend_connections WHERE user_high=$2 AND status='accepted'
 ), candidates AS MATERIALIZED ( SELECT c.* FROM topics c WHERE ` + topicFilter + `),`
		joins = " JOIN candidates ct ON ct.key=t.topic_key LEFT JOIN posts original ON original.id=p.repost_of"
		source = "candidates"
		// Public, unarchived, non-community posts already satisfy the direct
		// visibility predicate. Apply the same block and original-post rules.
		access = `p.moderation_removed_at IS NULL
 AND NOT EXISTS(SELECT 1 FROM viewer_blocks b WHERE b.id=p.user_id)
 AND (p.repost_of IS NULL OR (original.id IS NOT NULL AND original.visibility<>'private'
  AND original.moderation_removed_at IS NULL AND original.archived_at IS NULL
  AND NOT EXISTS(SELECT 1 FROM viewer_blocks b WHERE b.id=original.user_id)
  AND (original.user_id=$2 OR original.visibility='public' OR
   (original.visibility='friends' AND original.user_id IN (SELECT id FROM viewer_friends)))))`
		outerFilter = "(c.curated OR v.authors >= $4)"
	}
	return `
 WITH ` + scope + ` visible AS (
 SELECT t.topic_key AS key, (array_agg(n.name ORDER BY p.id))[1] AS name,
 COUNT(*)::int AS posts, COUNT(DISTINCT p.user_id)::int AS authors,
 COUNT(*) FILTER (WHERE p.created_at >= now()-interval '7 days')::int AS recent
 FROM posts p JOIN post_topics t ON t.post_id=p.id` + joins + `
 CROSS JOIN LATERAL unnest(p.topic_keys,p.topic_names) AS n(key,name)
 WHERE n.key=t.topic_key AND p.archived_at IS NULL AND p.visibility='public' AND p.community_id IS NULL AND ` + access + `
 GROUP BY t.topic_key
 )
 SELECT c.key, CASE WHEN c.curated THEN c.name ELSE v.name END,
 COALESCE(v.posts,0),COALESCE(v.authors,0),COALESCE(c.category_key,''),c.description,c.curated,
 COALESCE(pref.preference,''),COALESCE(v.recent,0)
 FROM ` + source + ` c LEFT JOIN visible v ON v.key=c.key
 LEFT JOIN topic_preferences pref ON pref.topic_key=c.key AND pref.user_id=$2
 WHERE ` + outerFilter + `
 ORDER BY CASE WHEN $1<>'' AND c.key=$1 THEN 0 WHEN $1<>'' AND strpos(` + searchx.FoldSQL("c.key") + `,` + searchx.FoldSQL("$1") + `)=1 THEN 1 ELSE 2 END,
 COALESCE(v.recent,0) DESC, COALESCE(v.posts,0) DESC, c.key ASC LIMIT $3 OFFSET $5`
}

func (s *server) listTopics(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	q := normalizeTopic(r.URL.Query().Get("q"))
	if !validTopic(q) {
		httpx.Error(w, 400, "invalid topic query")
		return
	}
	limit := 10
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	offset := 0
	if raw := r.URL.Query().Get("offset"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 0 || n > 1000000 {
			httpx.Error(w, 400, "invalid offset")
			return
		}
		offset = n
	}
	paged := r.URL.Query().Get("paged") == "1"
	fetchLimit := limit
	if paged {
		fetchLimit++
	}
	// A community is discoverable once at least two distinct visible authors
	// have posted in it. The composer can also suggest emerging topics.
	minAuthors := 2
	if r.URL.Query().Get("suggest") == "1" || r.URL.Query().Get("exact") == "1" {
		minAuthors = 1
	}
	exact := r.URL.Query().Get("exact") == "1"
	category := r.URL.Query().Get("category")
	if (exact && q == "") || len(category) > 64 {
		httpx.Error(w, 400, "invalid topic filter")
		return
	}
	query := topicListSQL
	if exact {
		query = topicListExactSQL
	}
	rows, err := s.db.Query(r.Context(), query, q, claims.UserID, fetchLimit, minAuthors, offset, exact, category)
	if err != nil {
		httpx.Error(w, 500, "cannot load topics")
		return
	}
	defer rows.Close()
	items := []topicSummary{}
	for rows.Next() {
		var item topicSummary
		if err := rows.Scan(&item.Key, &item.Name, &item.PostCount, &item.AuthorCount, &item.Category, &item.Description, &item.Curated, &item.Preference, &item.RecentCount); err != nil {
			httpx.Error(w, 500, "cannot load topics")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load topics")
		return
	}
	if paged {
		hasMore := len(items) > limit
		if hasMore {
			items = items[:limit]
		}
		httpx.JSON(w, 200, map[string]any{"items": items, "hasMore": hasMore, "nextOffset": offset + len(items)})
		return
	}
	httpx.JSON(w, 200, items)
}

// Preferences are private to the authenticated viewer. Unknown or invisible
// custom topics cannot be followed or muted by guessing their key.
func (s *server) changeTopicPreference(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	key := normalizeTopic(r.URL.Query().Get("key"))
	preference := r.URL.Query().Get("preference")
	if key == "" || !validTopic(key) || (r.Method == http.MethodPut && preference != "follow" && preference != "mute") {
		httpx.Error(w, 400, "invalid topic preference")
		return
	}
	if r.Method == http.MethodDelete {
		if _, err := s.db.Exec(r.Context(), "DELETE FROM topic_preferences WHERE topic_key=COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$1),$1) AND user_id=$2", key, claims.UserID); err != nil {
			httpx.Error(w, 500, "cannot clear topic preference")
			return
		}
		httpx.JSON(w, 200, map[string]string{"key": key, "preference": ""})
		return
	}
	result, err := s.db.Exec(r.Context(), `
 INSERT INTO topic_preferences(user_id,topic_key,preference)
 SELECT $2,c.key,$3 FROM topics c WHERE c.key=COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$1),$1) AND (c.curated OR EXISTS (
 SELECT 1 FROM post_topics t JOIN posts p ON p.id=t.post_id WHERE t.topic_key=c.key
 AND p.archived_at IS NULL AND p.visibility='public' AND p.community_id IS NULL AND `+feedAccessSQL+`))
 ON CONFLICT(user_id,topic_key) DO UPDATE SET preference=EXCLUDED.preference`, key, claims.UserID, preference)
	if err != nil {
		httpx.Error(w, 500, "cannot update topic preference")
		return
	}
	if result.RowsAffected() == 0 {
		httpx.Error(w, 404, "topic not found")
		return
	}
	httpx.JSON(w, 200, map[string]string{"key": key, "preference": preference})
}

// Onboarding is optional and account-scoped. Completing it adds curated follows
// without removing previous user choices; an empty list explicitly skips it.
func (s *server) topicOnboarding(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	if r.Method == http.MethodGet {
		var done bool
		if err := s.db.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM topic_onboarding WHERE user_id=$1)", claims.UserID).Scan(&done); err != nil {
			httpx.Error(w, 500, "cannot load interests")
			return
		}
		type choice struct {
			Key        string `json:"key"`
			Name       string `json:"name"`
			Category   string `json:"category"`
			Preference string `json:"preference"`
		}
		choices := []choice{}
		if !done {
			rows, err := s.db.Query(r.Context(), `SELECT t.key,t.name,t.category_key,COALESCE(p.preference,'') FROM topics t LEFT JOIN topic_preferences p ON p.topic_key=t.key AND p.user_id=$1 WHERE t.curated AND p.preference IS DISTINCT FROM 'mute' ORDER BY t.category_key,t.name LIMIT 60`, claims.UserID)
			if err != nil {
				httpx.Error(w, 500, "cannot load interests")
				return
			}
			defer rows.Close()
			for rows.Next() {
				var c choice
				if err := rows.Scan(&c.Key, &c.Name, &c.Category, &c.Preference); err != nil {
					httpx.Error(w, 500, "cannot load interests")
					return
				}
				choices = append(choices, c)
			}
			if rows.Err() != nil {
				httpx.Error(w, 500, "cannot load interests")
				return
			}
		}
		httpx.JSON(w, 200, map[string]any{"completed": done, "choices": choices})
		return
	}
	var body struct {
		Keys []string `json:"keys"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF || len(body.Keys) > 12 || body.Keys == nil {
		httpx.Error(w, 400, "invalid interests")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot save interests")
		return
	}
	defer tx.Rollback(r.Context())
	for _, raw := range body.Keys {
		key := normalizeTopic(raw)
		if key == "" || !validTopic(key) {
			httpx.Error(w, 400, "invalid interest")
			return
		}
		result, err := tx.Exec(r.Context(), `INSERT INTO topic_preferences(user_id,topic_key,preference) SELECT $1,key,'follow' FROM topics WHERE key=$2 AND curated ON CONFLICT(user_id,topic_key) DO UPDATE SET preference=topic_preferences.preference`, claims.UserID, key)
		if err != nil {
			httpx.Error(w, 500, "cannot save interests")
			return
		}
		if result.RowsAffected() == 0 {
			httpx.Error(w, 400, "unknown interest")
			return
		}
	}
	if _, err := tx.Exec(r.Context(), "INSERT INTO topic_onboarding(user_id) VALUES($1) ON CONFLICT DO NOTHING", claims.UserID); err != nil {
		httpx.Error(w, 500, "cannot complete interests")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot complete interests")
		return
	}
	httpx.JSON(w, 200, map[string]bool{"completed": true})
}
