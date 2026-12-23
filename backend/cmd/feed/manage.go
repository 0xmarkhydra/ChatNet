package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/jackc/pgx/v5"
)

// A block in either direction overrides post visibility.
const directPostAccessSQL = `p.moderation_removed_at IS NULL AND (p.archived_at IS NULL OR p.user_id=$2) AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=p.user_id) OR (b.blocker_id=p.user_id AND b.blocked_id=$2)) AND ((p.community_id IS NOT NULL AND EXISTS(SELECT 1 FROM conversation_members cm WHERE cm.conversation_id=p.community_id AND cm.user_id=$2)) OR (p.community_id IS NULL AND (p.user_id=$2 OR p.visibility='public' OR
 (p.visibility='friends' AND EXISTS(SELECT 1 FROM friend_connections fc
 WHERE fc.user_low=LEAST(p.user_id,$2) AND fc.user_high=GREATEST(p.user_id,$2)
 AND fc.status='accepted')))))`

const originalPostAccessSQL = `original.moderation_removed_at IS NULL AND original.archived_at IS NULL AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=original.user_id) OR (b.blocker_id=original.user_id AND b.blocked_id=$2)) AND (original.user_id=$2 OR original.visibility='public' OR
 (original.visibility='friends' AND EXISTS(SELECT 1 FROM friend_connections fc
 WHERE fc.user_low=LEAST(original.user_id,$2) AND fc.user_high=GREATEST(original.user_id,$2)
 AND fc.status='accepted')))`

const feedAccessSQL = directPostAccessSQL + ` AND (p.repost_of IS NULL OR EXISTS (
 SELECT 1 FROM posts original WHERE original.id=p.repost_of AND original.visibility<>'private' AND ` + originalPostAccessSQL + `))`

