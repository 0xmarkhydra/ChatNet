package main

import (
	"context"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/searchx"
)

// All signals are computed for the authenticated viewer. Never join private
// travel history, GPS pins or free text to the public place catalogue.
// Bound work on very active destinations using the public_place_posts index.
const placeAllowedSQL = `p.archived_at IS NULL AND NOT EXISTS (SELECT 1 FROM post_topics pt JOIN topic_preferences t ON t.topic_key=pt.topic_key
                     WHERE pt.post_id=p.id AND t.user_id=$2 AND t.preference='mute')
     AND NOT EXISTS (SELECT 1 FROM feed_reports f WHERE f.target_type='post' AND f.target_id=p.id
                     AND f.status IN ('pending','removed'))`

// Reuse the normal visibility and moderation predicates with a single viewer block set.
const discoveryPostAccessSQL = directPostStatusSQL + ` AND p.user_id NOT IN (SELECT id FROM viewer_blocks) AND ` + directPostVisibilitySQL + feedRepostAccessSQL

var discoverPlacesSQL = `
WITH viewer_blocks AS MATERIALIZED (
 SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
 UNION ALL SELECT blocker_id AS id FROM user_blocks WHERE blocked_id=$2
), place_scope AS MATERIALIZED (
 SELECT l.*,region.name AS province,
    CASE WHEN target.id IS NULL THEN 0
      WHEN l.id=target.id THEN -2 WHEN l.id='vn-'||target.province_code THEN -1
      ELSE 1 - (sin(radians(l.latitude))*sin(radians(target.latitude)) +
           cos(radians(l.latitude))*cos(radians(target.latitude))*cos(radians(l.longitude-target.longitude))) END AS proximity,
    CASE WHEN $5='' OR ` + searchx.FoldSQL("l.name") + `=` + searchx.FoldSQL("$5") + ` THEN 0
    WHEN strpos(` + searchx.FoldSQL("l.name||' '||l.aliases") + `,` + searchx.FoldSQL("$5") + `)>0 THEN 1 ELSE 2 END AS match_rank,sp.user_id IS NOT NULL AS saved
 FROM places l JOIN places region ON region.id='vn-'||l.province_code
 LEFT JOIN places target ON target.id=$9
 LEFT JOIN saved_places sp ON sp.place_id=l.id AND sp.user_id=$2
 WHERE ($5='' OR strpos(` + searchx.FoldSQL("l.name||' '||l.aliases||' '||region.name||' '||region.aliases") + `,` + searchx.FoldSQL("$5") + `)>0)
 AND ($6='' OR l.province_code=$6) AND (NOT $7::boolean OR sp.user_id IS NOT NULL)
 AND ($9='' OR (target.id IS NOT NULL AND (l.kind<>'province' OR l.id='vn-'||target.province_code)))
), visible AS MATERIALIZED (
 SELECT l.id AS destination,p.*
 FROM place_scope l CROSS JOIN LATERAL (
   SELECT p.id,p.user_id,p.created_at,p.photo_source
   FROM posts p
   WHERE p.place_id=l.id AND p.visibility='public' AND p.community_id IS NULL
     AND p.repost_of IS NULL AND p.created_at >= now()-interval '90 days'
     AND p.created_at <= now() AND ` + discoveryPostAccessSQL + `
     AND ` + placeAllowedSQL + `
   ORDER BY p.id DESC LIMIT 60
 ) p
), interests AS (
 SELECT topic_key, 12 AS weight FROM topic_preferences WHERE user_id=$2 AND preference='follow'
 UNION ALL
 SELECT pt.topic_key, 6 FROM post_topics pt JOIN (
   SELECT p.id FROM saved_posts sp JOIN posts p ON p.id=sp.post_id
   WHERE sp.user_id=$2 AND p.visibility='public' AND p.community_id IS NULL
     AND p.repost_of IS NULL AND ` + placeAllowedSQL + ` AND ` + discoveryPostAccessSQL + `
   ORDER BY p.id DESC LIMIT 100
 ) history ON history.id=pt.post_id
), signals AS MATERIALIZED (
 SELECT v.*,
   COALESCE((SELECT max(i.weight) FROM post_topics pt JOIN interests i ON i.topic_key=pt.topic_key
             WHERE pt.post_id=v.id),0) AS affinity,
   (SELECT count(*) FROM (
      SELECT DISTINCT a.user_id FROM (
        SELECT user_id FROM post_likes WHERE post_id=v.id
        UNION ALL SELECT user_id FROM comments WHERE post_id=v.id AND moderation_removed_at IS NULL
      ) a WHERE a.user_id<>v.user_id AND a.user_id NOT IN (SELECT id FROM viewer_blocks)
      LIMIT 10
   ) engaged) AS interactions,
   EXISTS (SELECT 1 FROM post_likes WHERE post_id=v.id AND user_id=$2)
   OR EXISTS (SELECT 1 FROM saved_posts WHERE post_id=v.id AND user_id=$2)
   OR EXISTS (SELECT 1 FROM comments WHERE post_id=v.id AND moderation_removed_at IS NULL AND user_id=$2) AS touched
 FROM visible v
), activity AS (
 SELECT destination,
   4*LEAST(8,count(DISTINCT user_id) FILTER (WHERE created_at>=now()-interval '30 days'))
   + LEAST(8,count(*) FILTER (WHERE created_at>=now()-interval '7 days'))
   + LEAST(15,COALESCE(sum(interactions) FILTER (WHERE created_at>=now()-interval '30 days'),0))
   + max(affinity) + CASE WHEN bool_or(touched) THEN 6 ELSE 0 END
   + CASE WHEN max(created_at)>=now()-interval '7 days' THEN 7
          WHEN max(created_at)>=now()-interval '30 days' THEN 3 ELSE 1 END AS points
 FROM signals GROUP BY destination
), bookmarks AS (
 SELECT place_id, count(*) AS saves FROM saved_places s JOIN place_scope scope ON scope.id=s.place_id
 WHERE created_at>=now()-interval '30 days' AND user_id<>$2
   AND s.user_id NOT IN (SELECT id FROM viewer_blocks)
 GROUP BY place_id
), candidates AS (
 SELECT l.*,
    COALESCE(activity.points,0)
    + CASE WHEN bm.saves>=3 THEN LEAST(12,bm.saves) ELSE 0 END
    + CASE WHEN l.saved THEN 8 ELSE 0 END
    + CASE WHEN l.kind='province' THEN 0 ELSE 3 END
    + (hashtextextended(l.id,$1::bigint # $2::bigint) & 65535)/32768.0 AS score
 FROM place_scope l
 LEFT JOIN activity ON activity.destination=l.id
 LEFT JOIN bookmarks bm ON bm.place_id=l.id
 WHERE (cardinality($8::text[])=0 OR EXISTS (
   SELECT 1 FROM signals v JOIN post_topics pt ON pt.post_id=v.id JOIN topics t ON t.key=pt.topic_key
   WHERE v.destination=l.id AND t.category_key=ANY($8)))
), diverse AS (
 SELECT *,row_number() OVER(PARTITION BY province_code ORDER BY score DESC,id) AS regional_rank
 FROM candidates
), ranked AS (
 SELECT *,row_number() OVER(ORDER BY proximity,match_rank,score-CASE WHEN regional_rank>1 THEN 12 ELSE 0 END DESC,id) AS pos
 FROM diverse
), explore_pick AS (
 -- Preserve the two strongest recommendations. The third card explores a
 -- different region from the next best candidates, even when scores differ.
 SELECT id FROM ranked
 WHERE $5='' AND $9='' AND pos BETWEEN 3 AND 6 AND regional_rank=1
 ORDER BY hashtextextended(id,$1::bigint # $2::bigint # 7919),id LIMIT 1
), page AS (
 SELECT *,count(*) OVER() AS total,CASE WHEN id=(SELECT id FROM explore_pick) THEN 2.5 ELSE pos END AS priority
 FROM ranked ORDER BY priority,id LIMIT $3 OFFSET $4
)
SELECT d.id,d.name,d.kind,d.province_code,d.province,d.latitude,d.longitude,d.source,d.saved,d.total,
       COALESCE(cover.storage_ref,''),COALESCE(cover.user_id,0),
       ARRAY(SELECT DISTINCT t.category_key FROM signals v JOIN post_topics pt ON pt.post_id=v.id
         JOIN topics t ON t.key=pt.topic_key WHERE v.destination=d.id AND t.category_key IS NOT NULL ORDER BY 1)
FROM page d LEFT JOIN LATERAL (
 SELECT a.storage_ref,v.user_id FROM signals v JOIN post_attachments a ON a.post_id=v.id
 WHERE v.destination=d.id AND a.kind='image' AND a.content_type IN ('image/jpeg','image/webp','image/png')
   AND a.size_bytes<=5242880
 ORDER BY (v.photo_source='camera') DESC NULLS LAST,v.interactions DESC,v.created_at DESC,v.id DESC,a.position,a.id
 LIMIT 1
) cover ON true ORDER BY d.priority,d.id`

