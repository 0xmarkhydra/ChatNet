package main

import (
	"context"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/searchx"
)

type discoveryFilter struct {
	viewer, before int64
	query          string
	limit          int
}

func readDiscoveryFilter(w http.ResponseWriter, r *http.Request) (discoveryFilter, bool) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return discoveryFilter{}, false
	}
	params := r.URL.Query()
	f := discoveryFilter{viewer: claims.UserID, query: strings.TrimSpace(params.Get("q")), limit: 15}
	if utf8.RuneCountInString(f.query) > 100 {
		httpx.Error(w, 400, "search too long")
		return f, false
	}
	if params.Has("before") {
		id, err := strconv.ParseInt(params.Get("before"), 10, 64)
		if err != nil || id <= 0 {
			httpx.Error(w, 400, "invalid cursor")
			return f, false
		}
		f.before = id
	}
	if params.Has("limit") {
		n, err := strconv.Atoi(params.Get("limit"))
		if err != nil || n < 1 || n > 30 {
			httpx.Error(w, 400, "invalid limit")
			return f, false
		}
		f.limit = n
	}
	return f, true
}

type companion struct {
	ID          int64  `json:"id"`
	Username    string `json:"username"`
	DisplayName string `json:"displayName"`
	Destination string `json:"destination"`
	StartDate   string `json:"startDate"`
	EndDate     string `json:"endDate"`
}

