package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/objectstore"
	"chatnet/internal/onesignalx"
	"chatnet/internal/redisx"
	"chatnet/internal/searchx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type comment struct {
	Attachments       []mediax.Attachment `json:"attachments,omitempty"`
	ReplyCount        *int                `json:"replyCount,omitempty"`
	ThreadReplyCount  *int                `json:"threadReplyCount,omitempty"`
	Likes             int                 `json:"likes"`
	Liked             bool                `json:"liked"`
	UpdatedAt         *time.Time          `json:"updatedAt,omitempty"`
	ID                int64               `json:"id"`
	ParentID          *int64              `json:"parentId"`
	Author            string              `json:"author"`
	AuthorDisplayName string              `json:"authorDisplayName,omitempty"`
	Content           string              `json:"content"`
	CreatedAt         time.Time           `json:"createdAt"`
}

type post struct {
	Archived            bool                `json:"archived"`
	CommentsEnabled     bool                `json:"commentsEnabled"`
	viewerFriend        bool                // Internal ranking signal; never exposed in JSON.
	Place               *placeLabel         `json:"place,omitempty"`
	RecommendationOrder int64               `json:"recommendationOrder,omitempty"`
	RecommendationScore *int                `json:"recommendationScore,omitempty"`
	Topics              []string            `json:"topics,omitempty"`
	Topic               string              `json:"topic,omitempty"`
	TopicKey            string              `json:"topicKey,omitempty"`
	CommunityID         *int64              `json:"communityId,omitempty"`
	CommunityName       string              `json:"communityName,omitempty"`
	CommentCount        *int                `json:"commentCount,omitempty"`
	PublishLocation     *postLocation       `json:"publishLocation,omitempty"`
	PhotoSource         string              `json:"photoSource,omitempty"`
	CameraCapturedAt    *time.Time          `json:"cameraCapturedAt,omitempty"`
	Visibility          string              `json:"visibility"`
	Background          string              `json:"background"`
	Saved               bool                `json:"saved"`
	UpdatedAt           time.Time           `json:"updatedAt"`
	ID                  int64               `json:"id"`
	Author              string              `json:"author"`
	AuthorDisplayName   string              `json:"authorDisplayName,omitempty"`
	Content             string              `json:"content"`
	Likes               int                 `json:"likes"`
	Liked               bool                `json:"liked"`
	MyReaction          string              `json:"myReaction,omitempty"`
	Reactions           []postReaction      `json:"reactions,omitempty"`
	Comments            []comment           `json:"comments"`
	Attachments         []mediax.Attachment `json:"attachments,omitempty"`
	CreatedAt           time.Time           `json:"createdAt"`
	RepostKind          string              `json:"repostKind,omitempty"`
	OriginalPost        *repostPreview      `json:"originalPost,omitempty"`
	RepostCount         int                 `json:"repostCount"`
	MyRepostID          int64               `json:"myRepostId,omitempty"`
	ThreadParts         []threadPart        `json:"threadParts,omitempty"`
}

type story struct {
	Music             *storyMusic        `json:"music,omitempty"`
	ID                int64              `json:"id"`
	Author            string             `json:"author"`
	AuthorDisplayName string             `json:"authorDisplayName,omitempty"`
	Attachment        *mediax.Attachment `json:"attachment,omitempty"`
	Text              string             `json:"text,omitempty"`
	Background        string             `json:"background,omitempty"`
	CreatedAt         time.Time          `json:"createdAt"`
	ExpiresAt         time.Time          `json:"expiresAt"`
}

const storyTextLimit = 200

type server struct {
	db        *pgxpool.Pool
	redis     *redis.Client
	jwtSecret string
	push      *onesignalx.Client
	storage   *objectstore.Client
	travelGeo *travelGeography
}

func main() {
	if err := run(); err != nil {
		log.Fatal(err)
	}
}

func run() error {
	ctx := context.Background()
	db, err := database.Open(ctx, config.Env("DATABASE_URL", "postgres://chatnet:chatnet@localhost:5432/chatnet?sslmode=disable"))
	if err != nil {
		return err
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		return err
	}
	rdb, err := redisx.Open(ctx)
	if err != nil {
		return err
	}
	defer rdb.Close()

	s := &server{
		db:        db,
		redis:     rdb,
		jwtSecret: config.Env("JWT_SECRET", "dev-secret-change-me"),
		push:      onesignalx.New(config.Env("ONESIGNAL_APP_ID", ""), config.Env("ONESIGNAL_REST_API_KEY", "")),
		storage:   objectstore.NewFromEnv(),
	}
	if geo, err := loadTravelGeography(config.Env("TRAVEL_BOUNDARIES_PATH", "")); err != nil {
		log.Printf("travel geography unavailable: %v", err)
	} else {
		s.travelGeo = geo
		log.Printf("travel geography loaded: %s", geo.Version)
	}
	mux := s.routes()

	port := config.Env("PORT", "8083")
	log.Printf("feed service listening on :%s", port)
	return httpx.RunServer(&http.Server{Addr: ":" + port, Handler: mux}, s.runTravelDocumentCleanup, s.runSocialEventReminders)
}

