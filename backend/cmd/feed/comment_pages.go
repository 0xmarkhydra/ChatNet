package main

import (
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
)

const visibleCommentViewerSQL = `c.moderation_removed_at IS NULL AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=$2 AND b.blocked_id=c.user_id) OR (b.blocked_id=$2 AND b.blocker_id=c.user_id))`

const visibleCommentSQL = `c.post_id=$1 AND ` + visibleCommentViewerSQL

type commentPage struct {
	Items      []comment `json:"items"`
	TotalCount int       `json:"totalCount"`
	RootCount  int       `json:"rootCount"`
	NextCursor string    `json:"nextCursor,omitempty"`
	HasMore    bool      `json:"hasMore"`
	Focused    *comment  `json:"focused,omitempty"`
}

// Root cursors contain creation time and ID; reply cursors use ID so parents load first.
// Visible children of a blocked parent start a new thread, matching legacy rendering.
func (s *server) listCommentPage(w http.ResponseWriter, r *http.Request) {
	postID, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	q := r.URL.Query()
	limit := 10
	if v := q.Get("limit"); v != "" {
		n, err := strconv.Atoi(v)
		if err != nil || n < 1 || n > 50 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	sort := q.Get("sort")
	if sort == "" {
		sort = "newest"
	}
	if sort != "newest" && sort != "oldest" && sort != "engagement" {
		httpx.Error(w, 400, "invalid sort")
		return
	}
	var cursor, root, focus int64
	for _, field := range []struct {
		name  string
		value *int64
	}{{"root", &root}, {"focus", &focus}} {
		if v := q.Get(field.name); v != "" {
			n, err := strconv.ParseInt(v, 10, 64)
			if err != nil || n < 1 {
				httpx.Error(w, 400, "invalid "+field.name)
				return
			}
			*field.value = n
		}
	}
	var cursorTime time.Time
	var cursorScore int64
	engagement := root == 0 && sort == "engagement"
	if v := q.Get("cursor"); v != "" {
		idPart := v
		if root == 0 {
			if engagement {
				score, rest, ok := strings.Cut(v, ".")
				n, err := strconv.ParseInt(score, 10, 64)
				if !ok || err != nil || n < 0 {
					httpx.Error(w, 400, "invalid cursor")
					return
				}
				cursorScore, v = n, rest
			}
			micros, id, ok := strings.Cut(v, ".")
			stamp, err := strconv.ParseInt(micros, 10, 64)
			if !ok || err != nil {
				httpx.Error(w, 400, "invalid cursor")
				return
			}
			cursorTime = time.UnixMicro(stamp).UTC()
			idPart = id
		}
		n, err := strconv.ParseInt(idPart, 10, 64)
		if err != nil || n < 1 {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		cursor = n
	}
	if !s.canReadPost(r.Context(), postID, claims.UserID) {
		httpx.Error(w, 404, "post not found")
		return
	}
	// Only IDs and parent links are traversed. Content, author and reactions are
	// fetched for the bounded result rows. Replies always load parent-first.
	const treeSQL = `WITH RECURSIVE visible AS MATERIALIZED (
	 SELECT c.id,c.parent_id,c.created_at FROM comments c JOIN posts p ON p.id=c.post_id
	 WHERE ` + visibleCommentSQL + ` AND ` + feedAccessSQL + `
	), tree AS (
	 SELECT v.id,v.id AS root,v.created_at FROM visible v WHERE v.parent_id IS NULL OR NOT EXISTS(SELECT 1 FROM visible p WHERE p.id=v.parent_id)
	 UNION ALL
	 SELECT v.id,t.root,v.created_at FROM tree t JOIN visible v ON v.parent_id=t.id
	)`
	page := commentPage{Items: []comment{}}
	if err := s.db.QueryRow(r.Context(), `WITH visible AS MATERIALIZED (SELECT c.id,c.parent_id FROM comments c JOIN posts p ON p.id=c.post_id WHERE `+visibleCommentSQL+` AND `+feedAccessSQL+`) SELECT COUNT(*), COUNT(*) FILTER (WHERE v.parent_id IS NULL OR NOT EXISTS(SELECT 1 FROM visible parent WHERE parent.id=v.parent_id)) FROM visible v`, postID, claims.UserID).Scan(&page.TotalCount, &page.RootCount); err != nil {
		httpx.Error(w, 500, "cannot count comments")
		return
	}
	desc := root == 0 && sort != "oldest"
	rows, err := s.db.Query(r.Context(), treeSQL+`,
	 scored AS (
	  SELECT t.*, CASE WHEN $9::boolean THEN (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=t.id) + (SELECT COUNT(*) FROM tree child WHERE child.root=t.id AND child.id<>t.id) ELSE 0 END AS score
	  FROM tree t WHERE ($3::bigint=0 AND t.id=t.root) OR ($3<>0 AND t.root=$3 AND t.id<>t.root)
	 ), selected AS (
	  SELECT t.id,t.root,t.score FROM scored t
	  WHERE ($4::bigint=0 OR ($3<>0 AND t.id>$4)
	       OR ($3=0 AND $9 AND (t.score,t.created_at,t.id)<($10::bigint,$8::timestamptz,$4))
	       OR ($3=0 AND NOT $9 AND $5::boolean AND (t.created_at,t.id)<($8::timestamptz,$4))
	       OR ($3=0 AND NOT $9 AND NOT $5 AND (t.created_at,t.id)>($8::timestamptz,$4)))
	  ORDER BY t.score DESC, CASE WHEN $3=0 AND $5 THEN t.created_at END DESC,
	           CASE WHEN $3=0 AND NOT $5 THEN t.created_at END ASC,
	           CASE WHEN $5 THEN t.id END DESC, t.id ASC LIMIT $6
	 ), chosen AS (
	  SELECT id,root,score,false AS focused FROM selected
	  UNION ALL
	  SELECT id,root,score,true FROM scored WHERE $3=0 AND $7::bigint<>0 AND id=root AND id=$7
	 )
	 SELECT c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
	  EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
	  (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id),
	  (SELECT COUNT(*) FROM tree t WHERE t.root=c.id AND t.id<>c.id),
	  (SELECT COUNT(*) FROM visible v WHERE v.parent_id=c.id), x.focused
	 FROM chosen x JOIN comments c ON c.id=x.id JOIN users u ON u.id=c.user_id
	 ORDER BY x.focused, x.score DESC, CASE WHEN $3=0 AND $5 THEN c.created_at END DESC, CASE WHEN $3=0 AND NOT $5 THEN c.created_at END ASC, CASE WHEN $5 THEN c.id END DESC, c.id ASC`, postID, claims.UserID, root, cursor, desc, limit+1, focus, cursorTime, engagement, cursorScore)
	if err != nil {
		httpx.Error(w, 500, "cannot load comments")
		return
	}
	defer rows.Close()
	for rows.Next() {
		var c comment
		var focused bool
		var threadCount, replyCount int
		if err := rows.Scan(&c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes, &threadCount, &replyCount, &focused); err != nil {
			httpx.Error(w, 500, "cannot load comments")
			return
		}
		for i := range c.Attachments {
			mediax.SignAttachment(s.storage, &c.Attachments[i])
		}
		c.ThreadReplyCount = &threadCount
		c.ReplyCount = &replyCount
		if focused {
			page.Focused = &c
		} else {
			page.Items = append(page.Items, c)
		}
	}
	if rows.Err() != nil {
		httpx.Error(w, 500, "cannot load comments")
		return
	}
	finishCommentPage(&page, limit, root, engagement)
	httpx.JSON(w, 200, page)
}

func finishCommentPage(page *commentPage, limit int, root int64, engagement bool) {
	if len(page.Items) > limit {
		page.Items = page.Items[:limit]
		page.HasMore = true
		last := page.Items[limit-1]
		page.NextCursor = strconv.FormatInt(last.ID, 10)
		if root == 0 {
			page.NextCursor = strconv.FormatInt(last.CreatedAt.UnixMicro(), 10) + "." + page.NextCursor
			if engagement {
				page.NextCursor = strconv.Itoa(last.Likes+*last.ThreadReplyCount) + "." + page.NextCursor
			}
		}
	}
}

// Preview data is bounded independently of the total visible comment count.
// Return the newest root in each category (friend, self, other), preserving
// the feed's existing friend-first choice without transferring entire threads.
func (s *server) attachCommentPreview(r *http.Request, p *post, uid int64) error {
	var count int
	if err := s.db.QueryRow(r.Context(), `SELECT COUNT(*) FROM comments c WHERE `+visibleCommentSQL, p.ID, uid).Scan(&count); err != nil {
		return err
	}
	p.CommentCount = &count
	p.Comments = []comment{}
	if count == 0 {
		return nil
	}
	rows, err := s.db.Query(r.Context(), `WITH visible AS MATERIALIZED (
  SELECT c.id,c.parent_id,c.user_id,c.created_at FROM comments c WHERE `+visibleCommentSQL+`
 ), ranked AS (
  SELECT v.*, CASE WHEN v.user_id=$2 THEN 1 WHEN EXISTS(SELECT 1 FROM friend_connections f WHERE f.user_low=LEAST(v.user_id,$2) AND f.user_high=GREATEST(v.user_id,$2) AND f.status='accepted') THEN 0 ELSE 2 END AS category
  FROM visible v WHERE v.parent_id IS NULL OR NOT EXISTS(SELECT 1 FROM visible parent WHERE parent.id=v.parent_id)
 ), selected AS (
  SELECT DISTINCT ON (category) id FROM ranked ORDER BY category,created_at DESC,id DESC
 ) SELECT c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
 EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
 (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id),
 (SELECT COUNT(*) FROM visible v WHERE v.parent_id=c.id)
 FROM selected x JOIN comments c ON c.id=x.id JOIN users u ON u.id=c.user_id ORDER BY c.id`, p.ID, uid)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var c comment
		var replies int
		if err := rows.Scan(&c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes, &replies); err != nil {
			return err
		}
		for i := range c.Attachments {
			mediax.SignAttachment(s.storage, &c.Attachments[i])
		}
		c.ReplyCount = &replies
		c.ThreadReplyCount = &replies
		p.Comments = append(p.Comments, c)
	}
	return rows.Err()
}
