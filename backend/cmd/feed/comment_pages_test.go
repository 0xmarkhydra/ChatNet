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
	insert(blocked, nil)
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
	if _, err = db.Exec(ctx, "UPDATE posts SET visibility='private' WHERE id=$1", postID); err != nil {
		t.Fatal(err)
	}
	get("", 404)
}