func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	mux.HandleFunc("GET /ready", httpx.Ready(s.db, s.redis))
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok", "service": "feed"})
	})
	mux.Handle("GET /api/feed/discover/posts", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.discoverPosts)))
	mux.Handle("POST /api/posts/nearby", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.nearbyPosts)))
	mux.Handle("PUT /api/feed/topics/merge", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.mergeTopic)))
	mux.Handle("GET /api/feed/topics", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listTopics)))
	mux.Handle("GET /api/feed/topics/onboarding", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.topicOnboarding)))
	mux.Handle("PUT /api/feed/topics/onboarding", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.topicOnboarding)))
	mux.Handle("PUT /api/feed/topics/preference", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeTopicPreference)))
	mux.Handle("DELETE /api/feed/topics/preference", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeTopicPreference)))
	s.registerSocialEvents(mux)
	s.registerSavedCollections(mux)
	mux.Handle("GET /api/posts", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.list)))
	mux.Handle("GET /api/posts/{id}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.detailPost)))
	mux.Handle("PUT /api/posts/{id}/view", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.recordPostView)))
	mux.Handle("GET /api/posts/{id}/insights", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.postInsights)))
	mux.Handle("PATCH /api/posts/{id}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.editPost)))
	mux.Handle("DELETE /api/posts/{id}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.deletePost)))
	mux.Handle("POST /api/posts/{id}/save", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.toggleSave)))
	mux.Handle("PATCH /api/posts/{id}/comments/{commentId}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.editComment)))
	mux.Handle("DELETE /api/posts/{id}/comments/{commentId}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.deleteComment)))
	mux.Handle("POST /api/feed/reports", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.reportFeed)))
	mux.Handle("GET /api/feed/moderation/me", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getModerationMe)))
	mux.Handle("GET /api/feed/moderation/reports", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listModerationReports)))
	mux.Handle("PATCH /api/feed/moderation/reports/{id}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.reviewModerationReport)))
	mux.Handle("POST /api/posts/{id}/repost", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.createRepost)))
	mux.Handle("POST /api/posts/{id}/thread-parts", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.addThreadPart)))
	mux.Handle("DELETE /api/posts/{id}/repost", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.removeRepost)))
	mux.Handle("POST /api/posts", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.create)))
	mux.Handle("GET /api/feed/notifications", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.notificationCenter)))
	mux.Handle("POST /api/feed/notifications/read-all", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.readNotificationCenter)))
	mux.Handle("POST /api/feed/notifications/{source}/{id}/read", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.readNotificationCenter)))
	mux.Handle("GET /api/feed/mentions", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listPostMentions)))
	mux.Handle("POST /api/feed/mentions/{id}/read", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.readPostMention)))
	for _, action := range []string{"unread", "hide"} {
		mux.Handle("POST /api/feed/mentions/{id}/"+action, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, action, false) })))
	}
	mux.Handle("POST /api/feed/mentions/read-all", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "read", true) })))
	mux.Handle("POST /api/posts/{id}/like", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.like)))
	mux.Handle("POST /api/posts/{id}/reactions", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.react)))
	mux.Handle("GET /api/posts/{id}/reactions", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listPostReactionUsers)))
	mux.Handle("GET /api/posts/{id}/comments", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listCommentPage)))
	mux.Handle("POST /api/posts/{id}/comments", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.addComment)))
	mux.Handle("PUT /api/posts/{id}/comments/settings", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.setPostComments)))
	mux.Handle("PUT /api/posts/{id}/archive", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.setPostArchive)))
	mux.Handle("GET /api/posts/{id}/comments/{commentId}/reactions", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listCommentReactionUsers)))
	mux.Handle("PUT /api/posts/{id}/comments/{commentId}/like", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeCommentLike)))
	mux.Handle("DELETE /api/posts/{id}/comments/{commentId}/like", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeCommentLike)))
	mux.Handle("GET /api/stories", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listStories)))
	mux.Handle("GET /api/stories/privacy/hidden-viewers", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.storyHiddenViewers)))
	mux.Handle("PUT /api/stories/privacy/hidden-viewers", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.storyHiddenViewers)))
	mux.HandleFunc("GET /api/stories/{id}/media", s.serveStoryMedia)
	mux.Handle("GET /api/stories/references", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listStoryReferences)))
	mux.Handle("POST /api/stories", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.createStory)))
	mux.Handle("DELETE /api/stories/{id}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.deleteStory)))
	mux.Handle("GET /api/stories/{id}/like", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getStoryLikes)))
	mux.Handle("PUT /api/stories/{id}/like", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeStoryLike)))
	mux.Handle("DELETE /api/stories/{id}/like", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeStoryLike)))
	mux.Handle("PUT /api/stories/{id}/view", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.recordStoryView)))
	mux.Handle("GET /api/stories/{id}/views", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listStoryViews)))
	mux.Handle("GET /api/stories/highlights", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.listStoryHighlights)))
	mux.Handle("PUT /api/stories/{id}/highlight", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeStoryHighlight)))
	mux.Handle("DELETE /api/stories/{id}/highlight", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.changeStoryHighlight)))
	s.mountMarketplace(mux)
	s.mountTravelPassport(mux)
	s.mountPlaces(mux)
	s.mountModerationAppeals(mux)

	return mux
}

