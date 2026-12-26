package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
	"github.com/jackc/pgx/v5"
)

type placeLabel struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}
type placeSummary struct {
	placeLabel
	Kind         string  `json:"kind"`
	ProvinceCode string  `json:"provinceCode"`
	Province     string  `json:"province"`
	Latitude     float64 `json:"latitude"`
	Longitude    float64 `json:"longitude"`
	Source       string  `json:"source"`
	Saved        bool    `json:"saved"`
}

const postPlaceSQL = `CASE WHEN p.visibility='public' AND p.community_id IS NULL AND p.place_id IS NOT NULL THEN
 (SELECT jsonb_build_object('id',pl.id,'name',pl.name) FROM places pl WHERE pl.id=p.place_id) END`

func (s *server) mountPlaces(mux *http.ServeMux) {
	for path, handler := range map[string]http.HandlerFunc{
		"GET /api/feed/moderation/places":            s.reviewPlaces,
		"PUT /api/feed/moderation/places/{id}":       s.reviewPlaces,
		"GET /api/feed/places":                       s.places,
		"GET /api/feed/places/{place}/reviews":       s.placeReviews,
		"PUT /api/feed/places/{place}/reviews/me":    s.placeReviewWrite,
		"DELETE /api/feed/places/{place}/reviews/me": s.placeReviewWrite,
		"GET /api/feed/places/{place}/media":         s.placeMedia,
		"GET /api/feed/places/{place}/posts":         s.placePosts,
		"PUT /api/feed/places/{place}/save":          s.placeWrite,
		"DELETE /api/feed/places/{place}/save":       s.placeWrite,
		"PUT /api/feed/places/{place}/feedback":      s.placeWrite,
	} {
		mux.Handle(path, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, handler))
	}
}

// Only client-selected catalogue IDs are accepted. Empty clears a previous tag.
func postPlace(w http.ResponseWriter, r *http.Request, tx pgx.Tx, id string, public bool) (*placeLabel, bool) {
	if id == "" {
		return nil, true
	}
	var p placeLabel
	if !public || len(id) > 48 {
		httpx.Error(w, 400, "invalid place")
		return nil, false
	}
	err := tx.QueryRow(r.Context(), "SELECT id,name FROM places WHERE id=$1", id).Scan(&p.ID, &p.Name)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 400, "unknown place")
		return nil, false
	}
	if err != nil {
		httpx.Error(w, 500, "cannot resolve place")
		return nil, false
	}
	return &p, true
}

const savedPlaceSelectSQL = `SELECT l.id,l.name,l.kind,l.province_code,region.name,l.latitude,l.longitude,l.source,true
 FROM saved_places sp JOIN places l ON l.id=sp.place_id JOIN places region ON region.id='vn-'||l.province_code
 WHERE sp.user_id=$2 AND ($3='' OR l.province_code=$3) AND `
const savedPlaceTailSQL = ` WHEN l.kind<>'province' THEN 2 ELSE 3 END,l.name,l.id LIMIT $4 OFFSET $5`
const savedPlaceListSQL = savedPlaceSelectSQL + `$1::text='' ORDER BY CASE` + savedPlaceTailSQL

// Small saved lists avoid building a regex; the bounded check never changes eligibility.
var savedPlaceSearchSQL = "WITH " + searchx.LiteralFoldPatternCTEs("$1") + `, small_saved AS MATERIALIZED (
 SELECT NOT EXISTS(SELECT 1 FROM saved_places WHERE user_id=$2 OFFSET 64 LIMIT 1) AS yes
 ) ` + savedPlaceSelectSQL + `CASE WHEN (SELECT yes FROM small_saved) THEN strpos(` +
	searchx.FoldSQL("l.name||' '||l.aliases||' '||region.name||' '||region.aliases") + `,(SELECT folded FROM search_term))>0
 ELSE (lower(l.name||' '||l.aliases||' '||region.name||' '||region.aliases) COLLATE "C") ~ (SELECT pattern FROM search_pattern) END
 ORDER BY CASE WHEN ` + searchx.FoldSQL("l.name") + `=(SELECT folded FROM search_term) THEN 0
 WHEN strpos(` + searchx.FoldSQL("l.name||' '||l.aliases") + `,(SELECT folded FROM search_term))>0 THEN 1` + savedPlaceTailSQL

