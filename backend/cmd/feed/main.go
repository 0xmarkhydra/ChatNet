package main

import (
	"context"
	"fmt"
	"log"
	"net/http"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/database"
	"chatnet/internal/httpx"
	"chatnet/internal/objectstore"
	"chatnet/internal/onesignalx"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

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
	if _, err := authx.InstallJWTRotationFromEnv(config.Env, s.jwtSecret, log.Printf); err != nil {
		return fmt.Errorf("jwt rotation: %w", err)
	}
	if geo, err := loadTravelGeography(config.Env("TRAVEL_BOUNDARIES_PATH", "")); err != nil {
		log.Printf("travel geography unavailable: %v", err)
	} else {
		s.travelGeo = geo
		log.Printf("travel geography loaded: %s", geo.Version)
	}
	port := config.Env("PORT", "8083")
	log.Printf("feed service listening on :%s", port)
	return httpx.RunServer(&http.Server{Addr: ":" + port, Handler: s.routes()}, s.runTravelDocumentCleanup, s.runSocialEventReminders, database.ObservePool("feed", db), redisx.ObservePool("feed", "regular", rdb))
}

// routes maps every endpoint; session-protected ones validate the cached
// session before the handler runs.
func (s *server) routes() *http.ServeMux {
	mux := http.NewServeMux()
	session := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.HandleFunc("GET /ready", httpx.Ready(s.db, s.redis))
	mux.HandleFunc("GET /health", func(w http.ResponseWriter, _ *http.Request) {
		httpx.JSON(w, http.StatusOK, map[string]string{"status": "ok", "service": "feed"})
	})
	mux.Handle("GET /api/feed/discover/posts", session(s.discoverPosts))
	mux.Handle("POST /api/posts/nearby", session(s.nearbyPosts))
	mux.Handle("PUT /api/feed/topics/merge", session(s.mergeTopic))
	mux.Handle("GET /api/feed/topics", session(s.listTopics))
	mux.Handle("GET /api/feed/topics/onboarding", session(s.topicOnboarding))
	mux.Handle("PUT /api/feed/topics/onboarding", session(s.topicOnboarding))
	mux.Handle("PUT /api/feed/topics/preference", session(s.changeTopicPreference))
	mux.Handle("DELETE /api/feed/topics/preference", session(s.changeTopicPreference))
	s.registerSocialEvents(mux)
	s.registerSavedCollections(mux)
	mux.Handle("GET /api/posts", session(s.list))
	mux.Handle("GET /api/posts/{id}", session(s.detailPost))
	mux.Handle("PUT /api/posts/{id}/view", session(s.recordPostView))
	mux.Handle("GET /api/posts/{id}/insights", session(s.postInsights))
	mux.Handle("PATCH /api/posts/{id}", session(s.editPost))
	mux.Handle("DELETE /api/posts/{id}", session(s.deletePost))
	mux.Handle("POST /api/posts/{id}/save", session(s.toggleSave))
	mux.Handle("PATCH /api/posts/{id}/comments/{commentId}", session(s.editComment))
	mux.Handle("DELETE /api/posts/{id}/comments/{commentId}", session(s.deleteComment))
	mux.Handle("POST /api/feed/reports", session(s.reportFeed))
	mux.Handle("GET /api/feed/moderation/me", session(s.getModerationMe))
	mux.Handle("GET /api/feed/moderation/reports", session(s.listModerationReports))
	mux.Handle("PATCH /api/feed/moderation/reports/{id}", session(s.reviewModerationReport))
	mux.Handle("POST /api/posts/{id}/repost", session(s.createRepost))
	mux.Handle("POST /api/posts/{id}/thread-parts", session(s.addThreadPart))
	mux.Handle("DELETE /api/posts/{id}/repost", session(s.removeRepost))
	mux.Handle("POST /api/posts", session(s.create))
	mux.Handle("GET /api/feed/notifications", session(s.notificationCenter))
	mux.Handle("POST /api/feed/notifications/read-all", session(s.readNotificationCenter))
	mux.Handle("POST /api/feed/notifications/{source}/{id}/read", session(s.readNotificationCenter))
	mux.Handle("GET /api/feed/mentions", session(s.listPostMentions))
	mux.Handle("POST /api/feed/mentions/{id}/read", session(s.readPostMention))
	for _, action := range []string{"unread", "hide"} {
		mux.Handle("POST /api/feed/mentions/{id}/"+action, session(func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, action, false) }))
	}
	mux.Handle("POST /api/feed/mentions/read-all", session(func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "read", true) }))
	mux.Handle("POST /api/posts/{id}/like", session(s.like))
	mux.Handle("POST /api/posts/{id}/reactions", session(s.react))
	mux.Handle("GET /api/posts/{id}/reactions", session(s.listPostReactionUsers))
	mux.Handle("GET /api/posts/{id}/comments", session(s.listCommentPage))
	mux.Handle("POST /api/posts/{id}/comments", session(s.addComment))
	mux.Handle("PUT /api/posts/{id}/comments/settings", session(s.setPostComments))
	mux.Handle("PUT /api/posts/{id}/archive", session(s.setPostArchive))
	mux.Handle("GET /api/posts/{id}/comments/{commentId}/reactions", session(s.listCommentReactionUsers))
	mux.Handle("PUT /api/posts/{id}/comments/{commentId}/like", session(s.changeCommentLike))
	mux.Handle("DELETE /api/posts/{id}/comments/{commentId}/like", session(s.changeCommentLike))
	mux.Handle("GET /api/stories", session(s.listStories))
	mux.Handle("GET /api/stories/privacy/hidden-viewers", session(s.storyHiddenViewers))
	mux.Handle("PUT /api/stories/privacy/hidden-viewers", session(s.storyHiddenViewers))
	// Signed media URL; the signature is the credential.
	mux.HandleFunc("GET /api/stories/{id}/media", s.serveStoryMedia)
	mux.Handle("GET /api/stories/references", session(s.listStoryReferences))
	mux.Handle("POST /api/stories", session(s.createStory))
	mux.Handle("DELETE /api/stories/{id}", session(s.deleteStory))
	mux.Handle("GET /api/stories/{id}/like", session(s.getStoryLikes))
	mux.Handle("PUT /api/stories/{id}/like", session(s.changeStoryLike))
	mux.Handle("DELETE /api/stories/{id}/like", session(s.changeStoryLike))
	mux.Handle("PUT /api/stories/{id}/view", session(s.recordStoryView))
	mux.Handle("GET /api/stories/{id}/views", session(s.listStoryViews))
	mux.Handle("GET /api/stories/highlights", session(s.listStoryHighlights))
	mux.Handle("PUT /api/stories/{id}/highlight", session(s.changeStoryHighlight))
	mux.Handle("DELETE /api/stories/{id}/highlight", session(s.changeStoryHighlight))
	s.mountMarketplace(mux)
	s.mountTravelPassport(mux)
	s.mountPlaces(mux)
	s.mountModerationAppeals(mux)
	s.mountTravelCommunity(mux)
	return mux
}