var feedListSQL = `
		SELECT p.id,u.username,u.display_name,p.content,p.likes_count,p.created_at,
		       p.visibility,p.background,p.updated_at,COALESCE(p.repost_kind,''),COALESCE(p.repost_of,0), CASE WHEN p.visibility='public' THEN p.publish_location END,
		       EXISTS(SELECT 1 FROM saved_posts x WHERE x.post_id=p.id AND x.user_id=$2),p.community_id,COALESCE((SELECT name FROM conversations WHERE id=p.community_id),''),p.topic_name,p.topic_key,p.topic_names,p.photo_source,p.camera_captured_at,p.comments_enabled,p.archived_at IS NOT NULL,` + postPlaceSQL + `,
            CASE WHEN $4='all' AND $5='' AND $6='' AND $7::bigint=0 AND $8='' THEN (
              CASE WHEN EXISTS (SELECT 1 FROM post_topics pt JOIN topic_preferences tp ON tp.topic_key=pt.topic_key WHERE pt.post_id=p.id AND tp.user_id=$2 AND tp.preference='follow') THEN 30 ELSE 0 END
              + CASE WHEN EXISTS (
                  SELECT 1 FROM post_topics candidate JOIN post_topics prior ON prior.topic_key=candidate.topic_key
                  JOIN saved_posts sp ON sp.post_id=prior.post_id AND sp.user_id=$2
                  JOIN posts history ON history.id=sp.post_id
                  WHERE candidate.post_id=p.id AND prior.post_id<>p.id AND history.visibility='public'
                  AND history.archived_at IS NULL AND history.moderation_removed_at IS NULL AND history.community_id IS NULL AND NOT EXISTS (SELECT 1 FROM user_blocks b
                   WHERE (b.blocker_id=$2 AND b.blocked_id=history.user_id) OR (b.blocker_id=history.user_id AND b.blocked_id=$2))
                ) THEN 6 ELSE 0 END
              + LEAST(20,GREATEST(0,p.likes_count)*2)
              + GREATEST(0,15-LEAST(15,GREATEST(0,FLOOR(EXTRACT(EPOCH FROM (now()-p.created_at))/86400)::int)))
              + CASE WHEN p.user_id=$2 OR EXISTS (SELECT 1 FROM friend_connections f WHERE f.status='accepted' AND f.user_low=LEAST(p.user_id,$2) AND f.user_high=GREATEST(p.user_id,$2)) THEN 15 ELSE 0 END
              + CASE WHEN p.visibility='public' AND p.community_id IS NULL AND cardinality(p.topic_keys)>0 AND p.likes_count<3 THEN 10 ELSE 0 END
            )::int ELSE NULL END,
            CASE WHEN $4='all' AND $5='' AND $6='' AND $7::bigint=0 AND $8='' THEN
              p.user_id<>$2 AND EXISTS (SELECT 1 FROM friend_connections f WHERE f.status='accepted' AND f.user_low=LEAST(p.user_id,$2) AND f.user_high=GREATEST(p.user_id,$2))
            ELSE FALSE END, feed_rank.priority
		FROM posts p JOIN users u ON u.id=p.user_id
		CROSS JOIN LATERAL (SELECT CASE WHEN $9::boolean AND p.created_at BETWEEN $10::timestamptz - INTERVAL '24 hours' AND $10::timestamptz
		  AND p.user_id<>$2 AND EXISTS (SELECT 1 FROM friend_connections f WHERE f.status='accepted' AND f.user_low=LEAST(p.user_id,$2) AND f.user_high=GREATEST(p.user_id,$2))
		  THEN 1 ELSE 0 END AS priority) feed_rank
		WHERE ((p.archived_at IS NULL AND $4<>'archived') OR (p.archived_at IS NOT NULL AND $4='archived' AND p.user_id=$2)) AND ((NOT $9::boolean AND ($1::bigint=0 OR (NOT $12::boolean AND p.id<$1) OR ($12::boolean AND p.id>$1)))
		  OR ($9::boolean AND p.created_at <= $10::timestamptz AND ($1::bigint=0 OR (feed_rank.priority,p.id)<($11::int,$1::bigint)))) AND ($5='' OR u.username=$5) AND ($7::bigint=0 OR p.community_id=$7) AND ($8='' OR (p.topic_keys @> ARRAY[COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$8),$8::text)] AND p.visibility='public' AND p.community_id IS NULL)) AND ` + feedAccessSQL + `
		  AND ($4='all' OR ($4='public' AND p.visibility='public') OR ($4 IN ('mine','archived') AND p.user_id=$2)
		       OR ($4='saved' AND EXISTS(SELECT 1 FROM saved_posts x WHERE x.post_id=p.id AND x.user_id=$2)
 AND ($13::bigint=0 OR EXISTS(SELECT 1 FROM saved_collection_items i WHERE i.collection_id=$13 AND i.user_id=$2 AND i.post_id=p.id)))
		       OR ($4='following' AND (p.user_id=$2 OR EXISTS (
		         SELECT 1 FROM friend_connections f WHERE f.status='accepted'
		         AND ((f.user_low=$2 AND f.user_high=p.user_id) OR (f.user_high=$2 AND f.user_low=p.user_id))
		       ) OR (p.visibility='public' AND p.community_id IS NULL AND EXISTS (
		          SELECT 1 FROM user_follows f WHERE f.follower_id=$2 AND f.followed_id=p.user_id
		       )) OR (p.visibility='public' AND p.community_id IS NULL AND EXISTS (
		          SELECT 1 FROM post_topics pt JOIN topic_preferences tp ON tp.topic_key=pt.topic_key
		          WHERE pt.post_id=p.id AND tp.user_id=$2 AND tp.preference='follow'
		       )))))
		  AND (p.user_id=$2 OR $4 NOT IN ('all','following') OR $5<>'' OR $6<>'' OR $7::bigint<>0 OR $8<>'' OR NOT EXISTS (
		      SELECT 1 FROM post_topics pt JOIN topic_preferences tp ON tp.topic_key=pt.topic_key
		      WHERE pt.post_id=p.id AND tp.user_id=$2 AND tp.preference='mute'
		  ))
		  AND ($6='' OR ` + searchx.FoldSQL("p.content") + ` LIKE '%' || ` + searchx.FoldSQL("$6") + ` || '%'
		       OR ` + searchx.FoldSQL("u.username") + ` LIKE '%' || ` + searchx.FoldSQL("$6") + ` || '%'
		       OR ` + searchx.FoldSQL("u.display_name") + ` LIKE '%' || ` + searchx.FoldSQL("$6") + ` || '%')
		AND ($14::text='' OR EXISTS(SELECT 1 FROM post_attachments video
 WHERE video.post_id=COALESCE(p.repost_of,p.id) AND video.kind='video'))
		ORDER BY feed_rank.priority DESC, CASE WHEN $12::boolean THEN p.id END ASC, p.id DESC LIMIT $3`

