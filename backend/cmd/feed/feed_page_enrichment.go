package main

import (
	"context"

	"chatnet/internal/mediax"
)

type feedPageRow struct {
	post
	originalID int64
	priority   int
}

type feedPageIndex struct {
	ids  []int64
	byID map[int64]*post
}

func indexFeedPage(posts []*post) feedPageIndex {
	page := feedPageIndex{ids: make([]int64, 0, len(posts)), byID: make(map[int64]*post, len(posts))}
	for _, p := range posts {
		page.ids = append(page.ids, p.ID)
		page.byID[p.ID] = p
	}
	return page
}

// Only the already-authorized feed page is enriched. A repost's source must
// independently pass the same access check as the single-post lookup.
func (s *server) attachPageReposts(ctx context.Context, entries []feedPageRow, viewer int64) error {
	rootPage := feedPageIndex{ids: make([]int64, 0, len(entries)), byID: make(map[int64]*post, len(entries))}
	for i := range entries {
		p := &entries[i]
		if p.originalID == 0 && p.Visibility != "private" {
			rootPage.ids = append(rootPage.ids, p.ID)
			rootPage.byID[p.ID] = &p.post
		}
	}
	if err := s.attachPageRootRepostCounts(ctx, rootPage, viewer); err != nil {
		return err
	}
	return s.attachPageRepostSources(ctx, entries, viewer)
}

func (s *server) attachPageRepostSources(ctx context.Context, entries []feedPageRow, viewer int64) error {
	var sourceIDs []int64
	for i := range entries {
		p := &entries[i]
		if p.originalID != 0 {
			sourceIDs = append(sourceIDs, p.originalID)
		}
	}
	if len(sourceIDs) == 0 {
		return nil
	}
	rows, err := s.db.Query(ctx, `SELECT p.id,u.username,u.display_name,p.content
 FROM posts p JOIN users u ON u.id=p.user_id
 WHERE p.id=ANY($1::bigint[]) AND p.repost_of IS NULL AND p.archived_at IS NULL AND p.visibility<>'private' AND `+directPostAccessSQL, sourceIDs, viewer)
	if err != nil {
		return err
	}
	defer rows.Close()
	sources := make(map[int64]repostPreview, len(sourceIDs))
	for rows.Next() {
		var source repostPreview
		if err := rows.Scan(&source.ID, &source.Author, &source.AuthorDisplayName, &source.Content); err != nil {
			return err
		}
		sources[source.ID] = source
	}
	if err := rows.Err(); err != nil {
		return err
	}
	for i := range entries {
		if source, ok := sources[entries[i].originalID]; ok {
			entries[i].OriginalPost = &source
		}
	}
	return nil
}

// rootPage contains only authorized non-private, non-repost posts.
func (s *server) attachPageRootRepostCounts(ctx context.Context, page feedPageIndex, viewer int64) error {
	if len(page.ids) == 0 {
		return nil
	}
	rows, err := s.db.Query(ctx, `SELECT p.repost_of,COUNT(*)::int,COALESCE(MAX(p.id) FILTER (WHERE p.user_id=$2 AND p.repost_kind='quick'),0)
 FROM posts p WHERE p.repost_of=ANY($1::bigint[]) AND `+directPostAccessSQL+` GROUP BY p.repost_of`, page.ids, viewer)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id, mine int64
		var count int
		if err := rows.Scan(&id, &count, &mine); err != nil {
			return err
		}
		page.byID[id].RepostCount, page.byID[id].MyRepostID = count, mine
	}
	return rows.Err()
}