// Recheck both profile and trip consent on every page. No location, stop list or trip ID.
func (s *server) travelCompanions(w http.ResponseWriter, r *http.Request) {
	f, ok := readDiscoveryFilter(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 4*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `
 SELECT u.id,u.username,COALESCE(u.display_name,''),t.destination,t.start_date::text,t.end_date::text
 FROM travel_trips t JOIN users u ON u.id=t.user_id
 JOIN travel_passport_settings ps ON ps.user_id=u.id AND ps.visibility='details'
 WHERE t.shared AND t.current_trip AND t.looking_for_companion
 AND (NOW() AT TIME ZONE 'UTC')::date BETWEEN t.start_date AND t.end_date
 AND u.id<>$2 AND ($1::bigint=0 OR u.id<$1)
 AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))
 AND ($3='' OR strpos(`+searchx.FoldSQL("t.destination")+`,`+searchx.FoldSQL("$3")+`)>0)
 ORDER BY u.id DESC LIMIT $4`, f.before, f.viewer, f.query, f.limit+1)
	if err != nil {
		httpx.Error(w, 503, "companions unavailable")
		return
	}
	defer rows.Close()
	items := make([]companion, 0, f.limit)
	var next *int64
	for rows.Next() {
		if len(items) == f.limit {
			next = &items[len(items)-1].ID
			break
		}
		var item companion
		if err = rows.Scan(&item.ID, &item.Username, &item.DisplayName, &item.Destination, &item.StartDate, &item.EndDate); err != nil {
			httpx.Error(w, 503, "companions unavailable")
			return
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "companions unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}

type discoverPost struct {
	ID          int64               `json:"id"`
	Author      string              `json:"author"`
	DisplayName string              `json:"authorDisplayName"`
	Content     string              `json:"content"`
	Visibility  string              `json:"visibility"`
	Topics      []string            `json:"topics,omitempty"`
	Place       *placeLabel         `json:"place,omitempty"`
	CreatedAt   time.Time           `json:"createdAt"`
	Attachments []mediax.Attachment `json:"attachments,omitempty"`
}

const discoverPostsTextSQL = "concat_ws(' ',u.username,u.display_name,p.content,l.name,array_to_string(p.topic_names,' '))"

// Turn each folded needle rune into a literal or its one-rune accent class.
// Escape every regex metacharacter; the generated pattern has no quantifiers.
var discoverPostsSearchCTEs = `search_term AS MATERIALIZED (SELECT ` + searchx.FoldSQL("$3") + ` AS folded), search_classes AS MATERIALIZED (
 SELECT substr('` + searchx.To + `',i,1) AS target,string_agg(substr('` + searchx.From + `',i,1),'' ORDER BY i) AS variants
 FROM generate_series(1,char_length('` + searchx.From + `')) g(i) GROUP BY 1
 ), search_pattern AS MATERIALIZED (
 SELECT COALESCE(string_agg(CASE WHEN c.variants IS NOT NULL THEN '['||substr(t.folded,i,1)||c.variants||']'
 WHEN strpos('.*+?()[]{}^$|'||chr(92),substr(t.folded,i,1))>0 THEN chr(92)||substr(t.folded,i,1)
 ELSE substr(t.folded,i,1) END,'' ORDER BY i),'') AS pattern
 FROM search_term t CROSS JOIN LATERAL generate_series(1,char_length(t.folded)) g(i)
 LEFT JOIN search_classes c ON c.target=substr(t.folded,i,1)
 )`

// Keep lower's original collation; use exact character matching in C.
// A boolean CASE avoids expensive regex-selectivity startup plans for common pages.
func discoverPostsSearchMatchSQL(value string) string {
	return "CASE WHEN (lower(" + value + ") COLLATE \"C\") ~ (SELECT pattern FROM search_pattern) THEN true ELSE false END"
}

func discoverPostsQuerySQL(ctes, match string) string {
	return `
 WITH ` + ctes + `page AS MATERIALIZED (
 SELECT p.id,p.user_id,u.username,COALESCE(u.display_name,'') AS display,p.content,p.topic_names,p.created_at,` + postPlaceSQL + ` AS place
 FROM posts p JOIN users u ON p.user_id=u.id LEFT JOIN places l ON l.id=p.place_id
 WHERE p.visibility='public' AND p.community_id IS NULL AND p.repost_of IS NULL
 AND ($1::bigint=0 OR p.id<$1) AND ` + feedAccessSQL + ` AND ` + placeAllowedSQL + `
 AND ($3='' OR ` + match + `)
 ORDER BY p.id DESC LIMIT $4)
 SELECT page.*,COALESCE((SELECT jsonb_agg(jsonb_build_object('id',a.id,'storageRef',a.storage_ref,'kind',a.kind,
 'contentType',a.content_type,'sizeBytes',a.size_bytes,'name',a.original_name) ORDER BY a.position,a.id)
 FROM post_attachments a WHERE a.post_id=page.id AND a.kind IN ('image','video','audio')), '[]'::jsonb)
 FROM page ORDER BY page.id DESC`
}

var discoverPostsDefaultSQL = discoverPostsQuerySQL("", "strpos("+searchx.FoldSQL(discoverPostsTextSQL)+","+searchx.FoldSQL("$3")+")>0")
var discoverPostsSearchSQL = discoverPostsQuerySQL(discoverPostsSearchCTEs+", ", discoverPostsSearchMatchSQL(discoverPostsTextSQL))

// Fetch public originals and their media in one statement. Never return publish_location.
func (s *server) discoverPosts(w http.ResponseWriter, r *http.Request) {
	f, ok := readDiscoveryFilter(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	sql := discoverPostsDefaultSQL
	if f.query != "" {
		sql = discoverPostsSearchSQL
	}
	rows, err := s.db.Query(ctx, sql, f.before, f.viewer, f.query, f.limit+1)
	if err != nil {
		httpx.Error(w, 503, "discovery unavailable")
		return
	}
	defer rows.Close()
	items := make([]discoverPost, 0, f.limit)
	var next *int64
	for rows.Next() {
		if len(items) == f.limit {
			next = &items[len(items)-1].ID
			break
		}
		p := discoverPost{Visibility: "public"}
		var owner int64
		var media []mediax.Attachment
		if err = rows.Scan(&p.ID, &owner, &p.Author, &p.DisplayName, &p.Content, &p.Topics, &p.CreatedAt, &p.Place, &media); err != nil {
			httpx.Error(w, 503, "discovery unavailable")
			return
		}
		for _, a := range media {
			if s.storage == nil || !s.storage.Owns(a.StorageRef, "feed", owner) {
				continue
			}
			mediax.SignAttachment(s.storage, &a)
			a.StorageRef = ""
			if a.URL != "" {
				p.Attachments = append(p.Attachments, a)
			}
		}
		items = append(items, p)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "discovery unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}
