package main

import (
	"context"
	"errors"

	"github.com/jackc/pgx/v5/pgxpool"
)

// feedEngagementStore owns the SQL for saves, comment likes, comment edits
// and deletes, and reports. Every statement re-checks post visibility and
// blocks, so a stale client cannot act on content it can no longer see.
type feedEngagementStore struct {
	db *pgxpool.Pool
}

func (s *server) engagement() feedEngagementStore { return feedEngagementStore{db: s.db} }

// toggleSave removes the save if there is one, otherwise adds it.
var errSavedLock = errors.New("cannot lock saved collections")

func (f feedEngagementStore) toggleSave(ctx context.Context, postID, userID int64) error {
	tx, err := f.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	// Collections lock first so saving never races a collection change.
	if err = lockSavedCollections(ctx, tx, userID); err != nil {
		return errSavedLock
	}
	tag, err := tx.Exec(ctx, `DELETE FROM saved_posts WHERE post_id=$1 AND user_id=$2`, postID, userID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		if _, err = tx.Exec(ctx, `INSERT INTO saved_posts(post_id,user_id) VALUES($1,$2) ON CONFLICT DO NOTHING`, postID, userID); err != nil {
			return err
		}
	}
	return tx.Commit(ctx)
}

// setCommentLike reports false when the comment is not visible to the user.
func (f feedEngagementStore) setCommentLike(ctx context.Context, postID, commentID, userID int64, liked bool) (bool, error) {
	var visible bool
	err := f.db.QueryRow(ctx, `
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
		SELECT EXISTS (SELECT 1 FROM visible_comment)`, postID, userID, commentID, liked).Scan(&visible)
	return visible, err
}

// editComment keeps a comment non-empty unless it still has attachments.
func (f feedEngagementStore) editComment(ctx context.Context, postID, commentID, userID int64, content string) (bool, error) {
	tag, err := f.db.Exec(ctx, `UPDATE comments c SET content=$1,updated_at=NOW()
 WHERE c.id=$4 AND c.post_id=$3 AND c.user_id=$2 AND c.moderation_removed_at IS NULL
 AND ($1 <> '' OR jsonb_array_length(c.attachments) > 0)
 AND EXISTS(SELECT 1 FROM posts p WHERE p.id=c.post_id AND `+feedAccessSQL+`)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))`, content, userID, postID, commentID)
	return err == nil && tag.RowsAffected() > 0, err
}

func (f feedEngagementStore) deleteComment(ctx context.Context, postID, commentID, userID int64) (bool, error) {
	tag, err := f.db.Exec(ctx, `DELETE FROM comments c WHERE c.id=$1 AND c.post_id=$3 AND c.user_id=$2
 AND EXISTS(SELECT 1 FROM posts p WHERE p.id=c.post_id AND `+feedAccessSQL+`)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))`, commentID, userID, postID)
	return err == nil && tag.RowsAffected() > 0, err
}

// canReport says whether the user may still see the reported target. Posts
// are checked by the caller with canReadPost.
func (f feedEngagementStore) canReport(ctx context.Context, targetType string, targetID, userID int64) (bool, error) {
	var query string
	switch targetType {
	case "comment":
		query = `SELECT EXISTS(SELECT 1 FROM comments c JOIN posts p ON p.id=c.post_id WHERE c.id=$1 AND c.moderation_removed_at IS NULL AND ` + feedAccessSQL + ` AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id)))`
	case "story":
		query = `SELECT EXISTS(SELECT 1 FROM stories st WHERE id=$1 AND moderation_removed_at IS NULL AND expires_at>NOW() AND story_viewer_allowed(st.user_id,$2))`
	case "place_review":
		query = "SELECT EXISTS(SELECT 1 FROM place_reviews v WHERE v.id=$1 AND " + placeReviewAccessSQL + ")"
	default:
		return false, nil
	}
	var allowed bool
	err := f.db.QueryRow(ctx, query, targetID, userID).Scan(&allowed)
	return allowed, err
}

// reportGroup files a group report through the shared chat moderation flow.
// It answers created, duplicate, limited or a not-found result.
func (f feedEngagementStore) reportGroup(ctx context.Context, userID, groupID int64, reason string) (string, error) {
	var result string
	err := f.db.QueryRow(ctx, "SELECT report_chat_group($1,$2,$3,'')", userID, groupID, reason).Scan(&result)
	return result, err
}

// saveReport keeps one report per reporter and target; reporting again
// replaces the reason and reopens it.
func (f feedEngagementStore) saveReport(ctx context.Context, userID int64, targetType string, targetID int64, reason string) error {
	_, err := f.db.Exec(ctx, `INSERT INTO feed_reports(reporter_id,target_type,target_id,reason) VALUES($1,$2,$3,$4) ON CONFLICT(reporter_id,target_type,target_id) DO UPDATE SET reason=EXCLUDED.reason,status='pending',created_at=NOW()`, userID, targetType, targetID, reason)
	return err
}