func (s *server) list(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	// Backwards-compatible default; clients using load-more request bounded pages.
	limit := 100
	if value := r.URL.Query().Get("limit"); value != "" {
		n, err := strconv.Atoi(value)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, http.StatusBadRequest, "invalid limit (1-100)")
			return
		}
		limit = n
	}
	author := strings.TrimSpace(r.URL.Query().Get("author"))
	if len(author) > 64 {
		httpx.Error(w, 400, "invalid author")
		return
	}
	// Search the complete authorized feed, not just posts already fetched by a client.
	query := strings.TrimSpace(r.URL.Query().Get("q"))
	if utf8.RuneCountInString(query) > 120 {
		httpx.Error(w, http.StatusBadRequest, "invalid search query (max 120 characters)")
		return
	}
	// Treat LIKE metacharacters as literal input, not as user-supplied wildcards.
	query = strings.NewReplacer(`\`, `\\`, "%", `\%`, "_", `\_`).Replace(query)
	scope := r.URL.Query().Get("scope")
	if scope != "" && scope != "saved" && scope != "mine" && scope != "following" && scope != "public" && scope != "archived" {
		httpx.Error(w, http.StatusBadRequest, "invalid scope")
		return
	}
	if scope == "" {
		scope = "all"
	}
	var collectionID int64
	if raw := r.URL.Query().Get("collection"); raw != "" {
		var err error
		collectionID, err = strconv.ParseInt(raw, 10, 64)
		if err != nil || collectionID < 1 || scope != "saved" {
			httpx.Error(w, 400, "invalid collection")
			return
		}
		var owned bool
		if err = s.db.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM saved_collections WHERE id=$1 AND user_id=$2)", collectionID, claims.UserID).Scan(&owned); err != nil {
			httpx.Error(w, 503, "cannot load collection")
			return
		}
		if !owned {
			httpx.Error(w, 404, "collection not found")
			return
		}
	}
	media := r.URL.Query().Get("media")
	if r.URL.Query().Has("media") && media != "video" {
		httpx.Error(w, 400, "invalid media filter")
		return
	}
	rawTopic := r.URL.Query().Get("topic")
	topicKey := normalizeTopic(rawTopic)
	if (rawTopic != "" && topicKey == "") || !validTopic(topicKey) {
		httpx.Error(w, 400, "invalid topic")
		return
	}
	var communityID int64
	if value := r.URL.Query().Get("communityId"); value != "" {
		var err error
		communityID, err = strconv.ParseInt(value, 10, 64)
		if err != nil || communityID < 1 {
			httpx.Error(w, 400, "invalid community id")
			return
		}
	}
	oldest := r.URL.Query().Get("order") == "oldest"
	if oldest && communityID == 0 {
		httpx.Error(w, 400, "oldest order requires a community")
		return
	}
	var before int64
	if value := r.URL.Query().Get("before"); value != "" {
		n, err := strconv.ParseInt(value, 10, 64)
		if err != nil || n < 1 {
			httpx.Error(w, http.StatusBadRequest, "invalid before cursor")
			return
		}
		before = n
	}
	ranked := r.URL.Query().Get("ranked") == "1"
	var rankCursor rankedFeedCursor
	queryLimit := limit
	if ranked {
		if scope != "all" || author != "" || query != "" || communityID != 0 || topicKey != "" || before != 0 {
			httpx.Error(w, 400, "ranked feed requires the default scope and its own cursor")
			return
		}
		var err error
		rankCursor, err = parseRankedFeedCursor(r.URL.Query().Get("cursor"), time.Now())
		if err != nil {
			httpx.Error(w, 400, err.Error())
			return
		}
		before = rankCursor.id
		queryLimit++
	} else if r.URL.Query().Get("cursor") != "" {
		httpx.Error(w, 400, "ranked cursor requires ranked=1")
		return
	}
	rows, err := s.db.Query(r.Context(), feedListSQL, before, claims.UserID, queryLimit, scope, author, query, communityID, topicKey, ranked, rankCursor.at, rankCursor.priority, oldest, collectionID, media)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load posts")
		return
	}
	defer rows.Close()

	type feedRow struct {
		post
		originalID int64
		priority   int
	}
	var entries []feedRow
	for rows.Next() {
		var p post
		var originalID int64
		var priority int
		if rows.Scan(&p.ID, &p.Author, &p.AuthorDisplayName, &p.Content, &p.Likes, &p.CreatedAt, &p.Visibility, &p.Background, &p.UpdatedAt, &p.RepostKind, &originalID, &p.PublishLocation, &p.Saved, &p.CommunityID, &p.CommunityName, &p.Topic, &p.TopicKey, &p.Topics, &p.PhotoSource, &p.CameraCapturedAt, &p.CommentsEnabled, &p.Archived, &p.Place, &p.RecommendationScore, &p.viewerFriend, &priority) != nil {
			httpx.Error(w, 500, "cannot decode feed")
			return
		}
		entries = append(entries, feedRow{post: p, originalID: originalID, priority: priority})
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load posts")
		return
	}
	rows.Close()
	nextCursor := ""
	if ranked && len(entries) > limit {
		last := entries[limit-1]
		nextCursor = (rankedFeedCursor{at: rankCursor.at, priority: last.priority, id: last.ID}).encode()
		entries = entries[:limit]
	}
	posts := make([]post, 0, len(entries))
	for _, entry := range entries {
		p, originalID := entry.post, entry.originalID
		if err := s.attachPostReactions(r.Context(), &p, claims.UserID); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot load post reactions")
			return
		}
		if r.URL.Query().Get("comments") == "preview" {
			if err := s.attachCommentPreview(r, &p, claims.UserID); err != nil {
				httpx.Error(w, 500, "cannot load comment preview")
				return
			}
		} else {
			p.Comments = s.comments(r, p.ID, claims.UserID)
		}
		p.Attachments = s.postAttachments(r.Context(), p.ID)
		if err := s.attachRepost(r.Context(), &p, originalID, claims.UserID); err != nil {
			if errors.Is(err, pgx.ErrNoRows) {
				continue
			}
			httpx.Error(w, http.StatusInternalServerError, "cannot load repost")
			return
		}
		if err := s.attachThreadParts(r.Context(), &p); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot load thread")
			return
		}
		posts = append(posts, p)
	}
	if ranked {
		httpx.JSON(w, http.StatusOK, rankedFeedPage{Posts: rankFeedPage(posts, rankCursor.at), NextCursor: nextCursor})
		return
	}
	assignRecommendationOrder(posts)
	httpx.JSON(w, http.StatusOK, posts)
}

func (s *server) comments(r *http.Request, postID, viewerID int64) []comment {
	rows, err := s.db.Query(r.Context(), `
		SELECT c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
		       EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
		       (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id)
		FROM comments c JOIN users u ON u.id=c.user_id
		WHERE c.post_id=$1 AND c.moderation_removed_at IS NULL AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		  (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))
		ORDER BY c.id ASC`, postID, viewerID)
	if err != nil {
		return []comment{}
	}
	defer rows.Close()

	items := []comment{}
	for rows.Next() {
		var c comment
		if rows.Scan(&c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes) == nil {
			for i := range c.Attachments {
				mediax.SignAttachment(s.storage, &c.Attachments[i])
			}
			items = append(items, c)
		}
	}
	return items
}

func (s *server) postAttachments(ctx context.Context, postID int64) []mediax.Attachment {
	rows, err := s.db.Query(ctx, `
		SELECT id,storage_ref,original_name,content_type,size_bytes,kind
		FROM post_attachments
		WHERE post_id=$1
		ORDER BY position,id`, postID)
	if err != nil {
		return []mediax.Attachment{}
	}
	defer rows.Close()

	items := []mediax.Attachment{}
	for rows.Next() {
		var attachment mediax.Attachment
		if rows.Scan(
			&attachment.ID,
			&attachment.StorageRef,
			&attachment.Name,
			&attachment.ContentType,
			&attachment.SizeBytes,
			&attachment.Kind,
		) == nil {
			mediax.SignAttachment(s.storage, &attachment)
			items = append(items, attachment)
		}
	}
	return items
}

func (s *server) create(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var receiptActorID int64
	if claims != nil {
		receiptActorID = claims.UserID
	}
	// Reject malformed keys before expensive media checks, but preserve
	// input validation behavior in tests that supply no auth claims.
	if len(r.Header.Values("Idempotency-Key")) > 0 {
		if claims == nil {
			httpx.Error(w, http.StatusUnauthorized, "authentication required")
			return
		}
		if _, err := parseFeedCreateReceipt(r, claims.UserID, "validate-header", nil); err != nil {
			httpx.Error(w, http.StatusBadRequest, err.Error())
			return
		}
	}
	if len(r.Header.Values("Idempotency-Key")) == 0 && !s.allowFeedWrite(w, r, "post", 12, 10*time.Minute) {
		return
	}
	var body struct {
		PlaceID          string                   `json:"placeId,omitempty"`
		TravelTripID     string                   `json:"travelTripId,omitempty"`
		Topics           []string                 `json:"topics"`
		Topic            string                   `json:"topic"`
		CommunityID      *int64                   `json:"communityId"`
		Content          string                   `json:"content"`
		Visibility       string                   `json:"visibility"`
		Background       string                   `json:"background"`
		Attachments      []mediax.AttachmentInput `json:"attachments"`
		PublishLocation  *postLocation            `json:"publishLocation"`
		PhotoSource      string                   `json:"photoSource"`
		CameraCapturedAt *time.Time               `json:"cameraCapturedAt"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	receipt, receiptErr := parseFeedCreateReceipt(r, receiptActorID, "post", body)
	if receiptErr != nil {
		httpx.Error(w, http.StatusBadRequest, receiptErr.Error())
		return
	}
	if receipt != nil {
		createdID, replay, err := findCommittedFeedCreateReceipt(r.Context(), s.db, receipt)
		if err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		if replay {
			s.respondPost(w, r, createdID, claims.UserID, http.StatusCreated)
			return
		}
	}

	body.Content = strings.TrimSpace(body.Content)
	if body.Topics == nil && body.Topic != "" {
		body.Topics = []string{body.Topic}
	}
	topicNames, topicKeys, ok := normalizeTopics(body.Topics)
	if !ok || (len(topicNames) > 0 && body.CommunityID != nil) {
		httpx.Error(w, 400, "invalid topics: maximum 5 topics, 80 characters each")
		return
	}
	var topicName, topicKey string
	if len(topicNames) > 0 {
		topicName, topicKey = topicNames[0], topicKeys[0]
	}
	if body.Visibility == "" {
		body.Visibility = "public"
	}
	if !validVisibility(body.Visibility) || !validBackground(body.Background) {
		httpx.Error(w, http.StatusBadRequest, "invalid post visibility or background")
		return
	}
	if topicKey != "" && body.Visibility != "public" {
		httpx.Error(w, 400, "topic posts must be public")
		return
	}
	if body.CommunityID != nil {
		if *body.CommunityID <= 0 {
			httpx.Error(w, 400, "invalid community id")
			return
		}
		body.Visibility = "private"
	}
	if body.PhotoSource != "" && body.PhotoSource != "camera" && body.PhotoSource != "library" {
		httpx.Error(w, 400, "invalid photo source")
		return
	}
	now := time.Now()
	if body.Visibility == "public" || body.PhotoSource != "" {
		if !validPostLocation(body.PublishLocation, now) {
			httpx.Error(w, http.StatusBadRequest, publicLocationRequired)
			return
		}
	}
	if body.Visibility != "public" {
		body.PublishLocation = nil
	}
	if utf8.RuneCountInString(body.Content) > 5000 {
		httpx.Error(w, http.StatusBadRequest, "content must be <= 5000 characters")
		return
	}

	attachments, err := mediax.ValidateAttachments(
		r.Context(),
		s.storage,
		"feed",
		claims.UserID,
		body.Attachments,
		mediax.MaxFeedAttachments,
	)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	photoSource, capturedAt, validPhoto := normalizePhotoSource(body.PhotoSource, body.CameraCapturedAt, attachments, now)
	if !validPhoto {
		httpx.Error(w, 400, "photo source requires an image attachment")
		return
	}
	if body.Content == "" && len(attachments) == 0 {
		httpx.Error(w, http.StatusBadRequest, "post content or attachment is required")
		return
	}

	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create post")
		return
	}
	defer tx.Rollback(r.Context())
	existingPostID, replay, err := reserveFeedCreateReceipt(r.Context(), tx, receipt)
	if err != nil {
		writeFeedReceiptError(w, err)
		return
	}
	if replay {
		// Fetch current authoritative data rather than retaining post content
		// in an indefinite receipt after the user deletes or edits a post.
		// Release the transaction before acquiring another pool connection.
		if err := tx.Rollback(r.Context()); err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		s.respondPost(w, r, existingPostID, claims.UserID, http.StatusCreated)
		return
	}
	if receipt != nil && !s.allowFeedWrite(w, r, "post", 12, 10*time.Minute) {
		return
	}

	var p post
	if body.CommunityID != nil {
		if err := tx.QueryRow(r.Context(), `SELECT COALESCE(c.name,'') FROM conversations c JOIN conversation_members m ON m.conversation_id=c.id WHERE c.id=$1 AND c.type='group' AND m.user_id=$2 FOR SHARE OF c,m`, *body.CommunityID, claims.UserID).Scan(&p.CommunityName); err != nil {
			httpx.Error(w, 403, "community membership required")
			return
		}
		p.CommunityID = body.CommunityID
	}
	if err := tx.QueryRow(r.Context(), "SELECT username,display_name FROM users WHERE id=$1", claims.UserID).Scan(&p.Author, &p.AuthorDisplayName); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load post author")
		return
	}
	p.Place, ok = postPlace(w, r, tx, body.PlaceID, body.Visibility == "public" && body.CommunityID == nil)
	if !ok {
		return
	}
	p.Topic, p.TopicKey, p.Topics = topicName, topicKey, topicNames
	p.Visibility = body.Visibility
	p.Background = body.Background
	p.PublishLocation = body.PublishLocation
	p.Attachments = attachments
	p.PhotoSource, p.CameraCapturedAt = photoSource, capturedAt
	err = tx.QueryRow(r.Context(), `
		INSERT INTO posts(user_id,content,visibility,background,publish_location,community_id,topic_name,topic_key,topic_names,topic_keys,photo_source,camera_captured_at,place_id)
		VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,NULLIF($13,''))
		RETURNING id,content,likes_count,created_at,updated_at,topic_name,topic_key,topic_names`,
		claims.UserID, body.Content, body.Visibility, body.Background, body.PublishLocation, body.CommunityID, topicName, topicKey, topicNames, topicKeys, photoSource, capturedAt, body.PlaceID,
	).Scan(&p.ID, &p.Content, &p.Likes, &p.CreatedAt, &p.UpdatedAt, &p.Topic, &p.TopicKey, &p.Topics)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create post")
		return
	}

	if body.TravelTripID != "" {
		if !s.linkTravelRecap(w, r, tx, claims.UserID, body.TravelTripID, p.ID, body.CommunityID) {
			return
		}
	}
	for position, attachment := range attachments {
		if _, err := tx.Exec(r.Context(), `
			INSERT INTO post_attachments(
				post_id,storage_ref,original_name,content_type,size_bytes,kind,position
			) VALUES($1,$2,$3,$4,$5,$6,$7)`,
			p.ID,
			attachment.StorageRef,
			attachment.Name,
			attachment.ContentType,
			attachment.SizeBytes,
			attachment.Kind,
			position,
		); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot save post attachment")
			return
		}
	}
	newMentions, err := s.syncPostMentions(r.Context(), tx, p.ID, claims.UserID, p.Content, p.Visibility)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save post mentions")
		return
	}
	p.Comments = []comment{}
	if err := finalizeFeedCreateReceipt(r.Context(), tx, receipt, p.ID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot finalize post receipt")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot save post")
		return
	}
	s.pushPostMentions(p.ID, p.AuthorDisplayName, newMentions)
	if body.CommunityID == nil {
		s.publishTravelUpdate(r.Context(), travelScopePosts, claims.UserID)
	}

	httpx.JSON(w, http.StatusCreated, p)
}

