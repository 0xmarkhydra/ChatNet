package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

// maxThreadParts bounds a self-thread: the root post plus nine continuations.
const maxThreadParts = 10

// threadPart is one text continuation ("2/2") of a post written by the same
// author. Parts carry no reactions or comments of their own; the root post
// holds the conversation, as in the Threads design (TH-02).
type threadPart struct {
	ID        int64     `json:"id"`
	Position  int       `json:"position"`
	Content   string    `json:"content"`
	CreatedAt time.Time `json:"createdAt"`
}

// attachThreadParts loads the continuations of a post the viewer can already
// see. It never widens access: callers pass only posts they loaded through
// the feed access checks.
func (s *server) attachThreadParts(ctx context.Context, p *post) error {
	rows, err := s.db.Query(ctx, `SELECT id,position,content,created_at
 FROM post_thread_parts WHERE post_id=$1 ORDER BY position`, p.ID)
	if err != nil {
		return err
	}
	defer rows.Close()
	parts := []threadPart{}
	for rows.Next() {
		var part threadPart
		if err := rows.Scan(&part.ID, &part.Position, &part.Content, &part.CreatedAt); err != nil {
			return err
		}
		parts = append(parts, part)
	}
	if err := rows.Err(); err != nil {
		return err
	}
	if len(parts) > 0 {
		p.ThreadParts = parts
	}
	return nil
}

func validThreadPart(position int, content string) bool {
	return position >= 2 && position <= maxThreadParts && content != "" &&
		utf8.RuneCountInString(content) <= 5000 && !strings.ContainsRune(content, 0)
}

// addThreadPart appends the next continuation to the caller's own post.
// The client names the position it expects, so a retried request that was
// already stored returns 200 instead of adding a duplicate part.
func (s *server) addThreadPart(w http.ResponseWriter, r *http.Request) {
	postID, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	var input struct {
		Position int
		Content  string
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 24*1024))
	d.DisallowUnknownFields()
	if d.Decode(&input) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return
	}
	input.Content = strings.TrimSpace(input.Content)
	if !validThreadPart(input.Position, input.Content) {
		httpx.Error(w, 400, "invalid thread part")
		return
	}
	if !s.allowFeedWrite(w, r, "thread-part", 60, time.Minute) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 500, "cannot add thread part")
		return
	}
	defer tx.Rollback(ctx)
	// Only the author's own original posts take continuations; reposts and
	// other people's posts read as not found.
	var locked int64
	err = tx.QueryRow(ctx, `SELECT p.id FROM posts p
 WHERE p.id=$1 AND p.user_id=$2 AND p.repost_of IS NULL FOR UPDATE OF p`, postID, claims.UserID).Scan(&locked)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "post not found")
		return
	}
	if err != nil {
		httpx.Error(w, 500, "cannot check post")
		return
	}
	var last int
	var existing string
	if err := tx.QueryRow(ctx, `SELECT COALESCE(MAX(position),1),
 COALESCE((SELECT content FROM post_thread_parts WHERE post_id=$1 AND position=$2),'')
 FROM post_thread_parts WHERE post_id=$1`, postID, input.Position).Scan(&last, &existing); err != nil {
		httpx.Error(w, 500, "cannot read thread")
		return
	}
	status := http.StatusCreated
	switch {
	case input.Position <= last && existing == input.Content:
		status = http.StatusOK
	case input.Position != last+1:
		httpx.Error(w, http.StatusConflict, "thread position out of order")
		return
	default:
		if _, err := tx.Exec(ctx, `INSERT INTO post_thread_parts(post_id,position,content) VALUES($1,$2,$3)`,
			postID, input.Position, input.Content); err != nil {
			httpx.Error(w, 500, "cannot add thread part")
			return
		}
	}
	if err := tx.Commit(ctx); err != nil {
		httpx.Error(w, 500, "cannot save thread part")
		return
	}
	s.respondPost(w, r, postID, claims.UserID, status)
}
