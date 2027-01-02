package main

import (
	socialdomain "chatnet/cmd/feed/internal/social"
	"context"
	"encoding/json"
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

type post struct {
	Archived            bool                `json:"archived"`
	CommentsEnabled     bool                `json:"commentsEnabled"`
	viewerFriend        bool                // Internal recent friend/own repost ranking signal; never exposed in JSON.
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

// feedEligibleSQL selects the posts a list may show. $13 marks a home
// timeline, $14 limits saved posts to one collection and $15 keeps only video posts.
var feedEligibleSQL = `
		WITH eligible AS NOT MATERIALIZED (
		  SELECT p.id, p.created_at, p.repost_kind, p.repost_of,
		    social.connected, activity.priority_author, feed_rank.priority
		  FROM posts p JOIN users u ON u.id=p.user_id
		  CROSS JOIN LATERAL (SELECT p.user_id=$2 OR EXISTS (
		    SELECT 1 FROM friend_connections f WHERE f.status='accepted'
		    AND f.user_low=LEAST(p.user_id,$2) AND f.user_high=GREATEST(p.user_id,$2)
		  ) AS connected) social
		  CROSS JOIN LATERAL (SELECT social.connected AND (p.user_id<>$2 OR p.repost_kind IS NOT NULL) AS priority_author) activity
		  CROSS JOIN LATERAL (SELECT CASE WHEN $9::boolean AND activity.priority_author
		    AND p.created_at BETWEEN $10::timestamptz - INTERVAL '24 hours' AND $10::timestamptz
		    THEN 1 ELSE 0 END AS priority) feed_rank
		  WHERE ((p.archived_at IS NULL AND $4<>'archived') OR (p.archived_at IS NOT NULL AND $4='archived' AND p.user_id=$2))
		    AND ((NOT $9::boolean AND ($13::boolean OR $1::bigint=0 OR (NOT $12::boolean AND p.id<$1) OR ($12::boolean AND p.id>$1)))
		    OR ($9::boolean AND p.created_at <= $10::timestamptz))
		    AND (NOT $13::boolean OR p.repost_kind IS DISTINCT FROM 'quick' OR social.connected) AND ($5='' OR u.username=$5) AND ($7::bigint=0 OR p.community_id=$7) AND ($8='' OR (p.topic_keys @> ARRAY[COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$8),$8::text)] AND p.visibility='public' AND p.community_id IS NULL)) AND ` + feedAccessSQL + `
		  AND ($4='all' OR ($4='public' AND p.visibility='public') OR ($4 IN ('mine','archived') AND p.user_id=$2)
		       OR ($4='saved' AND EXISTS(SELECT 1 FROM saved_posts x WHERE x.post_id=p.id AND x.user_id=$2)
		         AND ($14::bigint=0 OR EXISTS(SELECT 1 FROM saved_collection_items i WHERE i.collection_id=$14 AND i.user_id=$2 AND i.post_id=p.id)))
		       OR ($4='following' AND (social.connected OR (p.visibility='public' AND p.community_id IS NULL AND EXISTS (
		          SELECT 1 FROM user_follows f WHERE f.follower_id=$2 AND f.followed_id=p.user_id
		       )) OR (p.visibility='public' AND p.community_id IS NULL AND EXISTS (
		          SELECT 1 FROM post_topics pt JOIN topic_preferences tp ON tp.topic_key=pt.topic_key
		          WHERE pt.post_id=p.id AND tp.user_id=$2 AND tp.preference='follow'
		       )))))
		  AND (p.user_id=$2 OR $4 NOT IN ('all','following') OR $5<>'' OR $6<>'' OR $7::bigint<>0 OR $8<>'' OR NOT EXISTS (
		      SELECT 1 FROM post_topics pt JOIN topic_preferences tp ON tp.topic_key=pt.topic_key
		      WHERE (pt.post_id=p.id OR ($13::boolean AND pt.post_id=p.repost_of)) AND tp.user_id=$2 AND tp.preference='mute'
		  ))
		  AND (NOT $13::boolean OR NOT EXISTS (
		      SELECT 1 FROM feed_reports r WHERE r.reporter_id=$2 AND r.target_type='post'
		      AND r.target_id IN (p.id,p.repost_of) AND r.status IN ('pending','removed')
		  ))
		  AND ($6='' OR ` + searchx.FoldSQL("p.content") + ` LIKE '%' || ` + searchx.FoldSQL("$6") + ` || '%'
		       OR ` + searchx.FoldSQL("u.username") + ` LIKE '%' || ` + searchx.FoldSQL("$6") + ` || '%'
		       OR ` + searchx.FoldSQL("u.display_name") + ` LIKE '%' || ` + searchx.FoldSQL("$6") + ` || '%')
		  AND ($15::text='' OR EXISTS(SELECT 1 FROM post_attachments video
		       WHERE video.post_id=COALESCE(p.repost_of,p.id) AND video.kind='video'))
`

// Home timelines collapse quick reposts so each original shows once.
const feedCollapsedPageSQL = `		), quick AS (
		  SELECT DISTINCT ON (repost_of) repost_of, id, priority, created_at
		  FROM eligible WHERE $13::boolean AND repost_kind='quick'
		  ORDER BY repost_of, priority DESC, created_at DESC, id DESC
		), page AS (
		  SELECT e.id, e.connected, e.priority_author, e.priority
		  FROM eligible e
		  LEFT JOIN quick q ON q.repost_of=CASE WHEN e.repost_kind='quick' THEN e.repost_of ELSE e.id END
		  WHERE (NOT $13::boolean OR $1::bigint=0 OR (e.priority,e.id)<($11::int,$1::bigint))
		    AND (q.id IS NULL OR (e.id=q.id AND NOT EXISTS (
		      SELECT 1 FROM eligible original WHERE original.id=q.repost_of
		      AND (original.priority,original.created_at,original.id)>(q.priority,q.created_at,q.id)
		    )) OR (e.id=q.repost_of AND (e.priority,e.created_at,e.id)>(q.priority,q.created_at,q.id)))
		  ORDER BY e.priority DESC, CASE WHEN $12::boolean THEN e.id END ASC, e.id DESC LIMIT $3
		)
`

// Other lists keep every post, so they page eligible rows directly instead of
// sorting all of them to find repeated reposts.
const feedPlainPageSQL = `
		), page AS (
		  SELECT e.id, e.connected, e.priority_author, e.priority
		  FROM eligible e
		  WHERE (NOT $13::boolean OR $1::bigint=0 OR (e.priority,e.id)<($11::int,$1::bigint))
		  ORDER BY e.priority DESC, CASE WHEN $12::boolean THEN e.id END ASC, e.id DESC LIMIT $3
		)
`

var feedSelectSQL = `		SELECT p.id,u.username,u.display_name,p.content,p.likes_count,p.created_at,
		       p.visibility,p.background,p.updated_at,COALESCE(p.repost_kind,''),COALESCE(p.repost_of,0), CASE WHEN p.visibility='public' THEN p.publish_location END,
		       EXISTS(SELECT 1 FROM saved_posts x WHERE x.post_id=p.id AND x.user_id=$2),p.community_id,COALESCE((SELECT name FROM conversations WHERE id=p.community_id),''),p.topic_name,p.topic_key,p.topic_names,p.photo_source,p.camera_captured_at,p.comments_enabled,p.archived_at IS NOT NULL,` + postPlaceSQL + `,
            CASE WHEN $4='all' AND $5='' AND $6='' AND $7::bigint=0 AND $8='' THEN (
              CASE WHEN EXISTS (SELECT 1 FROM post_topics pt JOIN topic_preferences tp ON tp.topic_key=pt.topic_key WHERE pt.post_id IN (p.id,p.repost_of) AND tp.user_id=$2 AND tp.preference='follow') THEN 30 ELSE 0 END
              + CASE WHEN EXISTS (
                  SELECT 1 FROM post_topics candidate JOIN post_topics prior ON prior.topic_key=candidate.topic_key
                  JOIN saved_posts sp ON sp.post_id=prior.post_id AND sp.user_id=$2
                  JOIN posts history ON history.id=sp.post_id
                  WHERE candidate.post_id IN (p.id,p.repost_of) AND prior.post_id<>candidate.post_id AND history.visibility='public'
                  AND history.archived_at IS NULL AND history.moderation_removed_at IS NULL AND history.community_id IS NULL AND NOT EXISTS (
                   SELECT 1 FROM feed_reports r WHERE r.reporter_id=$2 AND r.target_type='post'
                   AND r.target_id=history.id AND r.status IN ('pending','removed'))
                  AND NOT EXISTS (SELECT 1 FROM user_blocks b
                   WHERE (b.blocker_id=$2 AND b.blocked_id=history.user_id) OR (b.blocker_id=history.user_id AND b.blocked_id=$2))
                ) THEN 6 ELSE 0 END
              + LEAST(20,GREATEST(0,COALESCE(source.likes_count,p.likes_count))*2)
              + GREATEST(0,15-LEAST(15,GREATEST(0,FLOOR(EXTRACT(EPOCH FROM ((CASE WHEN $9::boolean THEN $10::timestamptz ELSE now() END)-p.created_at))/86400)::int)))
              + CASE WHEN page.connected THEN 15 ELSE 0 END
              + CASE WHEN COALESCE(source.visibility,p.visibility)='public' AND p.community_id IS NULL AND source.community_id IS NULL AND cardinality(COALESCE(source.topic_keys,p.topic_keys))>0 AND COALESCE(source.likes_count,p.likes_count)<3 THEN 10 ELSE 0 END
            )::int ELSE NULL END,
            ($4='all' AND $13::boolean AND page.priority_author), page.priority,COUNT(*) OVER ()
		FROM page JOIN posts p ON p.id=page.id JOIN users u ON u.id=p.user_id
		LEFT JOIN posts source ON source.id=p.repost_of AND p.repost_kind='quick'
		ORDER BY page.priority DESC, CASE WHEN $12::boolean THEN p.id END ASC, p.id DESC`

var (
	feedListSQL      = feedEligibleSQL + feedCollapsedPageSQL + feedSelectSQL
	feedPlainListSQL = feedEligibleSQL + feedPlainPageSQL + feedSelectSQL
)

func (s *server) list(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	params := r.URL.Query()
	// Backwards-compatible default; clients using load-more request bounded pages.
	limit := 100
	if value := params.Get("limit"); value != "" {
		n, err := strconv.Atoi(value)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, http.StatusBadRequest, "invalid limit (1-100)")
			return
		}
		limit = n
	}
	author := strings.TrimSpace(params.Get("author"))
	if len(author) > 64 {
		httpx.Error(w, 400, "invalid author")
		return
	}
	// Search the complete authorized feed, not just posts already fetched by a client.
	query := strings.TrimSpace(params.Get("q"))
	if utf8.RuneCountInString(query) > 120 {
		httpx.Error(w, http.StatusBadRequest, "invalid search query (max 120 characters)")
		return
	}
	// Treat LIKE metacharacters as literal input, not as user-supplied wildcards.
	if strings.ContainsAny(query, `\%_`) {
		query = strings.NewReplacer(`\`, `\\`, "%", `\%`, "_", `\_`).Replace(query)
	}
	scope := params.Get("scope")
	if scope != "" && scope != "saved" && scope != "mine" && scope != "following" && scope != "public" && scope != "archived" {
		httpx.Error(w, http.StatusBadRequest, "invalid scope")
		return
	}
	if scope == "" {
		scope = "all"
	}
	var collectionID int64
	if raw := params.Get("collection"); raw != "" {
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
	media := params.Get("media")
	if params.Has("media") && media != "video" {
		httpx.Error(w, 400, "invalid media filter")
		return
	}
	rawTopic := params.Get("topic")
	topicKey := socialdomain.NormalizeTopic(rawTopic)
	if (rawTopic != "" && topicKey == "") || !socialdomain.ValidTopic(topicKey) {
		httpx.Error(w, 400, "invalid topic")
		return
	}
	var communityID int64
	if value := params.Get("communityId"); value != "" {
		var err error
		communityID, err = strconv.ParseInt(value, 10, 64)
		if err != nil || communityID < 1 {
			httpx.Error(w, 400, "invalid community id")
			return
		}
	}
	oldest := params.Get("order") == "oldest"
	if oldest && communityID == 0 {
		httpx.Error(w, 400, "oldest order requires a community")
		return
	}
	var before int64
	if value := params.Get("before"); value != "" {
		n, err := strconv.ParseInt(value, 10, 64)
		if err != nil || n < 1 {
			httpx.Error(w, http.StatusBadRequest, "invalid before cursor")
			return
		}
		before = n
	}
	ranked := params.Get("ranked") == "1"
	var rankCursor rankedFeedCursor
	queryLimit := limit
	if ranked {
		if scope != "all" || author != "" || query != "" || communityID != 0 || topicKey != "" || before != 0 {
			httpx.Error(w, 400, "ranked feed requires the default scope and its own cursor")
			return
		}
		var err error
		rankCursor, err = parseRankedFeedCursor(params.Get("cursor"), time.Now())
		if err != nil {
			httpx.Error(w, 400, err.Error())
			return
		}
		before = rankCursor.id
		queryLimit++
	} else if params.Get("cursor") != "" {
		httpx.Error(w, 400, "ranked cursor requires ranked=1")
		return
	}
	// Only home timelines collapse quick reposts; searches, profiles, saved and
	// explicit topic/community lists keep their individual post identities.
	timeline := (scope == "all" || scope == "following") && author == "" && query == "" && communityID == 0 && topicKey == ""
	listSQL := feedPlainListSQL
	if timeline {
		listSQL = feedListSQL
	}
	rows, err := s.db.Query(r.Context(), listSQL, before, claims.UserID, queryLimit, scope, author, query, communityID, topicKey, ranked, rankCursor.at, rankCursor.priority, oldest, timeline, collectionID, media)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load posts")
		return
	}
	defer rows.Close()

	var entries []feedPageRow
	var first feedPageRow
	var rowCount int
	for rows.Next() {
		entry := &first
		if entries != nil {
			entries = append(entries, feedPageRow{})
			entry = &entries[len(entries)-1]
		}
		p := &entry.post
		if rows.Scan(&p.ID, &p.Author, &p.AuthorDisplayName, &p.Content, &p.Likes, &p.CreatedAt, &p.Visibility, &p.Background, &p.UpdatedAt, &p.RepostKind, &entry.originalID, &p.PublishLocation, &p.Saved, &p.CommunityID, &p.CommunityName, &p.Topic, &p.TopicKey, &p.Topics, &p.PhotoSource, &p.CameraCapturedAt, &p.CommentsEnabled, &p.Archived, &p.Place, &p.RecommendationScore, &p.viewerFriend, &entry.priority, &rowCount) != nil {
			httpx.Error(w, 500, "cannot decode feed")
			return
		}
		if entries == nil {
			if rowCount < 1 || rowCount > queryLimit {
				httpx.Error(w, 500, "cannot decode feed")
				return
			}
			entries = make([]feedPageRow, 0, rowCount)
			entries = append(entries, first)
		}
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
	if err := s.attachPageReposts(r.Context(), entries, claims.UserID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load repost")
		return
	}
	pagePosts := make([]*post, 0, len(entries))
	for i := range entries {
		if entries[i].originalID != 0 && entries[i].OriginalPost == nil {
			continue
		}
		pagePosts = append(pagePosts, &entries[i].post)
	}
	if err := s.attachPagePostReactions(r.Context(), pagePosts, claims.UserID); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load post reactions")
		return
	}
	page := indexFeedPage(pagePosts)
	if err := s.attachPageComments(r.Context(), page, claims.UserID, params.Get("comments") == "preview"); err != nil {
		httpx.Error(w, 500, "cannot load comment preview")
		return
	}
	s.attachPageAttachments(r.Context(), pagePosts, page.ids)
	if err := s.attachPageThreadParts(r.Context(), page); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load thread")
		return
	}
	if !ranked && (len(pagePosts) == 0 || pagePosts[0].RecommendationScore == nil) {
		httpx.JSON(w, http.StatusOK, pagePosts)
		return
	}
	posts := make([]post, 0, len(pagePosts))
	for _, p := range pagePosts {
		posts = append(posts, *p)
	}
	if ranked {
		httpx.JSON(w, http.StatusOK, rankedFeedPage{Posts: rankFeedPage(posts, rankCursor.at), NextCursor: nextCursor})
		return
	}
	assignRecommendationOrder(posts)
	httpx.JSON(w, http.StatusOK, posts)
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
	// Normalize the destination only after the decoded request has been hashed.
	destination, err := socialdomain.NormalizePostDestination(body.Topics, body.Topic, body.Visibility, body.Background, body.CommunityID)
	if err != nil {
		httpx.Error(w, http.StatusBadRequest, err.Error())
		return
	}
	body.Visibility = destination.Visibility
	topicNames, topicKeys := destination.TopicNames, destination.TopicKeys
	var topicName, topicKey string
	if len(topicNames) > 0 {
		topicName, topicKey = topicNames[0], topicKeys[0]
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
	place, ok := postPlace(w, r, tx, body.PlaceID, body.Visibility == "public" && body.CommunityID == nil)
	if !ok {
		return
	}
	p.Place = place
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
