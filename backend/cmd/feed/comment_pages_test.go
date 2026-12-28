package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestCommentPageInvalidParameters(t *testing.T) {
	s := &server{}
	for _, query := range []string{"limit=0", "limit=51", "sort=wrong", "cursor=-1", "root=0", "focus=abc", "sort=engagement&cursor=1000.42", "sort=engagement&cursor=-1.1000.42"} {
		req := httptest.NewRequest("GET", "/api/posts/1/comments?"+query, nil)
		req.SetPathValue("id", "1")
		rec := httptest.NewRecorder()
		s.listCommentPage(rec, req)
		if rec.Code != 400 {
			t.Errorf("%s: got %d", query, rec.Code)
		}
	}
}

func TestCommentPageFinalize(t *testing.T) {
	stamp := time.UnixMicro(1234567).UTC()
	threadReplies := 3
	items := []comment{
		{ID: 21, CreatedAt: stamp, Content: "first"},
		{ID: 18, CreatedAt: stamp, Content: "boundary", Likes: 5, ThreadReplyCount: &threadReplies},
		{ID: 11, CreatedAt: stamp, Content: "lookahead"},
	}
	focused := comment{ID: 99, Content: "focused"}
	for _, tt := range []struct {
		name       string
		items      []comment
		root       int64
		engagement bool
		wantCount  int
		wantCursor string
	}{
		{name: "empty", items: items[:0]},
		{name: "short", items: items[:1], wantCount: 1},
		{name: "exact limit", items: items[:2], wantCount: 2},
		{name: "root with timestamp tie", items: items, wantCount: 2, wantCursor: "1234567.18"},
		{name: "reply", items: items, root: 40, wantCount: 2, wantCursor: "18"},
		{name: "engagement", items: items, engagement: true, wantCount: 2, wantCursor: "8.1234567.18"},
	} {
		t.Run(tt.name, func(t *testing.T) {
			page := commentPage{Items: tt.items, TotalCount: 10, RootCount: 4, Focused: &focused}
			finishCommentPage(&page, 2, tt.root, tt.engagement)
			if page.Items == nil || len(page.Items) != tt.wantCount || page.HasMore != (tt.wantCursor != "") || page.NextCursor != tt.wantCursor {
				t.Fatalf("items=%d, hasMore=%t, cursor=%q; want non-nil items=%d, hasMore=%t, cursor=%q",
					len(page.Items), page.HasMore, page.NextCursor, tt.wantCount, tt.wantCursor != "", tt.wantCursor)
			}
			for i, item := range page.Items {
				if item.ID != items[i].ID || item.Content != items[i].Content {
					t.Errorf("item %d = (ID %d, %q), want (ID %d, %q)", i, item.ID, item.Content, items[i].ID, items[i].Content)
				}
			}
			if page.TotalCount != 10 || page.RootCount != 4 || page.Focused != &focused || page.Focused.ID != 99 {
				t.Errorf("counts or focus changed: total=%d, roots=%d, focus=%+v", page.TotalCount, page.RootCount, page.Focused)
			}
		})
	}
}

func TestCommentPagesIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	const secret = "test-comment-pages"
	var owner, viewer, blocked, postID int64
	for i, id := range []*int64{&owner, &viewer, &blocked} {
		name := fmt.Sprintf("comment_page_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(id); err != nil {
			t.Fatal(err)
		}
		uid := *id
		defer func() {
			if _, err := db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", uid); err != nil {
				t.Errorf("cleanup: %v", err)
			}
		}()
	}
	token, err := authx.Sign(secret, viewer, "viewer", "viewer")
	if err != nil {
		t.Fatal(err)
	}
	if err = db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES($1,'post','public') RETURNING id`, owner).Scan(&postID); err != nil {
		t.Fatal(err)
	}
	insert := func(user int64, parent *int64) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO comments(post_id,user_id,content,parent_id) VALUES($1,$2,'comment',$3) RETURNING id`, postID, user, parent).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	roots := make([]int64, 100)
	for i := range roots {
		roots[i] = insert(owner, nil)
	}
	parent := roots[0]
	for i := 0; i < 15; i++ {
		parent = insert(owner, &parent)
	}
	blockedRoot := insert(blocked, nil)
	if _, err = db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, viewer, blocked); err != nil {
		t.Fatal(err)
	}
	get := func(query string, status int) commentPage {
		t.Helper()
		req := httptest.NewRequest("GET", fmt.Sprintf("/api/posts/%d/comments?%s", postID, query), nil)
		req.SetPathValue("id", fmt.Sprint(postID))
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		authx.Middleware(secret, http.HandlerFunc(s.listCommentPage)).ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("status %d expected %d: %s", rec.Code, status, rec.Body.String())
		}
		var page commentPage
		if status == 200 {
			if err := json.Unmarshal(rec.Body.Bytes(), &page); err != nil {
				t.Fatal(err)
			}
		}
		return page
	}
	first := get("limit=10&sort=newest", 200)
	if len(first.Items) != 10 || first.TotalCount != 115 || !first.HasMore || first.Items[0].ID != roots[99] {
		t.Fatalf("first page: %+v", first)
	}
	second := get("limit=10&sort=newest&cursor="+first.NextCursor, 200)
	if len(second.Items) != 10 || second.Items[0].ID != roots[89] {
		t.Fatalf("second page: %+v", second)
	}
	oldest := get("limit=10&sort=oldest", 200)
	if oldest.Items[0].ID != roots[0] || oldest.Items[0].ThreadReplyCount == nil || *oldest.Items[0].ThreadReplyCount != 15 {
		t.Fatalf("oldest: %+v", oldest)
	}
	if _, err = db.Exec(ctx, "INSERT INTO comment_likes(comment_id,user_id) VALUES($1,$2)", roots[1], viewer); err != nil {
		t.Fatal(err)
	}
	popular := get("sort=engagement&limit=10", 200)
	if len(popular.Items) != 10 || popular.Items[0].ID != roots[0] || popular.Items[1].ID != roots[1] || !popular.HasMore {
		t.Fatalf("engagement: %+v", popular)
	}
	popularNext := get("sort=engagement&limit=10&cursor="+popular.NextCursor, 200)
	if len(popularNext.Items) != 10 || popularNext.Items[0].ID != roots[91] {
		t.Fatalf("engagement next: %+v", popularNext)
	}
	replies := get(fmt.Sprintf("root=%d&limit=10", roots[0]), 200)
	if len(replies.Items) != 10 || !replies.HasMore {
		t.Fatalf("replies: %+v", replies)
	}
	more := get(fmt.Sprintf("root=%d&limit=10&cursor=%s", roots[0], replies.NextCursor), 200)
	if len(more.Items) != 5 || more.HasMore {
		t.Fatalf("more replies: %+v", more)
	}
	focus := get(fmt.Sprintf("focus=%d", roots[0]), 200)
	if focus.Focused == nil || focus.Focused.ID != roots[0] {
		t.Fatalf("focus: %+v", focus)
	}
	// The detail endpoint must use the same visibility rules for full,
	// count-only, and preview modes; a blocked or removed comment cannot
	// become a count or preview side channel.
	selfRoot := insert(viewer, nil)
	if _, err = db.Exec(ctx, "UPDATE comments SET moderation_removed_at=NOW() WHERE id=$1", roots[99]); err != nil {
		t.Fatal(err)
	}
	if _, err = db.Exec(ctx, "INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", owner, viewer); err != nil {
		t.Fatal(err)
	}
	detail := func(mode string, status int) post {
		t.Helper()
		req := httptest.NewRequest("GET", fmt.Sprintf("/api/posts/%d?comments=%s", postID, mode), nil)
		req.SetPathValue("id", fmt.Sprint(postID))
		req.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		authx.Middleware(secret, http.HandlerFunc(s.detailPost)).ServeHTTP(w, req)
		if w.Code != status {
			t.Fatalf("detail mode %s status %d want %d", mode, w.Code, status)
		}
		var result post
		if status == 200 {
			if e := json.Unmarshal(w.Body.Bytes(), &result); e != nil || result.ID != postID || result.Comments == nil {
				t.Fatal("invalid post detail", e)
			}
		}
		return result
	}
	checkDetail := func(visibleBlocked bool) {
		t.Helper()
		want := 115
		previewIDs := map[int64]bool{roots[98]: true, selfRoot: true}
		if visibleBlocked {
			want++
			previewIDs[blockedRoot] = true
		}
		countOnly := detail("none", 200)
		if len(countOnly.Comments) != 0 || countOnly.CommentCount == nil || *countOnly.CommentCount != want {
			t.Fatal("wrong count-only visible total")
		}
		preview := detail("preview", 200)
		if preview.CommentCount == nil || *preview.CommentCount != want || len(preview.Comments) != len(previewIDs) {
			t.Fatal("wrong preview visible total or size")
		}
		for _, c := range preview.Comments {
			if !previewIDs[c.ID] {
				t.Fatal("wrong or duplicate preview root")
			}
			delete(previewIDs, c.ID)
		}
		full := detail("", 200)
		seen := map[int64]bool{}
		for _, c := range full.Comments {
			if seen[c.ID] || c.ID == roots[99] || !visibleBlocked && c.ID == blockedRoot {
				t.Fatal("hidden or duplicate detail comment")
			}
			seen[c.ID] = true
		}
		if len(seen) != want || !seen[selfRoot] || seen[blockedRoot] != visibleBlocked || get("limit=10", 200).TotalCount != want {
			t.Fatal("comment detail and page visibility differ")
		}
	}
	checkDetail(false)
	if _, err = db.Exec(ctx, "DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", viewer, blocked); err != nil {
		t.Fatal(err)
	}
	checkDetail(true)
	if _, err = db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", blocked, viewer); err != nil {
		t.Fatal(err)
	}
	checkDetail(false)
	if _, err = db.Exec(ctx, "UPDATE posts SET visibility='private' WHERE id=$1", postID); err != nil {
		t.Fatal(err)
	}
	get("", 404)
	for _, mode := range []string{"", "none", "preview"} {
		detail(mode, 404)
	}
}