func (s *server) listStories(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	// ponytail: rows expire eagerly on reads; add object-store lifecycle cleanup when orphan cleanup ships.
	_, _ = s.db.Exec(r.Context(), `DELETE FROM stories WHERE expires_at <= NOW() AND highlight_title IS NULL AND moderation_removed_at IS NULL`)
	rows, err := s.db.Query(r.Context(), `
		SELECT s.id,u.username,u.display_name,COALESCE(s.storage_ref,''),COALESCE(s.original_name,''),
		       COALESCE(s.content_type,''),COALESCE(s.size_bytes,0),s.kind,
		       COALESCE(s.text_content,''),COALESCE(s.text_background,''),s.created_at,s.expires_at,s.music
		FROM stories s JOIN users u ON u.id=s.user_id
		WHERE s.expires_at > NOW() AND s.moderation_removed_at IS NULL
		  AND ($2 OR s.kind <> 'text')
		  AND story_viewer_allowed(s.user_id,$1)
		ORDER BY (s.user_id=$1) DESC,s.created_at DESC
		LIMIT 100`, claims.UserID, r.URL.Query().Get("includeText") == "true")
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load stories")
		return
	}
	defer rows.Close()

	items := []story{}
	for rows.Next() {
		var item story
		var attachment mediax.Attachment
		if err := rows.Scan(
			&item.ID,
			&item.Author,
			&item.AuthorDisplayName,
			&attachment.StorageRef,
			&attachment.Name,
			&attachment.ContentType,
			&attachment.SizeBytes,
			&attachment.Kind,
			&item.Text,
			&item.Background,
			&item.CreatedAt,
			&item.ExpiresAt,
			&item.Music,
		); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot load stories")
			return
		}
		if attachment.Kind != "text" {
			s.signStoryMedia(&attachment, item.ID, claims.UserID)
			item.Attachment = &attachment
		}
		items = append(items, item)
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load stories")
		return
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) createStory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var receiptActorID int64
	if claims != nil {
		receiptActorID = claims.UserID
	}
	// Reject malformed keys before expensive media checks, but preserve
	// input validation behavior in tests that supply no auth claims.
	if len(r.Header.Values("Idempotency-Key")) > 0 {
		if claims == nil {
			httpx.Error(w, http.StatusUnauthorized, "authentication required")
			return
		}
		if _, err := parseFeedCreateReceipt(r, claims.UserID, "validate-header", nil); err != nil {
			httpx.Error(w, http.StatusBadRequest, err.Error())
			return
		}
	}
	// Older PWA bundles may resend signed download URL and attachment ID received
	// from the upload response. Accept only these known legacy response fields,
	// but NEVER trust them: ownership and storage metadata are verified below.
	var body struct {
		Attachment *struct {
			mediax.AttachmentInput
			URL string `json:"url"`
			ID  int64  `json:"id"`
		} `json:"attachment"`
		Text       *string     `json:"text"`
		Background *string     `json:"background"`
		Music      *storyMusic `json:"music"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8*1024))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	// Legacy upload response metadata is ignored by creation and must not
	// become part of the idempotency digest (signed URLs can change).
	if body.Attachment != nil {
		body.Attachment.URL = ""
		body.Attachment.ID = 0
	}
	receipt, receiptErr := parseFeedCreateReceipt(r, receiptActorID, "story", body)
	if receiptErr != nil {
		httpx.Error(w, http.StatusBadRequest, receiptErr.Error())
		return
	}
	if receipt != nil {
		createdID, replay, err := findCommittedFeedCreateReceipt(r.Context(), s.db, receipt)
		if err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		if replay {
			s.respondExistingStory(w, r, claims.UserID, createdID)
			return
		}
	}
	var item story
	if !validStoryMusic(body.Music) {
		httpx.Error(w, http.StatusBadRequest, "invalid Story music")
		return
	}
	item.Music = body.Music
	if body.Text != nil && body.Attachment == nil {
		item.Text = strings.TrimSpace(*body.Text)
		if item.Text == "" || utf8.RuneCountInString(item.Text) > storyTextLimit || strings.ContainsRune(item.Text, 0) {
			httpx.Error(w, http.StatusBadRequest, "Story text must contain 1 to 200 characters")
			return
		}
		item.Background = "berry"
		if body.Background != nil {
			item.Background = *body.Background
		}
		switch item.Background {
		case "berry", "indigo", "teal", "sunset":
		default:
			httpx.Error(w, http.StatusBadRequest, "invalid Story background")
			return
		}
	} else if body.Attachment != nil && body.Text == nil && body.Background == nil {
		attachments, err := mediax.ValidateAttachments(
			r.Context(), s.storage, "story", claims.UserID,
			[]mediax.AttachmentInput{body.Attachment.AttachmentInput}, 1,
		)
		if err != nil {
			httpx.Error(w, http.StatusBadRequest, err.Error())
			return
		}
		if len(attachments) != 1 {
			httpx.Error(w, http.StatusBadRequest, "Story requires one image or video")
			return
		}
		item.Attachment = &attachments[0]
	} else {
		httpx.Error(w, http.StatusBadRequest, "Story requires either text or one image or video")
		return
	}

	if err := s.db.QueryRow(r.Context(), "SELECT username,display_name FROM users WHERE id=$1", claims.UserID).Scan(&item.Author, &item.AuthorDisplayName); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load story author")
		return
	}

	// Keeping Story insertion and the receipt in the same transaction is
	// required: otherwise a lost ACK could commit a Story without its receipt.
	tx, txErr := s.db.Begin(r.Context())
	if txErr != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot start Story transaction")
		return
	}
	defer tx.Rollback(r.Context())
	existingStoryID, replay, receiptErr := reserveFeedCreateReceipt(r.Context(), tx, receipt)
	if receiptErr != nil {
		writeFeedReceiptError(w, receiptErr)
		return
	}
	if replay {
		if err := tx.Rollback(r.Context()); err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		s.respondExistingStory(w, r, claims.UserID, existingStoryID)
		return
	}
	var err error
	if a := item.Attachment; a != nil {
		err = tx.QueryRow(r.Context(), `
			INSERT INTO stories(user_id,storage_ref,original_name,content_type,size_bytes,kind,music)
			VALUES($1,$2,$3,$4,$5,$6,$7)
			RETURNING id,created_at,expires_at`,
			claims.UserID, a.StorageRef, a.Name, a.ContentType, a.SizeBytes, a.Kind, item.Music,
		).Scan(&item.ID, &item.CreatedAt, &item.ExpiresAt)
	} else {
		err = tx.QueryRow(r.Context(), `
			INSERT INTO stories(user_id,kind,text_content,text_background,music)
			VALUES($1,'text',$2,$3,$4)
			RETURNING id,created_at,expires_at`,
			claims.UserID, item.Text, item.Background, item.Music,
		).Scan(&item.ID, &item.CreatedAt, &item.ExpiresAt)
	}
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot create story")
		return
	}

	if err := finalizeFeedCreateReceipt(r.Context(), tx, receipt, item.ID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot finalize Story receipt")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save Story")
		return
	}
	s.signStoryMedia(item.Attachment, item.ID, claims.UserID)
	httpx.JSON(w, http.StatusCreated, item)
}

func (s *server) deleteStory(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || id <= 0 {
		httpx.Error(w, http.StatusBadRequest, "invalid story id")
		return
	}
	tag, err := s.db.Exec(r.Context(), `DELETE FROM stories WHERE id=$1 AND user_id=$2`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot delete story")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, http.StatusNotFound, "story not found")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func (s *server) like(w http.ResponseWriter, r *http.Request) {
	s.changePostReaction(w, r, "👍")
}

func (s *server) addComment(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var receiptActorID int64
	if claims != nil {
		receiptActorID = claims.UserID
	}
	// Reject malformed keys before expensive media checks, but preserve
	// input validation behavior in tests that supply no auth claims.
	if len(r.Header.Values("Idempotency-Key")) > 0 {
		if claims == nil {
			httpx.Error(w, http.StatusUnauthorized, "authentication required")
			return
		}
		if _, err := parseFeedCreateReceipt(r, claims.UserID, "validate-header", nil); err != nil {
			httpx.Error(w, http.StatusBadRequest, err.Error())
			return
		}
	}
	if len(r.Header.Values("Idempotency-Key")) == 0 && !s.allowFeedWrite(w, r, "comment", 30, time.Minute) {
		return
	}
	postID, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || postID <= 0 {
		httpx.Error(w, http.StatusBadRequest, "invalid post id")
		return
	}
	var body struct {
		Content     string                   `json:"content"`
		ParentID    *int64                   `json:"parentId"`
		Attachments []mediax.AttachmentInput `json:"attachments"`
	}
	decoder := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16*1024))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&body) != nil || decoder.Decode(new(any)) != io.EOF {
		httpx.Error(w, http.StatusBadRequest, "invalid body")
		return
	}
	body.Content = strings.TrimSpace(body.Content)
	if (body.Content == "" && len(body.Attachments) == 0) || utf8.RuneCountInString(body.Content) > 1000 || (body.ParentID != nil && *body.ParentID <= 0) {
		httpx.Error(w, http.StatusBadRequest, "content is required and must be <= 1000 characters")
		return
	}

	if !s.canReadPost(r.Context(), postID, claims.UserID) {
		httpx.Error(w, http.StatusNotFound, "post not found")
		return
	}
	receipt, receiptErr := parseFeedCreateReceipt(r, receiptActorID, "comment:"+strconv.FormatInt(postID, 10), body)
	if receiptErr != nil {
		httpx.Error(w, http.StatusBadRequest, receiptErr.Error())
		return
	}
	if receipt != nil {
		createdID, replay, err := findCommittedFeedCreateReceipt(r.Context(), s.db, receipt)
		if err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		if replay {
			// A deleted comment cannot be recreated with the same receipt.
			var existing int64
			err = s.db.QueryRow(r.Context(), "SELECT id FROM comments WHERE id=$1 AND post_id=$2 AND moderation_removed_at IS NULL", createdID, postID).Scan(&existing)
			if errors.Is(err, pgx.ErrNoRows) {
				httpx.Error(w, http.StatusGone, "original comment was deleted")
				return
			}
			if err != nil {
				httpx.Error(w, http.StatusServiceUnavailable, "cannot verify original comment")
				return
			}
			s.respondPost(w, r, postID, claims.UserID, http.StatusCreated)
			return
		}
	}
	attachments, err := mediax.ValidateAttachments(r.Context(), s.storage, "feed", claims.UserID, body.Attachments, mediax.MaxFeedAttachments)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	for i := range attachments {
		if attachments[i].Kind != "image" {
			httpx.Error(w, http.StatusBadRequest, "comment attachment must be an image")
			return
		}
		attachments[i].URL = ""
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot create comment")
		return
	}
	defer tx.Rollback(r.Context())
	existingCommentID, replay, err := reserveFeedCreateReceipt(r.Context(), tx, receipt)
	if err != nil {
		writeFeedReceiptError(w, err)
		return
	}
	if replay {
		// GET-only authoritative representation; do not re-insert the
		// comment or emit a second notification.
		if err := tx.Rollback(r.Context()); err != nil {
			writeFeedReceiptError(w, err)
			return
		}
		var existing int64
		err = s.db.QueryRow(r.Context(), "SELECT id FROM comments WHERE id=$1 AND post_id=$2 AND moderation_removed_at IS NULL", existingCommentID, postID).Scan(&existing)
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusGone, "original comment was deleted")
			return
		}
		if err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot verify original comment")
			return
		}
		s.respondPost(w, r, postID, claims.UserID, http.StatusCreated)
		return
	}
	if receipt != nil && !s.allowFeedWrite(w, r, "comment", 30, time.Minute) {
		return
	}
	var commentsEnabled bool
	err = tx.QueryRow(r.Context(), `SELECT p.comments_enabled FROM posts p WHERE p.id=$1 AND p.archived_at IS NULL AND `+feedAccessSQL+` AND p.repost_kind IS DISTINCT FROM 'quick' FOR UPDATE OF p`, postID, claims.UserID).Scan(&commentsEnabled)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot check comment setting")
		return
	}
	if !commentsEnabled {
		httpx.Error(w, 403, "comments disabled")
		return
	}
	var commentID int64
	err = tx.QueryRow(r.Context(), `
		INSERT INTO comments(post_id,user_id,content,parent_id,attachments)
		SELECT p.id,$2,$3,$4::bigint,$5::jsonb
		FROM posts p
		WHERE p.id=$1 AND `+feedAccessSQL+`
		  AND p.repost_kind IS DISTINCT FROM 'quick'
		  AND ($4::bigint IS NULL OR EXISTS (
		    SELECT 1 FROM comments c WHERE c.id=$4 AND c.post_id=p.id AND c.moderation_removed_at IS NULL
		    AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
		      (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))
		  )) RETURNING id`, postID, claims.UserID, body.Content, body.ParentID, attachments).Scan(&commentID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post or parent comment not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot create comment")
		return
	}
	var ownerID int64
	if err = tx.QueryRow(r.Context(), `SELECT user_id FROM posts WHERE id=$1`, postID).Scan(&ownerID); err != nil {
		httpx.Error(w, 500, "cannot load post owner")
		return
	}
	recipients := map[int64]string{ownerID: "comment"}
	if body.ParentID != nil {
		var parentOwner int64
		if err = tx.QueryRow(r.Context(), `SELECT user_id FROM comments WHERE id=$1 AND post_id=$2`, *body.ParentID, postID).Scan(&parentOwner); err != nil {
			httpx.Error(w, 500, "cannot load reply owner")
			return
		}
		recipients[parentOwner] = "reply"
	}
	pending := map[int64]string{}
	for recipient, kind := range recipients {
		added, err := insertPostActivity(r.Context(), tx, postID, recipient, claims.UserID, kind, commentID, &commentID)
		if err != nil {
			httpx.Error(w, 500, "cannot create notification")
			return
		}
		if added {
			pending[recipient] = kind
		}
	}
	if err = finalizeFeedCreateReceipt(r.Context(), tx, receipt, commentID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot finalize comment receipt")
		return
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot save comment")
		return
	}
	for recipient, kind := range pending {
		s.pushPostActivity(postID, "post."+kind, []int64{recipient})
	}

	var p post
	err = s.db.QueryRow(r.Context(), `
		SELECT p.id,u.username,u.display_name,p.content,p.likes_count,p.created_at
		FROM posts p JOIN users u ON u.id=p.user_id WHERE p.id=$1 AND p.moderation_removed_at IS NULL`, postID,
	).Scan(&p.ID, &p.Author, &p.AuthorDisplayName, &p.Content, &p.Likes, &p.CreatedAt)
	if err != nil {
		httpx.Error(w, http.StatusNotFound, "post not found")
		return
	}
	s.respondPost(w, r, postID, claims.UserID, http.StatusCreated)
}
