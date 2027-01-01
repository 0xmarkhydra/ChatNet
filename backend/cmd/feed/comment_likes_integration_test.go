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

func TestCommentLikesIntegration(t *testing.T) {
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
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	const secret = "test-comment-likes"
	s := &server{db: db, jwtSecret: secret}
	ids := [3]int64{}
	tokens := [3]string{}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 10*time.Second)
		defer stop()
		for _, id := range ids {
			if id != 0 {
				if _, err := db.Exec(cleanup, "DELETE FROM users WHERE id=$1", id); err != nil {
					t.Errorf("cleanup user: %v", err)
				}
			}
		}
	}()
	for i := range ids {
		name := fmt.Sprintf("comment_like_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
			VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		tokens[i], err = authx.Sign(secret, ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var postID, commentID int64
	if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility)
		VALUES($1,'post','public') RETURNING id`, ids[0]).Scan(&postID); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, `INSERT INTO comments(post_id,user_id,content)
		VALUES($1,$2,'comment') RETURNING id`, postID, ids[2]).Scan(&commentID); err != nil {
		t.Fatal(err)
	}
	request := func(actor int, method string, target int64, want int) post {
		t.Helper()
		req := httptest.NewRequest(method, "/api/posts/test", nil)
		req.SetPathValue("id", fmt.Sprint(target))
		req.SetPathValue("commentId", fmt.Sprint(commentID))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		rec := httptest.NewRecorder()
		handler := s.changeCommentLike
		if method == http.MethodGet {
			handler = s.detailPost
		}
		authx.Middleware(secret, http.HandlerFunc(handler)).ServeHTTP(rec, req)
		if rec.Code != want {
			t.Fatalf("%s actor %d: status=%d want=%d body=%s", method, actor, rec.Code, want, rec.Body.String())
		}
		var result post
		if want == http.StatusOK {
			if err := json.Unmarshal(rec.Body.Bytes(), &result); err != nil {
				t.Fatal(err)
			}
		}
		return result
	}
	assertLiked := func(p post, want bool, count int) {
		t.Helper()
		if len(p.Comments) != 1 || p.Comments[0].ID != commentID || p.Comments[0].Liked != want || p.Comments[0].Likes != count {
			t.Fatalf("expected liked=%t count=%d for comment: %+v", want, count, p.Comments)
		}
	}

	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	readState := func(withVersion bool) string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'post',(SELECT CASE WHEN $3 THEN to_jsonb(p) ELSE to_jsonb(p)-'version' END FROM posts p WHERE id=$1),
 'comment',(SELECT CASE WHEN $3 THEN to_jsonb(c) ELSE to_jsonb(c)-'version' END FROM comments c WHERE id=$2),
 'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY user_id),'[]') FROM comment_likes l WHERE comment_id=$2),
 'activity',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY id),'[]') FROM activity_notifications a WHERE post_id=$1))::text`, postID, commentID, withVersion).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	snapshot := func() string { return readState(true) }
	versions := func() (int64, int64) {
		t.Helper()
		var postVersion, commentVersion int64
		if err := db.QueryRow(ctx, "SELECT (SELECT version FROM posts WHERE id=$1),(SELECT version FROM comments WHERE id=$2)", postID, commentID).Scan(&postVersion, &commentVersion); err != nil {
			t.Fatal(err)
		}
		return postVersion, commentVersion
	}
	withCommitFault := func(change, row string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("comment_like_commit_%d", commentID)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture comment like commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON comment_likes DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.comment_id=%d AND %s.user_id=%d) EXECUTE FUNCTION %s()", name, change, row, commentID, row, ids[1], name))
		defer exec("DROP TRIGGER " + name + " ON comment_likes")
		attempt()
	}
	before := snapshot()
	withCommitFault("INSERT", "NEW", func() {
		request(1, http.MethodPut, postID, 500)
		if snapshot() != before {
			t.Fatal("failed like changed durable rows")
		}
		assertLiked(request(1, http.MethodGet, postID, 200), false, 0)
		assertLiked(request(0, http.MethodGet, postID, 200), false, 0)
	})
	assertLiked(request(1, http.MethodPut, postID, 200), true, 1)
	assertLiked(request(1, http.MethodPut, postID, 200), true, 1)
	assertLiked(request(1, http.MethodGet, postID, 200), true, 1)
	assertLiked(request(0, http.MethodGet, postID, 200), false, 1)
	assertLiked(request(0, http.MethodPut, postID, 200), true, 2)
	before = snapshot()
	withCommitFault("DELETE", "OLD", func() {
		request(1, http.MethodDelete, postID, 500)
		if snapshot() != before {
			t.Fatal("failed unlike changed either actor's like")
		}
		assertLiked(request(1, http.MethodGet, postID, 200), true, 2)
		assertLiked(request(0, http.MethodGet, postID, 200), true, 2)
	})

	assertLiked(request(0, http.MethodDelete, postID, 200), false, 1)
	assertLiked(request(1, http.MethodDelete, postID, 200), false, 0)
	assertLiked(request(1, http.MethodDelete, postID, 200), false, 0)
	assertLiked(request(1, http.MethodGet, postID, 200), false, 0)
	request(1, http.MethodPut, postID+1, 404)

	// Preserve the original rejection with no pre-existing like.
	before = snapshot()
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[2], ids[1])
	request(1, http.MethodPut, postID, 404)
	request(1, http.MethodDelete, postID, 404)
	if snapshot() != before {
		t.Fatal("blocked attempt created like")
	}
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[2], ids[1])
	// A like already stored must remain intact while access is revoked.
	assertLiked(request(1, http.MethodPut, postID, 200), true, 1)
	before = snapshot()
	originalContent := readState(false)
	originalPostVersion, originalCommentVersion := versions()
	for _, pair := range [][2]int64{{ids[2], ids[1]}, {ids[1], ids[2]}} {
		exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", pair[0], pair[1])
		request(1, http.MethodPut, postID, 404)
		request(1, http.MethodDelete, postID, 404)
		if snapshot() != before {
			t.Fatal("blocked interaction changed durable like")
		}
		exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", pair[0], pair[1])
		assertLiked(request(1, http.MethodGet, postID, 200), true, 1)
	}
	exec("UPDATE comments SET moderation_removed_at=NOW() WHERE id=$1", commentID)
	hidden := snapshot()
	request(1, http.MethodPut, postID, 404)
	request(1, http.MethodDelete, postID, 404)
	if snapshot() != hidden {
		t.Fatal("moderated comment interaction changed data")
	}
	exec("UPDATE comments SET moderation_removed_at=NULL WHERE id=$1", commentID)
	assertLiked(request(1, http.MethodGet, postID, 200), true, 1)
	exec("UPDATE posts SET visibility='private' WHERE id=$1", postID)
	hidden = snapshot()
	request(1, http.MethodPut, postID, 404)
	request(1, http.MethodDelete, postID, 404)
	if snapshot() != hidden {
		t.Fatal("private post interaction changed data")
	}
	exec("UPDATE posts SET visibility='public' WHERE id=$1", postID)
	if readState(false) != originalContent {
		t.Fatal("restoring access changed previous like or content")
	}
	postVersion, commentVersion := versions()
	if postVersion != originalPostVersion+2 || commentVersion != originalCommentVersion+2 {
		t.Fatal("visibility changes must advance only their own object revisions")
	}
	assertLiked(request(1, http.MethodGet, postID, 200), true, 1)
	assertLiked(request(1, http.MethodDelete, postID, 200), false, 0)
	// Concurrent retries must preserve the other account and be idempotent.
	assertLiked(request(0, http.MethodPut, postID, 200), true, 1)
	parallel := func(method string, liked bool, count int) {
		t.Helper()
		const retries = 8
		start := make(chan struct{})
		results := make(chan *httptest.ResponseRecorder, retries)
		for range retries {
			go func() {
				<-start
				req := httptest.NewRequest(method, "/api/posts/test", nil).WithContext(ctx)
				req.SetPathValue("id", fmt.Sprint(postID))
				req.SetPathValue("commentId", fmt.Sprint(commentID))
				req.Header.Set("Authorization", "Bearer "+tokens[1])
				rec := httptest.NewRecorder()
				authx.Middleware(secret, http.HandlerFunc(s.changeCommentLike)).ServeHTTP(rec, req)
				results <- rec
			}()
		}
		close(start)
		for range retries {
			rec := <-results
			if rec.Code != 200 {
				t.Errorf("concurrent %s: status=%d", method, rec.Code)
				continue
			}
			var result post
			if err := json.Unmarshal(rec.Body.Bytes(), &result); err != nil {
				t.Error(err)
				continue
			}
			if len(result.Comments) != 1 || result.Comments[0].ID != commentID || result.Comments[0].Liked != liked || result.Comments[0].Likes != count {
				t.Errorf("concurrent %s: wrong liked/count", method)
			}
		}
		if t.Failed() {
			t.FailNow()
		}
	}
	parallel(http.MethodPut, true, 2)
	liked := snapshot()
	parallel(http.MethodPut, true, 2)
	if snapshot() != liked {
		t.Fatal("concurrent like replays changed durable rows")
	}
	assertLiked(request(0, http.MethodGet, postID, 200), true, 2)
	parallel(http.MethodDelete, false, 1)
	unliked := snapshot()
	parallel(http.MethodDelete, false, 1)
	if snapshot() != unliked {
		t.Fatal("concurrent unlike replays changed durable rows")
	}
	assertLiked(request(0, http.MethodGet, postID, 200), true, 1)
	assertLiked(request(1, http.MethodGet, postID, 200), false, 1)
	assertLiked(request(0, http.MethodDelete, postID, 200), false, 0)
}
