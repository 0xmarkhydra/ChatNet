package main

import (
	"context"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/searchx"
)

// This owner-only index is derived from posts. A pin is part of the name key so
// two branches with the same label remain separate. Never infer a destination
// from device GPS or a caption. Editing or deleting a post changes the next read.
const visitedSource = `WITH entries AS (
 SELECT p.id, p.created_at, l.province_code,
   coalesce(l.name,btrim(substr(btrim(split_part(p.content,chr(10),1)),3))) AS label,
   CASE WHEN l.id IS NOT NULL THEN 'place:'||l.id
   ELSE 'custom:'||lower(normalize(regexp_replace(btrim(substr(btrim(split_part(p.content,chr(10),1)),3)), '[[:space:]]+', ' ', 'g'))) END AS destination
 FROM posts p LEFT JOIN places l ON l.id=p.place_id
 WHERE p.user_id=$1 AND p.moderation_removed_at IS NULL AND p.community_id IS NULL AND p.repost_of IS NULL
 AND (l.id IS NOT NULL OR (` + travelMemorySQL + `))
) `

// Page after grouping so the count and photo include older visits, even if
// the newest check-in has no media. Only sign images on this page.
var visitedGroups = visitedSource + `
 SELECT e.id,e.label,e.created_at,coalesce(e.province_code,''),g.visits,
   '' AS caption,coalesce(a.storage_ref,''),'image' AS kind
 FROM (
   SELECT destination,max(id) AS latest,count(*) AS visits,
     max(id) FILTER (WHERE EXISTS (SELECT 1 FROM post_attachments a WHERE a.post_id=entries.id AND a.kind='image')) AS photo
   FROM entries GROUP BY destination HAVING ($2::bigint=0 OR max(id)<$2)
   AND ($3='' OR bool_or(strpos(` + searchx.FoldSQL("label") + `,` + searchx.FoldSQL("$3") + `)>0))
   ORDER BY latest DESC LIMIT 25
 ) g JOIN entries e ON e.id=g.latest
 LEFT JOIN LATERAL (SELECT storage_ref FROM post_attachments
   WHERE post_id=g.photo AND kind='image' ORDER BY position,id LIMIT 1) a ON true
 ORDER BY e.id DESC`

// A representative post, scoped to this owner, identifies the group. The
// history request only needs this ID and a pagination cursor.
const visitedHistory = visitedSource + `
 SELECT e.id,e.label,e.created_at,coalesce(e.province_code,''),1 AS visits,
   p.content,coalesce(a.storage_ref,''),coalesce(a.kind,'')
 FROM (
   SELECT * FROM entries WHERE destination=(SELECT destination FROM entries WHERE id=$3)
   AND ($2::bigint=0 OR id<$2) ORDER BY id DESC LIMIT 25
 ) e JOIN posts p ON p.id=e.id
 LEFT JOIN post_attachments a ON a.post_id=e.id AND a.kind IN ('image','video')
 ORDER BY e.id DESC,a.position,a.id`

type visitMedia struct {
	Kind string `json:"kind"`
	URL  string `json:"url"`
}

type visitedPlace struct {
	PostID    int64        `json:"postId"`
	Label     string       `json:"label"`
	CreatedAt time.Time    `json:"createdAt"`
	Province  string       `json:"province"`
	Country   string       `json:"country"`
	Visits    int          `json:"visits"`
	Content   string       `json:"content,omitempty"`
	Media     []visitMedia `json:"media"`
}

func (s *server) travelVisited(w http.ResponseWriter, r *http.Request) {
	owner, ok := s.travelPrivateUser(w, r, "travel-private-read", 60)
	if !ok {
		return
	}
	q := r.URL.Query()
	args := []any{owner, int64(0)}
	sql := visitedGroups
	for _, key := range []string{"before", "at"} {
		if !q.Has(key) {
			continue
		}
		id, err := strconv.ParseInt(q.Get(key), 10, 64)
		if err != nil || id <= 0 || len(q[key]) != 1 {
			httpx.Error(w, 400, "invalid check-in cursor")
			return
		}
		if key == "before" {
			args[1] = id
		} else {
			sql = visitedHistory
			args = append(args, id)
		}
	}
	if !q.Has("at") {
		term := strings.Join(strings.Fields(q.Get("q")), " ")
		if len(q["q"]) > 1 || (term != "" && !validTravelText(term, 120)) {
			httpx.Error(w, 400, "invalid place search")
			return
		}
		args = append(args, term)
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	fail := func() { httpx.Error(w, 503, "cannot load visited places") }
	rows, err := s.db.Query(ctx, sql, args...)
	if err != nil {
		fail()
		return
	}
	defer rows.Close()
	items := []visitedPlace{}
	var next *int64
	for rows.Next() {
		var item visitedPlace
		var a mediax.Attachment
		if err := rows.Scan(&item.PostID, &item.Label, &item.CreatedAt, &item.Province, &item.Visits, &item.Content, &a.StorageRef, &a.Kind); err != nil {
			fail()
			return
		}
		if len(items) == 0 || items[len(items)-1].PostID != item.PostID {
			if len(items) == 24 {
				cursor := items[len(items)-1].PostID
				next = &cursor
				break
			}
			item.Media = []visitMedia{}
			if item.Province != "" {
				item.Country = "VN"
			} else if pin, valid := manualTravelPoint("📍 " + item.Label); valid {
				item.Label = strings.TrimSpace(travelPinSuffix.ReplaceAllString(item.Label, ""))
				if s.travelGeo != nil {
					item.Country, item.Province = s.travelGeo.resolve(pin[1], pin[0])
				}
			}
			items = append(items, item)
		}
		if a.StorageRef != "" {
			mediax.SignAttachment(s.storage, &a)
			if a.URL != "" {
				dst := &items[len(items)-1]
				dst.Media = append(dst.Media, visitMedia{Kind: a.Kind, URL: a.URL})
			}
		}
	}
	if rows.Err() != nil {
		fail()
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}
