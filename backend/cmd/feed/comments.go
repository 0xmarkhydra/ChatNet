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
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5"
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
		body := "Có người vừa bình luận bài viết của bạn."
		if kind == "reply" {
			body = "Có người vừa trả lời bình luận của bạn."
		}
		s.pushPostActivity(postID, body, "post."+kind, []int64{recipient})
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