func (s *server) places(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	args := r.URL.Query()
	q := strings.Join(strings.Fields(args.Get("q")), " ")
	region := args.Get("province")
	offset := 0
	if args.Has("offset") {
		n, err := strconv.Atoi(args.Get("offset"))
		if err != nil || n < 0 || n > 8000 {
			httpx.Error(w, 400, "invalid place offset")
			return
		}
		offset = n
	}
	limit := 50
	var err error
	if args.Has("limit") {
		limit, err = strconv.Atoi(args.Get("limit"))
	}
	if err != nil || limit < 1 || limit > 80 || utf8.RuneCountInString(q) > 100 || (region != "" && !knownTravelProvince(region)) || (args.Has("saved") && args.Get("saved") != "1") {
		httpx.Error(w, 400, "invalid place filter")
		return
	}
	if args.Get("sort") == "discover" {
		if args.Get("paged") != "1" && (region != "" || args.Has("saved")) {
			httpx.Error(w, 400, "discovery does not accept search filters")
			return
		}
		s.discoverPlaces(w, r, claims.UserID, limit, offset, q)
		return
	}
	var rows pgx.Rows
	// A separate saved-only statement avoids the optional-filter plan scanning unrelated places.
	if args.Get("saved") == "1" {
		query := savedPlaceListSQL
		if q != "" {
			query = savedPlaceSearchSQL
		}
		rows, err = s.db.Query(r.Context(), query, q, claims.UserID, region, limit, offset)
	} else {
		rows, err = s.db.Query(r.Context(), `
 SELECT l.id,l.name,l.kind,l.province_code,region.name,l.latitude,l.longitude,l.source,sp.user_id IS NOT NULL
 FROM places l JOIN places region ON region.id='vn-'||l.province_code
 LEFT JOIN saved_places sp ON sp.place_id=l.id AND sp.user_id=$2
 WHERE ($3='' OR l.province_code=$3) AND (NOT $4::boolean OR sp.user_id IS NOT NULL)
 AND ($1='' OR strpos(`+searchx.FoldSQL("l.name||' '||l.aliases||' '||region.name||' '||region.aliases")+`,`+searchx.FoldSQL("$1")+`)>0)
 ORDER BY CASE WHEN $1<>'' AND `+searchx.FoldSQL("l.name")+`=`+searchx.FoldSQL("$1")+` THEN 0
 WHEN $1<>'' AND strpos(`+searchx.FoldSQL("l.name||' '||l.aliases")+`,`+searchx.FoldSQL("$1")+`)>0 THEN 1
 WHEN l.kind<>'province' THEN 2 ELSE 3 END,l.name,l.id LIMIT $5 OFFSET $6`, q, claims.UserID, region, args.Get("saved") == "1", limit, offset)
	}
	if err != nil {
		httpx.Error(w, 500, "cannot load places")
		return
	}
	defer rows.Close()
	items := []placeSummary{}
	for rows.Next() {
		var p placeSummary
		if err = rows.Scan(&p.ID, &p.Name, &p.Kind, &p.ProvinceCode, &p.Province, &p.Latitude, &p.Longitude, &p.Source, &p.Saved); err != nil {
			httpx.Error(w, 500, "cannot read place")
			return
		}
		items = append(items, p)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load places")
		return
	}
	httpx.JSON(w, 200, items)
}

func (s *server) placeWrite(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id := r.PathValue("place")
	if len(id) > 48 {
		httpx.Error(w, 400, "invalid place")
		return
	}
	statement := `INSERT INTO saved_places(user_id,place_id) SELECT $1,id FROM places WHERE id=$2 ON CONFLICT DO NOTHING`
	args := []any{claims.UserID, id}
	feedback := strings.HasSuffix(r.URL.Path, "/feedback")
	if feedback {
		var body struct {
			Note string `json:"note"`
		}
		d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096))
		d.DisallowUnknownFields()
		if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF {
			httpx.Error(w, 400, "invalid feedback")
			return
		}
		note := strings.TrimSpace(body.Note)
		if utf8.RuneCountInString(note) < 5 || !validTravelText(note, 500) {
			httpx.Error(w, 400, "invalid feedback")
			return
		}
		statement = `INSERT INTO place_feedback(user_id,place_id,note) SELECT $1,id,$3 FROM places WHERE id=$2
 ON CONFLICT(user_id,place_id) DO UPDATE SET note=EXCLUDED.note,updated_at=now(),revision=place_feedback.revision+1,
 decision=NULL,reviewed_at=NULL,reviewed_by=NULL WHERE place_feedback.note IS DISTINCT FROM EXCLUDED.note`
		args = append(args, note)
	} else if r.Method == http.MethodDelete {
		statement = "DELETE FROM saved_places WHERE user_id=$1 AND place_id=$2"
	}
	result, err := s.db.Exec(r.Context(), statement, args...)
	if err != nil {
		httpx.Error(w, 500, "cannot update place")
		return
	}
	if result.RowsAffected() == 0 {
		var exists bool
		if err := s.db.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM places WHERE id=$1)", id).Scan(&exists); err != nil {
			httpx.Error(w, 500, "cannot load place")
			return
		}
		if !exists {
			httpx.Error(w, 404, "place not found")
			return
		}
	}
	w.WriteHeader(http.StatusNoContent)
}

