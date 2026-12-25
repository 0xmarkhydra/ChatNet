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
	// Hash membership in the non-null block and visible-ID sets instead of
	// repeating pair lookups for every comment, including on generic plans.
	const pageVisibilitySQL = `c.post_id=$1 AND ` + previewVisibleCommentViewerSQL
	const treeSQL = `WITH RECURSIVE visible AS MATERIALIZED (
	 SELECT c.id,c.parent_id,c.created_at FROM comments c JOIN posts p ON p.id=c.post_id
	 WHERE ` + pageVisibilitySQL + ` AND ` + feedAccessSQL + `
	), tree AS (
	 SELECT v.id,v.id AS root,v.created_at FROM visible v WHERE v.parent_id IS NULL OR v.parent_id NOT IN (SELECT id FROM visible)
	 UNION ALL
	 SELECT v.id,t.root,v.created_at FROM tree t JOIN visible v ON v.parent_id=t.id
	)`
	page := commentPage{Items: []comment{}}
	if err := s.db.QueryRow(r.Context(), `WITH visible AS MATERIALIZED (SELECT c.id,c.parent_id FROM comments c JOIN posts p ON p.id=c.post_id WHERE `+pageVisibilitySQL+` AND `+feedAccessSQL+`) SELECT COUNT(*), COUNT(*) FILTER (WHERE v.parent_id IS NULL OR v.parent_id NOT IN (SELECT id FROM visible)) FROM visible v`, postID, claims.UserID).Scan(&page.TotalCount, &page.RootCount); err != nil {
		httpx.Error(w, 500, "cannot count comments")
		return
	}
	if root == 0 && page.RootCount > 0 {
		page.Items = make([]comment, 0, min(page.RootCount, limit+1))
	}
	desc := root == 0 && sort != "oldest"
	rows, err := s.db.Query(r.Context(), treeSQL+`,
	 root_counts AS MATERIALIZED (
	  SELECT root,COUNT(*)-1 AS replies FROM tree WHERE $3::bigint=0 GROUP BY root
	 ), scored AS (
	  SELECT t.*, CASE WHEN $9::boolean THEN (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=t.id) + COALESCE(rc.replies,0) ELSE 0 END AS score
	  FROM tree t LEFT JOIN root_counts rc ON rc.root=t.id WHERE ($3::bigint=0 AND t.id=t.root) OR ($3<>0 AND t.root=$3 AND t.id<>t.root)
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
	 ), direct_counts AS MATERIALIZED (
	  SELECT v.parent_id,COUNT(*) AS replies FROM visible v
	  JOIN (SELECT DISTINCT id FROM chosen) x ON x.id=v.parent_id GROUP BY v.parent_id
	 )
	 SELECT c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
	  EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
	  (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id),
	  COALESCE(rc.replies,0),
	  COALESCE(dc.replies,0), x.focused
	 FROM chosen x JOIN comments c ON c.id=x.id JOIN users u ON u.id=c.user_id
	 LEFT JOIN root_counts rc ON rc.root=c.id LEFT JOIN direct_counts dc ON dc.parent_id=c.id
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

// Both user_blocks endpoints and comment authors are non-null.
const previewVisibleCommentViewerSQL = `c.moderation_removed_at IS NULL AND c.user_id NOT IN (
 SELECT blocked_id FROM user_blocks WHERE blocker_id=$2
 UNION ALL SELECT blocker_id FROM user_blocks WHERE blocked_id=$2)`

// Preview data is bounded independently of the total visible comment count.
// Return the newest root in each category (friend, self, other), preserving
// the feed's existing friend-first choice without transferring entire threads.
func (s *server) attachCommentPreview(r *http.Request, p *post, uid int64) error {
	var count int
	p.CommentCount = &count
	p.Comments = []comment{}
	rows, err := s.db.Query(r.Context(), `WITH visible AS MATERIALIZED (
  SELECT c.id,c.parent_id,c.user_id,c.created_at FROM comments c WHERE c.post_id=$1 AND `+previewVisibleCommentViewerSQL+`
 ), counts AS MATERIALIZED (
  SELECT COUNT(*) AS total FROM visible
 ), friends AS MATERIALIZED (
  SELECT a.user_id AS id FROM (SELECT DISTINCT user_id FROM visible WHERE user_id<>$2) a
  JOIN friend_connections f ON f.user_low=LEAST(a.user_id,$2) AND f.user_high=GREATEST(a.user_id,$2) AND f.status='accepted'
 ), ranked AS (
  SELECT v.*, CASE WHEN v.user_id=$2 THEN 1 WHEN v.user_id IN (SELECT id FROM friends) THEN 0 ELSE 2 END AS category
  FROM visible v WHERE v.parent_id IS NULL OR v.parent_id NOT IN (SELECT id FROM visible)
 ), selected AS (
  SELECT DISTINCT ON (category) id FROM ranked ORDER BY category,created_at DESC,id DESC
 ), direct_counts AS MATERIALIZED (
  SELECT v.parent_id,COUNT(*) AS replies FROM visible v JOIN selected x ON x.id=v.parent_id GROUP BY v.parent_id
 ) SELECT c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
 reaction.liked,reaction.likes,
 COALESCE(dc.replies,0),counts.total
 FROM selected x CROSS JOIN counts JOIN comments c ON c.id=x.id JOIN users u ON u.id=c.user_id
 JOIN LATERAL (SELECT COALESCE(BOOL_OR(l.user_id=$2),FALSE) AS liked,COUNT(*) AS likes FROM comment_likes l WHERE l.comment_id=c.id) reaction ON TRUE
 LEFT JOIN direct_counts dc ON dc.parent_id=c.id ORDER BY c.id`, p.ID, uid)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var c comment
		var replies int
		if err := rows.Scan(&c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes, &replies, &count); err != nil {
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
