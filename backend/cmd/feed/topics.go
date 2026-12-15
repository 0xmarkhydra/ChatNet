package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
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
		if name == "" || !validTopic(name) || !validTopic(key) {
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
	if r.URL.Query().Get("suggest") == "1" {
		minAuthors = 1
	}
	rows, err := s.db.Query(r.Context(), `
 SELECT t.key, (array_agg(t.name ORDER BY p.id ASC))[1],COUNT(*)::int,COUNT(DISTINCT p.user_id)::int
 FROM posts p CROSS JOIN LATERAL unnest(p.topic_keys,p.topic_names) AS t(key,name)
 WHERE t.key<>'' AND p.visibility='public' AND p.community_id IS NULL
 AND ($1='' OR strpos(`+searchx.FoldSQL("t.key")+`,`+searchx.FoldSQL("$1")+`)>0) AND `+directPostAccessSQL+`
 GROUP BY t.key HAVING COUNT(DISTINCT p.user_id)>=$4
 ORDER BY CASE WHEN $1<>'' AND t.key=$1 THEN 0 WHEN $1<>'' AND strpos(`+searchx.FoldSQL("t.key")+`,`+searchx.FoldSQL("$1")+`)=1 THEN 1 ELSE 2 END, COUNT(*) DESC, MAX(p.id) DESC, t.key ASC LIMIT $3 OFFSET $5`, q, claims.UserID, fetchLimit, minAuthors, offset)
	if err != nil {
		httpx.Error(w, 500, "cannot load topics")
		return
	}
	defer rows.Close()
	items := []topicSummary{}
	for rows.Next() {
		var item topicSummary
		if err := rows.Scan(&item.Key, &item.Name, &item.PostCount, &item.AuthorCount); err != nil {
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