type discoveryPlace struct {
	placeSummary
	Categories []string `json:"categories,omitempty"`
	CoverURL   string   `json:"coverUrl,omitempty"`
}

func (s *server) discoverPlaces(w http.ResponseWriter, r *http.Request, viewer int64, limit, offset int, query string) {
	// Keep page boundaries stable within a visit. Rotate close scores and one exploration slot.
	rotation := time.Now().Unix() / (6 * 3600)
	if r.URL.Query().Has("rotation") {
		n, err := strconv.ParseUint(r.URL.Query().Get("rotation"), 10, 32)
		if err != nil {
			httpx.Error(w, 400, "invalid rotation")
			return
		}
		rotation = int64(n)
	}
	ctx, cancel := context.WithTimeout(r.Context(), 4*time.Second)
	defer cancel()
	args := r.URL.Query()
	paged := args.Get("paged") == "1"
	focus := args.Get("focus")
	categories, ok := placePostCategories[args.Get("category")]
	if !ok || len(focus) > 48 || (!paged && (focus != "" || len(categories) > 0)) {
		httpx.Error(w, 400, "invalid discovery filters")
		return
	}
	var regions []placeLabel
	if paged && offset == 0 && focus == "" {
		opts, err := s.db.Query(ctx, "SELECT province_code,name FROM places WHERE kind='province' ORDER BY name,id")
		if err != nil {
			httpx.Error(w, 500, "cannot load regions")
			return
		}
		for opts.Next() {
			var item placeLabel
			if opts.Scan(&item.ID, &item.Name) != nil {
				opts.Close()
				httpx.Error(w, 500, "cannot read regions")
				return
			}
			regions = append(regions, item)
		}
		if opts.Err() != nil {
			httpx.Error(w, 500, "cannot load regions")
			return
		}
	}
	var total int
	rows, err := s.db.Query(ctx, discoverPlacesSQL, rotation, viewer, limit, offset, query, args.Get("province"), args.Has("saved"), categories, focus)
	if err != nil {
		httpx.Error(w, 500, "cannot load discovery")
		return
	}
	defer rows.Close()
	items := make([]discoveryPlace, 0, limit)
	for rows.Next() {
		var p discoveryPlace
		var ref string
		var owner int64
		if err := rows.Scan(&p.ID, &p.Name, &p.Kind, &p.ProvinceCode, &p.Province, &p.Latitude, &p.Longitude, &p.Source, &p.Saved, &total, &ref, &owner, &p.Categories); err != nil {
			httpx.Error(w, 500, "cannot read discovery")
			return
		}
		if ref != "" && s.storage != nil && s.storage.Owns(ref, "feed", owner) {
			image := mediax.Attachment{StorageRef: ref}
			mediax.SignAttachment(s.storage, &image)
			p.CoverURL = image.URL
		}
		items = append(items, p)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load discovery")
		return
	}
	if paged {
		var next *int
		if n := offset + len(items); focus == "" && n < total && n <= 8000 && len(items) > 0 {
			next = &n
		}
		httpx.JSON(w, 200, map[string]any{"items": items, "total": total, "nextOffset": next, "regions": regions})
		return
	}
	httpx.JSON(w, 200, items)
}