func (s *server) attachPageComments(ctx context.Context, page feedPageIndex, viewer int64, preview bool) error {
	if len(page.ids) == 0 {
		return nil
	}
	var countsByIndex []int
	if preview {
		countsByIndex = make([]int, len(page.ids))
	}
	for i, id := range page.ids {
		p := page.byID[id]
		p.Comments = []comment{}
		if preview {
			p.CommentCount = &countsByIndex[i]
		}
	}
	if !preview {
		rows, err := s.db.Query(ctx, `SELECT c.post_id,c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
 EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
 (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id)
 FROM comments c JOIN users u ON u.id=c.user_id
 WHERE c.post_id=ANY($1::bigint[]) AND `+visibleCommentViewerSQL+` ORDER BY c.post_id,c.id`, page.ids, viewer)
		if err != nil {
			return nil // Matches the legacy full-comment loader's empty fallback.
		}
		defer rows.Close()
		for rows.Next() {
			var id int64
			var c comment
			if rows.Scan(&id, &c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes) == nil {
				for i := range c.Attachments {
					mediax.SignAttachment(s.storage, &c.Attachments[i])
				}
				p := page.byID[id]
				p.Comments = append(p.Comments, c)
			}
		}
		return nil
	}
	rows, err := s.db.Query(ctx, `WITH visible AS MATERIALIZED (
 SELECT c.post_id,c.id,c.parent_id,c.user_id,c.created_at FROM comments c WHERE c.post_id=ANY($1::bigint[]) AND `+previewVisibleCommentViewerSQL+`
 ), counts AS MATERIALIZED (
 SELECT post_id,COUNT(*) AS total FROM visible GROUP BY post_id
 ), friends AS MATERIALIZED (
 SELECT a.user_id AS id FROM (SELECT DISTINCT user_id FROM visible WHERE user_id<>$2) a
 JOIN friend_connections f ON f.user_low=LEAST(a.user_id,$2) AND f.user_high=GREATEST(a.user_id,$2) AND f.status='accepted'
 ), ranked AS (
 SELECT v.*,CASE WHEN v.user_id=$2 THEN 1 WHEN v.user_id IN (SELECT id FROM friends) THEN 0 ELSE 2 END AS category
 FROM visible v WHERE v.parent_id IS NULL OR v.parent_id NOT IN (SELECT id FROM visible)
 ), selected AS (
 SELECT DISTINCT ON (post_id,category) post_id,id FROM ranked ORDER BY post_id,category,created_at DESC,id DESC
 ), direct_counts AS MATERIALIZED (
 SELECT v.post_id,v.parent_id,COUNT(*) AS replies FROM visible v JOIN selected x ON x.id=v.parent_id
 GROUP BY v.post_id,v.parent_id
 ) SELECT c.post_id,c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
 reaction.liked,reaction.likes,
 COALESCE(dc.replies,0),COUNT(*) OVER(PARTITION BY c.post_id),counts.total
 FROM selected x JOIN counts ON counts.post_id=x.post_id JOIN comments c ON c.id=x.id JOIN users u ON u.id=c.user_id
 JOIN LATERAL (SELECT COALESCE(BOOL_OR(l.user_id=$2),FALSE) AS liked,COUNT(*) AS likes FROM comment_likes l WHERE l.comment_id=c.id) reaction ON TRUE
 LEFT JOIN direct_counts dc ON dc.post_id=c.post_id AND dc.parent_id=c.id ORDER BY c.post_id,c.id`, page.ids, viewer)
	if err != nil {
		return err
	}
	defer rows.Close()
	var id int64
	var previewCount, total int
	for rows.Next() {
		var c comment
		var replies int
		if err := rows.Scan(&id, &c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes, &replies, &previewCount, &total); err != nil {
			return err
		}
		for i := range c.Attachments {
			mediax.SignAttachment(s.storage, &c.Attachments[i])
		}
		c.ReplyCount, c.ThreadReplyCount = &replies, &replies
		p := page.byID[id]
		*p.CommentCount = total
		if len(p.Comments) == 0 {
			p.Comments = make([]comment, 0, min(previewCount, 3))
		}
		p.Comments = append(p.Comments, c)
	}
	return rows.Err()
}

func (s *server) attachPageAttachments(ctx context.Context, posts []*post, ids []int64) {
	if len(posts) == 0 {
		return
	}
	allIDs := ids
	for _, p := range posts {
		p.Attachments = []mediax.Attachment{}
		if p.OriginalPost != nil {
			p.OriginalPost.Attachments = []mediax.Attachment{}
			allIDs = append(allIDs, p.OriginalPost.ID)
		}
	}
	rows, err := s.db.Query(ctx, `SELECT post_id,id,storage_ref,original_name,content_type,size_bytes,kind FROM post_attachments
 WHERE post_id=ANY($1::bigint[]) ORDER BY post_id,position,id`, allIDs)
	if err != nil {
		return
	}
	defer rows.Close()
	attachments := make(map[int64][]mediax.Attachment)
	for rows.Next() {
		var id int64
		var a mediax.Attachment
		if rows.Scan(&id, &a.ID, &a.StorageRef, &a.Name, &a.ContentType, &a.SizeBytes, &a.Kind) == nil {
			mediax.SignAttachment(s.storage, &a)
			attachments[id] = append(attachments[id], a)
		}
	}
	for _, p := range posts {
		if a, ok := attachments[p.ID]; ok {
			p.Attachments = a
		}
		if p.OriginalPost != nil {
			if a, ok := attachments[p.OriginalPost.ID]; ok {
				p.OriginalPost.Attachments = a
			}
		}
	}
}

func (s *server) attachPageThreadParts(ctx context.Context, page feedPageIndex) error {
	if len(page.ids) == 0 {
		return nil
	}
	rows, err := s.db.Query(ctx, `SELECT post_id,id,position,content,created_at FROM post_thread_parts
 WHERE post_id=ANY($1::bigint[]) ORDER BY post_id,position`, page.ids)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id int64
		var part threadPart
		if err := rows.Scan(&id, &part.ID, &part.Position, &part.Content, &part.CreatedAt); err != nil {
			return err
		}
		p := page.byID[id]
		p.ThreadParts = append(p.ThreadParts, part)
	}
	return rows.Err()
}
