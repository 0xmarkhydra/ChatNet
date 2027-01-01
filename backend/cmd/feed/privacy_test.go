package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

// This is a real PostgreSQL authorization test, not an in-memory handler mock.
// Use a disposable CHATNET_TEST_DATABASE_URL: the test migrates that database.
func TestFeedPrivacyThreeAccountsIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to run the real PostgreSQL privacy test")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, url)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}

	secret := "feed-privacy-test-secret"
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	prefix := fmt.Sprintf("feed_privacy_%d", time.Now().UnixNano())
	for i := range ids {
		username := fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx,
			"INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!', $2) RETURNING id",
			username+"@example.invalid", username).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], username, username)
		if err != nil {
			t.Fatal(err)
		}
	}

	// A and B are friends; C is unrelated.
	_, err = db.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status)
        VALUES($1,$2,$1,'accepted')`, ids[0], ids[1])
	if err != nil {
		t.Fatal(err)
	}
	var friendsPost, privatePost int64
	if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility)
        VALUES($1,'friends only','friends') RETURNING id`, ids[0]).Scan(&friendsPost); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility)
        VALUES($1,'owner only','private') RETURNING id`, ids[0]).Scan(&privatePost); err != nil {
		t.Fatal(err)
	}

	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/posts/{id}", authx.Middleware(secret, http.HandlerFunc(s.detailPost)))
	mux.Handle("POST /api/posts", authx.Middleware(secret, http.HandlerFunc(s.create)))
	mux.Handle("POST /api/posts/{id}/comments", authx.Middleware(secret, http.HandlerFunc(s.addComment)))
	mux.Handle("PATCH /api/posts/{id}/comments/{commentId}", authx.Middleware(secret, http.HandlerFunc(s.editComment)))
	mux.Handle("DELETE /api/posts/{id}/comments/{commentId}", authx.Middleware(secret, http.HandlerFunc(s.deleteComment)))
	mux.Handle("PUT /api/posts/{id}/comments/{commentId}/like", authx.Middleware(secret, http.HandlerFunc(s.changeCommentLike)))
	mux.Handle("POST /api/posts/{id}/like", authx.Middleware(secret, http.HandlerFunc(s.like)))
	mux.Handle("POST /api/posts/{id}/save", authx.Middleware(secret, http.HandlerFunc(s.toggleSave)))

	request := func(actor int, method, path, body string, want int, key ...string) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body)).WithContext(ctx)
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		if len(key) > 0 {
			req.Header.Set("Idempotency-Key", key[0])
		}
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		if res.Code != want {
			t.Fatalf("user %d %s %s: got %d, want %d: %s", actor, method, path, res.Code, want, res.Body.String())
		}
		return res.Body.Bytes()
	}
	friendsPath := fmt.Sprintf("/api/posts/%d", friendsPost)
	privatePath := fmt.Sprintf("/api/posts/%d", privatePost)
	request(0, "GET", privatePath, "", 200)
	request(1, "GET", privatePath, "", 404)
	request(2, "GET", privatePath, "", 404)
	request(1, "GET", friendsPath, "", 200)
	request(2, "GET", friendsPath, "", 404)
	request(2, "POST", friendsPath+"/like", "", 404)
	request(2, "POST", friendsPath+"/save", "", 404)
	request(2, "POST", friendsPath+"/comments", `{"content":"should not insert"}`, 404)

	request(1, "POST", friendsPath+"/comments", `{"content":"allowed before unfriend"}`, 201)
	var commentID int64
	if err := db.QueryRow(ctx, `SELECT id FROM comments WHERE post_id=$1 AND user_id=$2`, friendsPost, ids[1]).Scan(&commentID); err != nil {
		t.Fatal(err)
	}
	// Independent subtree for edit/delete recovery: the original sibling
	// remains for the later unfriend checks.
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	type createdComment struct {
		id        int64
		actor     int
		key, body string
	}
	create := func(actor int, content string, parent int64) createdComment {
		t.Helper()
		c := createdComment{actor: actor, key: uuid.NewString()}
		if parent == 0 {
			c.body = fmt.Sprintf(`{"content":%q}`, content)
		} else {
			c.body = fmt.Sprintf(`{"content":%q,"parentId":%d}`, content, parent)
		}
		request(actor, "POST", friendsPath+"/comments", c.body, 201, c.key)
		if err := db.QueryRow(ctx, "SELECT id FROM comments WHERE post_id=$1 AND user_id=$2 AND content=$3", friendsPost, ids[actor], content).Scan(&c.id); err != nil {
			t.Fatal(err)
		}
		return c
	}
	root := create(1, "fixture root", 0)
	child := create(0, "fixture child", root.id)
	grandchild := create(1, "fixture grandchild", child.id)
	targets := []int64{root.id, child.id, grandchild.id}
	rootPath := fmt.Sprintf("%s/comments/%d", friendsPath, root.id)
	for i, c := range []createdComment{root, child, grandchild} {
		request(1-c.actor, "PUT", fmt.Sprintf("%s/comments/%d/like", friendsPath, c.id), "", 200)
		if c.id == 0 || i > 0 && c.id <= targets[i-1] {
			t.Fatal("invalid subtree fixture")
		}
	}
	snapshot := func(normalize bool) string {
		t.Helper()
		var out string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'post',(SELECT to_jsonb(p) FROM posts p WHERE id=$1),
 'comments',(SELECT COALESCE(jsonb_agg(CASE WHEN $4 AND c.id=$3 THEN to_jsonb(c)-'content'-'updated_at'-'version' ELSE to_jsonb(c) END ORDER BY c.id),'[]') FROM comments c WHERE post_id=$1),
 'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l.comment_id,l.user_id),'[]') FROM comment_likes l JOIN comments c ON c.id=l.comment_id WHERE c.post_id=$1),
 'activity',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY a.id),'[]') FROM activity_notifications a WHERE post_id=$1),
 'receipts',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.user_id,r.idempotency_key),'[]') FROM feed_create_receipts r WHERE user_id=ANY($2::bigint[]) AND operation=$5))::text`, friendsPost, ids, root.id, normalize, fmt.Sprintf("comment:%d", friendsPost)).Scan(&out); err != nil {
			t.Fatal(err)
		}
		return out
	}
	views := func() []string {
		t.Helper()
		return []string{string(request(0, "GET", friendsPath, "", 200)), string(request(1, "GET", friendsPath, "", 200))}
	}
	withCommitFault := func(change, row string, attempt func()) {
		t.Helper()
		name := fmt.Sprintf("comment_subtree_fault_%d", root.id)
		exec("CREATE FUNCTION " + name + "() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fixture comment subtree commit failure'; END $$")
		defer exec("DROP FUNCTION " + name + "()")
		exec(fmt.Sprintf("CREATE CONSTRAINT TRIGGER %s AFTER %s ON comments DEFERRABLE INITIALLY DEFERRED FOR EACH ROW WHEN (%s.id=%d) EXECUTE FUNCTION %s()", name, change, row, root.id, name))
		defer exec("DROP TRIGGER " + name + " ON comments")
		attempt()
	}
	before := snapshot(false)
	originalViews := views()
	request(0, "PATCH", rootPath, `{"content":"not author"}`, 404)
	request(0, "DELETE", rootPath, "", 404)
	request(2, "PATCH", rootPath, `{"content":"outsider"}`, 404)
	request(2, "DELETE", rootPath, "", 404)
	if snapshot(false) != before {
		t.Fatal("unauthorized mutation changed subtree")
	}
	withCommitFault("UPDATE", "NEW", func() {
		request(1, "PATCH", rootPath, `{"content":"edited root"}`, 500)
		if snapshot(false) != before || !slices.Equal(views(), originalViews) {
			t.Fatal("failed edit changed subtree or view")
		}
	})
	normalized := snapshot(true)
	var originalVersion int64
	if err := db.QueryRow(ctx, "SELECT version FROM comments WHERE id=$1", root.id).Scan(&originalVersion); err != nil {
		t.Fatal(err)
	}
	request(1, "PATCH", rootPath, `{"content":"edited root"}`, 200)
	if snapshot(true) != normalized {
		t.Fatal("successful edit changed other rows")
	}
	var edited string
	var updated *time.Time
	var updatedVersion int64
	if err := db.QueryRow(ctx, "SELECT content,updated_at,version FROM comments WHERE id=$1", root.id).Scan(&edited, &updated, &updatedVersion); err != nil || edited != "edited root" || updated == nil || updatedVersion != originalVersion+1 {
		t.Fatal("edit not persisted", err)
	}
	// Compare every untouched row and every receipt across successful
	// deletion as well; a cascade may remove only the selected subtree.
	independentSnapshot := func() string {
		t.Helper()
		var state string
		if err := db.QueryRow(ctx, `SELECT jsonb_build_object(
 'post',(SELECT to_jsonb(p) FROM posts p WHERE id=$1),
 'comments',(SELECT COALESCE(jsonb_agg(to_jsonb(c) ORDER BY c.id),'[]') FROM comments c WHERE post_id=$1 AND NOT(id=ANY($2::bigint[]))),
 'likes',(SELECT COALESCE(jsonb_agg(to_jsonb(l) ORDER BY l.comment_id,l.user_id),'[]') FROM comment_likes l JOIN comments c ON c.id=l.comment_id WHERE c.post_id=$1 AND NOT(c.id=ANY($2::bigint[]))),
 'activity',(SELECT COALESCE(jsonb_agg(to_jsonb(a) ORDER BY a.id),'[]') FROM activity_notifications a WHERE post_id=$1 AND (comment_id IS NULL OR NOT(comment_id=ANY($2::bigint[])))),
 'receipts',(SELECT COALESCE(jsonb_agg(to_jsonb(r) ORDER BY r.user_id,r.idempotency_key),'[]') FROM feed_create_receipts r WHERE user_id=ANY($3::bigint[]) AND operation=$4))::text`, friendsPost, targets, ids, fmt.Sprintf("comment:%d", friendsPost)).Scan(&state); err != nil {
			t.Fatal(err)
		}
		return state
	}
	independent := independentSnapshot()
	editedState, editedViews := snapshot(false), views()
	withCommitFault("DELETE", "OLD", func() {
		request(1, "DELETE", rootPath, "", 500)
		if snapshot(false) != editedState || !slices.Equal(views(), editedViews) {
			t.Fatal("failed cascade changed subtree or view")
		}
	})
	request(1, "DELETE", rootPath, "", 200)
	var comments, likes, activity, receipts, sibling int
	if err := db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM comments WHERE id=ANY($1::bigint[])),
 (SELECT count(*) FROM comment_likes WHERE comment_id=ANY($1::bigint[])),
 (SELECT count(*) FROM activity_notifications WHERE comment_id=ANY($1::bigint[])),
 (SELECT count(*) FROM feed_create_receipts WHERE user_id=ANY($2::bigint[]) AND operation=$3 AND resource_id=ANY($1::bigint[])),
 (SELECT count(*) FROM comments WHERE id=$4 AND post_id=$5 AND content='allowed before unfriend')`, targets, ids, fmt.Sprintf("comment:%d", friendsPost), commentID, friendsPost).Scan(&comments, &likes, &activity, &receipts, &sibling); err != nil || comments != 0 || likes != 0 || activity != 0 || receipts != 3 || sibling != 1 {
		t.Fatal("incorrect cascade or receipt tombstones", err)
	}
	if independentSnapshot() != independent {
		t.Fatal("successful cascade altered independent rows or receipt tombstones")
	}
	after := snapshot(false)
	for _, c := range []createdComment{root, child, grandchild} {
		request(c.actor, "POST", friendsPath+"/comments", c.body, 410, c.key)
	}
	request(1, "DELETE", rootPath, "", 404)
	if snapshot(false) != after {
		t.Fatal("deleted subtree resurrected or sibling changed")
	}
	for _, raw := range views() {
		var v post
		if json.Unmarshal([]byte(raw), &v) != nil || len(v.Comments) != 1 || v.Comments[0].ID != commentID {
			t.Fatal("wrong remaining comment projection")
		}
	}
	if _, err := db.Exec(ctx, `DELETE FROM friend_connections WHERE user_low=$1 AND user_high=$2`, ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}

	commentPath := fmt.Sprintf("%s/comments/%d", friendsPath, commentID)
	request(1, "GET", friendsPath, "", 404)
	request(1, "POST", friendsPath+"/comments", `{"content":"not authorized anymore"}`, 404)
	request(1, "PATCH", commentPath, `{"content":"should not edit"}`, 404)
	request(1, "DELETE", commentPath, "", 404)
	var content string
	if err := db.QueryRow(ctx, `SELECT content FROM comments WHERE id=$1`, commentID).Scan(&content); err != nil {
		t.Fatal(err)
	}
	if content != "allowed before unfriend" {
		t.Fatalf("privacy-bypassed comment mutation: %q", content)
	}

	var groupID, groupPost int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','Test community',$1) RETURNING id`, ids[0]).Scan(&groupID); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), `DELETE FROM conversations WHERE id=$1`, groupID)
	if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)`, groupID, ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	payload := fmt.Sprintf(`{"content":"community post","communityId":%d,"visibility":"private"}`, groupID)
	request(2, "POST", "/api/posts", payload, 403)
	request(0, "POST", "/api/posts", payload, 201)
	if err := db.QueryRow(ctx, `SELECT id FROM posts WHERE community_id=$1`, groupID).Scan(&groupPost); err != nil {
		t.Fatal(err)
	}
	groupPath := fmt.Sprintf("/api/posts/%d", groupPost)
	request(0, "GET", groupPath, "", 200)
	request(1, "GET", groupPath, "", 200)
	request(2, "GET", groupPath, "", 404)
	request(2, "POST", groupPath+"/like", "", 404)
	request(1, "POST", groupPath+"/comments", `{"content":"member comment"}`, 201)
	if _, err := db.Exec(ctx, `DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2`, groupID, ids[1]); err != nil {
		t.Fatal(err)
	}
	request(1, "GET", groupPath, "", 404)
}