type placePost struct {
	ID          int64     `json:"id"`
	Author      string    `json:"author"`
	DisplayName string    `json:"authorDisplayName"`
	Content     string    `json:"content"`
	Topics      []string  `json:"topics"`
	CreatedAt   time.Time `json:"createdAt"`
	PlaceName   string    `json:"placeName"`
}

var placePostCategories = map[string][]string{
	"": {}, "experience": {"travel", "guides", "life", "culture"}, "food": {"food"}, "stay": {"stay"}, "scenery": {"nature", "creative"}, "qa": {"qa"},
}

const placeProvincePostsSQL = `
 SELECT p.id,u.username,u.display_name,p.content,p.topic_names,p.created_at,tag.name
 FROM posts p JOIN users u ON u.id=p.user_id JOIN places tag ON tag.id=p.place_id
 WHERE (tag.id=$1 OR 'vn-'||tag.province_code=$1)
 AND p.visibility='public' AND p.community_id IS NULL AND ($3::bigint=0 OR p.id<$3)
 AND (cardinality($4::text[])=0 OR EXISTS(SELECT 1 FROM post_topics pt JOIN topics t ON t.key=pt.topic_key
 WHERE pt.post_id=p.id AND t.category_key=ANY($4)))
 AND ` + placeAllowedSQL + ` AND ` + feedAccessSQL + ` ORDER BY p.id DESC LIMIT 16`

// Page through the exact place index before projecting the response.
// Bound the block array; large graphs use indexed membership checks.
const placeExactPostsSQL = `WITH viewer_blocks AS MATERIALIZED (
 SELECT ARRAY(SELECT blocked_id AS id FROM user_blocks WHERE blocker_id=$2
 UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id=$2 LIMIT 129) AS ids
), page AS MATERIALIZED (
 SELECT p.id FROM posts p WHERE p.place_id=$1
 AND p.visibility='public' AND p.community_id IS NULL AND p.id<=CASE WHEN $3::bigint=0 THEN 9223372036854775807 ELSE $3-1 END
 AND (cardinality($4::text[])=0 OR EXISTS(SELECT 1 FROM post_topics pt JOIN topics t ON t.key=pt.topic_key
 WHERE pt.post_id=p.id AND t.category_key=ANY($4)))
 AND ` + placeAllowedSQL + ` AND ` + directPostStatusSQL + ` AND CASE WHEN cardinality((SELECT ids FROM viewer_blocks))<=128
 THEN p.user_id<>ALL((SELECT ids FROM viewer_blocks)::bigint[])
 ELSE NOT EXISTS(SELECT 1 FROM user_blocks b WHERE b.blocker_id=$2 AND b.blocked_id=p.user_id)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE b.blocked_id=$2 AND b.blocker_id=p.user_id) END AND ` + directPostVisibilitySQL + feedRepostAccessSQL + ` ORDER BY p.id DESC LIMIT 16)
 SELECT p.id,u.username,u.display_name,p.content,p.topic_names,p.created_at,tag.name
 FROM page JOIN posts p ON p.id=page.id JOIN users u ON u.id=p.user_id
 JOIN places tag ON tag.id=p.place_id ORDER BY p.id DESC`

// Narrow projection deliberately omits publication coordinates, even for public posts.
func (s *server) placePosts(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	id := r.PathValue("place")
	categories, ok := placePostCategories[r.URL.Query().Get("kind")]
	var before int64
	var err error
	if r.URL.Query().Has("before") {
		before, err = strconv.ParseInt(r.URL.Query().Get("before"), 10, 64)
		if err != nil || before < 1 {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
	}
	if !ok || len(id) > 48 {
		httpx.Error(w, 400, "invalid place query")
		return
	}
	query := placeProvincePostsSQL
	// Only vn- keys can match a province as well as an exact place.
	if !strings.HasPrefix(id, "vn-") {
		query = placeExactPostsSQL
	}
	rows, err := s.db.Query(r.Context(), query, id, claims.UserID, before, categories)
	if err != nil {
		httpx.Error(w, 500, "cannot load place posts")
		return
	}
	defer rows.Close()
	items := []placePost{}
	for rows.Next() {
		var p placePost
		if err := rows.Scan(&p.ID, &p.Author, &p.DisplayName, &p.Content, &p.Topics, &p.CreatedAt, &p.PlaceName); err != nil {
			httpx.Error(w, 500, "cannot read post")
			return
		}
		items = append(items, p)
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load place posts")
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items[:min(len(items), 15)], "hasMore": len(items) > 15})
}