func validVisibility(s string) bool { return s == "public" || s == "friends" || s == "private" }
func validBackground(s string) bool {
	switch s {
	case "", "violet", "blue", "sunset", "mint", "night":
		return true
	}
	return false
}
func feedID(w http.ResponseWriter, s string) (int64, bool) {
	id, err := strconv.ParseInt(s, 10, 64)
	if err != nil || id < 1 {
		httpx.Error(w, 400, "invalid id")
		return 0, false
	}
	return id, true
}
func (s *server) canReadPost(ctx context.Context, id, uid int64) bool {
	var ok bool
	err := s.db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM posts p WHERE p.id=$1 AND `+feedAccessSQL+`)`, id, uid).Scan(&ok)
	return err == nil && ok
}
func (s *server) respondPost(w http.ResponseWriter, r *http.Request, id, uid int64, status int) {
	var p post
	var originalID int64
	err := s.db.QueryRow(r.Context(), `SELECT p.id,u.username,u.display_name,p.content,p.likes_count,p.created_at,
 p.visibility,p.background,p.updated_at,COALESCE(p.repost_kind,''),COALESCE(p.repost_of,0), CASE WHEN p.visibility='public' THEN p.publish_location END,
 EXISTS(SELECT 1 FROM post_likes WHERE post_id=p.id AND user_id=$2),
 EXISTS(SELECT 1 FROM saved_posts WHERE post_id=p.id AND user_id=$2),p.community_id,COALESCE((SELECT name FROM conversations WHERE id=p.community_id),''),p.topic_name,p.topic_key,p.topic_names,p.photo_source,p.camera_captured_at,p.comments_enabled,p.archived_at IS NOT NULL,`+postPlaceSQL+`
 FROM posts p JOIN users u ON u.id=p.user_id
 WHERE p.id=$1 AND `+feedAccessSQL, id, uid).Scan(
		&p.ID, &p.Author, &p.AuthorDisplayName, &p.Content, &p.Likes, &p.CreatedAt,
		&p.Visibility, &p.Background, &p.UpdatedAt, &p.RepostKind, &originalID, &p.PublishLocation, &p.Liked, &p.Saved, &p.CommunityID, &p.CommunityName, &p.Topic, &p.TopicKey, &p.Topics, &p.PhotoSource, &p.CameraCapturedAt, &p.CommentsEnabled, &p.Archived, &p.Place)
	if err != nil {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err := s.attachPostReactions(r.Context(), &p, uid); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load post reactions")
		return
	}
	if err := s.attachRepost(r.Context(), &p, originalID, uid); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, http.StatusNotFound, "post not found")
		} else {
			httpx.Error(w, http.StatusInternalServerError, "cannot load repost")
		}
		return
	}
	if err := s.attachThreadParts(r.Context(), &p); err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot load thread")
		return
	}
	if r.Method == http.MethodGet && r.URL.Query().Get("comments") == "none" {
		var count int
		if err := s.db.QueryRow(r.Context(), `SELECT COUNT(*) FROM comments c JOIN posts p ON p.id=c.post_id WHERE `+visibleCommentSQL+` AND `+feedAccessSQL, p.ID, uid).Scan(&count); err != nil {
			httpx.Error(w, 500, "cannot count comments")
			return
		}
		p.CommentCount = &count
		p.Comments = []comment{}
	} else if r.Method == http.MethodGet && r.URL.Query().Get("comments") == "preview" {
		if err := s.attachCommentPreview(r, &p, uid); err != nil {
			httpx.Error(w, 500, "cannot load comment preview")
			return
		}
	} else {
		p.Comments = s.comments(r, p.ID, uid)
	}
	p.Attachments = s.postAttachments(r.Context(), p.ID)
	httpx.JSON(w, status, p)
}
func (s *server) detailPost(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	s.respondPost(w, r, id, c.UserID, 200)
}
func (s *server) editPost(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	var b struct {
		Content, Visibility, Background string
		PlaceID                         *string       `json:"placeId"`
		PublishLocation                 *postLocation `json:"publishLocation"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 32*1024))
	d.DisallowUnknownFields()
	if d.Decode(&b) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return
	}
	b.Content = strings.TrimSpace(b.Content)
	if !validVisibility(b.Visibility) || !validBackground(b.Background) || utf8.RuneCountInString(b.Content) > 5000 {
		httpx.Error(w, 400, "invalid post")
		return
	}
	if b.Content == "" {
		var media bool
		err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM post_attachments a JOIN posts p ON p.id=a.post_id WHERE a.post_id=$1 AND p.user_id=$2)`, id, c.UserID).Scan(&media)
		if err != nil {
			httpx.Error(w, 500, "cannot check media")
			return
		}
		if !media {
			httpx.Error(w, 400, "post needs text or media")
			return
		}
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot update post")
		return
	}
	defer tx.Rollback(r.Context())
	var previousVisibility string
	var location *postLocation
	var communityID *int64
	var topicKeys []string
	if err := tx.QueryRow(r.Context(), `SELECT p.visibility,p.publish_location,p.community_id,p.topic_keys FROM posts p WHERE p.id=$1 AND p.user_id=$2 AND p.archived_at IS NULL AND p.repost_kind IS DISTINCT FROM 'quick' AND `+directPostAccessSQL+` FOR UPDATE`, id, c.UserID).Scan(&previousVisibility, &location, &communityID, &topicKeys); err != nil {
		httpx.Error(w, 404, "post not found")
		return
	}
	if communityID != nil {
		b.Visibility = "private"
	}
	if len(topicKeys) > 0 && b.Visibility != "public" {
		httpx.Error(w, 400, "topic posts must be public")
		return
	}
	if b.Visibility != "public" {
		location = nil
	} else if previousVisibility != "public" {
		if !validPostLocationNow(b.PublishLocation) {
			httpx.Error(w, 400, publicLocationRequired)
			return
		}
		location = b.PublishLocation
	}
	if b.PlaceID != nil {
		if _, ok := postPlace(w, r, tx, *b.PlaceID, b.Visibility == "public" && communityID == nil); !ok {
			return
		}
	}
	if b.Visibility != "public" {
		empty := ""
		b.PlaceID = &empty
	}
	tag, err := tx.Exec(r.Context(), `UPDATE posts SET content=$1,visibility=$2,background=$3,updated_at=NOW(),publish_location=$6,place_id=NULLIF(COALESCE($7::text,place_id),'') WHERE id=$4 AND user_id=$5 AND repost_kind IS DISTINCT FROM 'quick'`, b.Content, b.Visibility, b.Background, id, c.UserID, location, b.PlaceID)
	if err != nil {
		httpx.Error(w, 500, "cannot update post")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "post not found")
		return
	}
	newMentions, err := s.syncPostMentions(r.Context(), tx, id, c.UserID, b.Content, b.Visibility)
	if err != nil {
		httpx.Error(w, 500, "cannot update post mentions")
		return
	}
	var authorName string
	if err := tx.QueryRow(r.Context(), `SELECT display_name FROM users WHERE id=$1`, c.UserID).Scan(&authorName); err != nil {
		httpx.Error(w, 500, "cannot load post author")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot update post")
		return
	}
	s.pushPostMentions(id, authorName, newMentions)
	if communityID == nil {
		s.publishTravelUpdate(r.Context(), travelScopePosts, c.UserID)
	}
	s.respondPost(w, r, id, c.UserID, 200)
}
func (s *server) deletePost(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	var communityID *int64
	err := s.db.QueryRow(r.Context(), `DELETE FROM posts WHERE id=$1 AND user_id=$2 RETURNING community_id`, id, c.UserID).Scan(&communityID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot delete post")
		return
	}
	if communityID == nil {
		s.publishTravelUpdate(r.Context(), travelScopePosts, c.UserID)
	}
	w.WriteHeader(204)
}
func (s *server) toggleSave(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	if !s.canReadPost(r.Context(), id, c.UserID) {
		httpx.Error(w, 404, "post not found")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, 500, "cannot save")
		return
	}
	defer tx.Rollback(r.Context())
	if err = lockSavedCollections(r.Context(), tx, c.UserID); err != nil {
		httpx.Error(w, 503, "cannot update saved")
		return
	}
	tag, err := tx.Exec(r.Context(), `DELETE FROM saved_posts WHERE post_id=$1 AND user_id=$2`, id, c.UserID)
	if err != nil {
		httpx.Error(w, 500, "cannot update saved")
		return
	}
	if tag.RowsAffected() == 0 {
		if _, err = tx.Exec(r.Context(), `INSERT INTO saved_posts(post_id,user_id) VALUES($1,$2) ON CONFLICT DO NOTHING`, id, c.UserID); err != nil {
			httpx.Error(w, 500, "cannot save")
			return
		}
	}
	if err = tx.Commit(r.Context()); err != nil {
		httpx.Error(w, 500, "cannot commit")
		return
	}
	s.respondPost(w, r, id, c.UserID, 200)
}
func (s *server) changeCommentLike(w http.ResponseWriter, r *http.Request) {
	postID, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	commentID, ok := feedID(w, r.PathValue("commentId"))
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	var visible bool
	err := s.db.QueryRow(r.Context(), `
		WITH visible_comment AS MATERIALIZED (
			SELECT c.id FROM comments c JOIN posts p ON p.id=c.post_id
			WHERE p.id=$1 AND c.id=$3 AND c.moderation_removed_at IS NULL AND `+feedAccessSQL+`
			AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
				(b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))
		), added AS (
			INSERT INTO comment_likes (comment_id, user_id)
			SELECT id,$2 FROM visible_comment WHERE $4::boolean
			ON CONFLICT (comment_id, user_id) DO NOTHING
			RETURNING 1
		), removed AS (
			DELETE FROM comment_likes l USING visible_comment c
			WHERE l.comment_id=c.id AND l.user_id=$2 AND NOT $4::boolean
			RETURNING 1
		)
		SELECT EXISTS (SELECT 1 FROM visible_comment)`, postID, claims.UserID, commentID, r.Method == http.MethodPut).Scan(&visible)
	if err != nil {
		httpx.Error(w, http.StatusInternalServerError, "cannot update comment like")
		return
	}
	if !visible {
		httpx.Error(w, http.StatusNotFound, "comment not found")
		return
	}
	s.respondPost(w, r, postID, claims.UserID, http.StatusOK)
}

func (s *server) editComment(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	cid, ok := feedID(w, r.PathValue("commentId"))
	if !ok {
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	var b struct{ Content string }
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16*1024))
	d.DisallowUnknownFields()
	if d.Decode(&b) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return
	}
	b.Content = strings.TrimSpace(b.Content)
	if utf8.RuneCountInString(b.Content) > 1000 {
		httpx.Error(w, 400, "invalid comment")
		return
	}
	tag, err := s.db.Exec(r.Context(), `UPDATE comments c SET content=$1,updated_at=NOW()
 WHERE c.id=$4 AND c.post_id=$3 AND c.user_id=$2 AND c.moderation_removed_at IS NULL
 AND ($1 <> '' OR jsonb_array_length(c.attachments) > 0)
 AND EXISTS(SELECT 1 FROM posts p WHERE p.id=c.post_id AND `+feedAccessSQL+`)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))`, b.Content, c.UserID, id, cid)
	if err != nil {
		httpx.Error(w, 500, "cannot edit comment")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "comment not found")
		return
	}
	s.respondPost(w, r, id, c.UserID, 200)
}
func (s *server) deleteComment(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	cid, ok := feedID(w, r.PathValue("commentId"))
	if !ok {
		return
	}
	c, _ := authx.ClaimsFromContext(r.Context())
	tag, err := s.db.Exec(r.Context(), `DELETE FROM comments c WHERE c.id=$1 AND c.post_id=$3 AND c.user_id=$2
 AND EXISTS(SELECT 1 FROM posts p WHERE p.id=c.post_id AND `+feedAccessSQL+`)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))`, cid, c.UserID, id)
	if err != nil {
		httpx.Error(w, 500, "cannot delete comment")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "comment not found")
		return
	}
	s.respondPost(w, r, id, c.UserID, 200)
}
func (s *server) reportFeed(w http.ResponseWriter, r *http.Request) {
	c, _ := authx.ClaimsFromContext(r.Context())
	if !s.allowFeedWrite(w, r, "report", 10, time.Hour) {
		return
	}
	var b struct {
		TargetType string
		TargetID   int64
		Reason     string
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 8*1024))
	d.DisallowUnknownFields()
	if d.Decode(&b) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return
	}
	b.Reason = strings.TrimSpace(b.Reason)
	if b.TargetID < 1 || (b.TargetType != "post" && b.TargetType != "comment" && b.TargetType != "story" && b.TargetType != "community" && b.TargetType != "place_review" && b.TargetType != "product") ||
		utf8.RuneCountInString(b.Reason) < 5 || utf8.RuneCountInString(b.Reason) > 500 {
		httpx.Error(w, 400, "invalid report")
		return
	}
	var allowed bool
	var err error
	switch b.TargetType {
	case "product":
		s.reportMarketProduct(w, r, c.UserID, b.TargetID, b.Reason)
		return
	case "community":
		var result string
		err = s.db.QueryRow(r.Context(), "SELECT report_chat_group($1,$2,$3,'')", c.UserID, b.TargetID, b.Reason).Scan(&result)
		if err != nil {
			httpx.Error(w, 503, "cannot report group")
			return
		}
		switch result {
		case "created", "duplicate":
			httpx.JSON(w, 201, map[string]string{"status": "received"})
		case "limited":
			httpx.Error(w, 429, "daily group report limit reached")
		default:
			httpx.Error(w, 404, "content not found")
		}
		return
	case "post":
		allowed = s.canReadPost(r.Context(), b.TargetID, c.UserID)
	case "comment":
		err = s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM comments c JOIN posts p ON p.id=c.post_id WHERE c.id=$1 AND c.moderation_removed_at IS NULL AND `+feedAccessSQL+` AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id)))`, b.TargetID, c.UserID).Scan(&allowed)
	case "story":
		err = s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM stories st WHERE id=$1 AND moderation_removed_at IS NULL AND expires_at>NOW() AND story_viewer_allowed(st.user_id,$2))`, b.TargetID, c.UserID).Scan(&allowed)
	case "place_review":
		err = s.db.QueryRow(r.Context(), "SELECT EXISTS(SELECT 1 FROM place_reviews v WHERE v.id=$1 AND "+placeReviewAccessSQL+")", b.TargetID, c.UserID).Scan(&allowed)
	}
	if err != nil {
		httpx.Error(w, 500, "cannot check report")
		return
	}
	if !allowed {
		httpx.Error(w, 404, "content not found")
		return
	}
	_, err = s.db.Exec(r.Context(), `INSERT INTO feed_reports(reporter_id,target_type,target_id,reason) VALUES($1,$2,$3,$4) ON CONFLICT(reporter_id,target_type,target_id) DO UPDATE SET reason=EXCLUDED.reason,status='pending',created_at=NOW()`, c.UserID, b.TargetType, b.TargetID, b.Reason)
	if err != nil {
		httpx.Error(w, 500, "cannot save report")
		return
	}
	httpx.JSON(w, 201, map[string]string{"status": "received"})
}
