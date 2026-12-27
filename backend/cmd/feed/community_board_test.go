package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestCommunityBoardIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to run PostgreSQL board discovery test")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	secret := "board-integration-secret"
	ids := make([]int64, 2)
	tokens := make([]string, 2)
	for i := range ids {
		username := fmt.Sprintf("board_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", username+"@example.invalid", username).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign(secret, ids[i], username, username)
		if err != nil {
			t.Fatal(err)
		}
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/posts", authx.Middleware(secret, http.HandlerFunc(s.list)))
	mux.Handle("POST /api/posts", authx.Middleware(secret, http.HandlerFunc(s.create)))
	mux.Handle("POST /api/feed/reports", authx.Middleware(secret, http.HandlerFunc(s.reportFeed)))
	mux.Handle("PATCH /api/feed/moderation/reports/{id}", authx.Middleware(secret, http.HandlerFunc(s.reviewModerationReport)))
	request := func(actor int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		if res.Code != want {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, res.Code, want, res.Body.String())
		}
		return res.Body.Bytes()
	}
	var id int64
	if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by,group_rules,group_visibility)
		VALUES('group','Board fixture',$1,'members only','public') RETURNING id`, ids[0]).Scan(&id); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", id)
	if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", id, ids[0]); err != nil {
		t.Fatal(err)
	}
	path := fmt.Sprintf("/api/posts?communityId=%d&limit=1&comments=preview", id)
	create := func(actor int, content string, status int) {
		request(actor, "POST", "/api/posts", fmt.Sprintf(`{"communityId":%d,"content":%q,"visibility":"public"}`, id, content), status)
	}
	create(1, "forbidden", 403)
	create(0, "first", 201)
	create(0, "second", 201)
	list := func(actor int, params string) []post {
		var items []post
		if err := json.Unmarshal(request(actor, "GET", path+params, "", 200), &items); err != nil {
			t.Fatal(err)
		}
		return items
	}
	if len(list(1, "")) != 0 {
		t.Fatal("non-member read group posts")
	}
	first := list(0, "&order=oldest")
	if len(first) != 1 || first[0].Content != "first" || first[0].Visibility != "private" {
		t.Fatalf("oldest: %+v", first)
	}
	for _, params := range []string{"", fmt.Sprintf("&order=oldest&before=%d", first[0].ID)} {
		if next := list(0, params); len(next) != 1 || next[0].Content != "second" {
			t.Fatalf("page: %+v", next)
		}
	}
	// Hold the membership deletion uncommitted until the post's membership
	// SELECT actually blocks. Revocation must roll back the reserved receipt.
	addMember := func() {
		t.Helper()
		if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'member')", id, ids[1]); err != nil {
			t.Fatal(err)
		}
	}
	addMember()
	key := fmt.Sprintf("community-revocation-fixture-%d", ids[1])
	body := fmt.Sprintf(`{"communityId":%d,"content":"revocation fixture","visibility":"public"}`, id)
	submit := func() *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", "/api/posts", strings.NewReader(body)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[1])
		r.Header.Set("Idempotency-Key", key)
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		return w
	}
	state := func(want int, resource int64) {
		t.Helper()
		var posts, receipts, exact int
		if err := db.QueryRow(ctx, `SELECT
 (SELECT count(*) FROM posts WHERE community_id=$1 AND user_id=$2),
 (SELECT count(*) FROM feed_create_receipts WHERE operation='post' AND user_id=$2 AND idempotency_key=$3),
 (SELECT count(*) FROM feed_create_receipts WHERE operation='post' AND user_id=$2 AND idempotency_key=$3 AND resource_id=$4)`, id, ids[1], key, resource).Scan(&posts, &receipts, &exact); err != nil || posts != want || receipts != want || exact != want {
			t.Fatalf("community post/receipt %d/%d/%d want%d err=%v", posts, receipts, exact, want, err)
		}
	}
	original := string(request(0, "GET", path, "", 200))
	revocation, err := db.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer revocation.Rollback(ctx)
	var holder int
	if err = revocation.QueryRow(ctx, "SELECT pg_backend_pid()").Scan(&holder); err != nil {
		t.Fatal(err)
	}
	if _, err = revocation.Exec(ctx, "DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", id, ids[1]); err != nil {
		t.Fatal(err)
	}
	result := make(chan *httptest.ResponseRecorder, 1)
	go func() { result <- submit() }()
	wait, stop := context.WithTimeout(ctx, 5*time.Second)
	defer stop()
	for {
		select {
		case w := <-result:
			t.Fatalf("post did not wait for membership lock: %d", w.Code)
		default:
		}
		var blocked bool
		if err = db.QueryRow(wait, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity a WHERE $1::int=ANY(pg_blocking_pids(a.pid)) AND a.query LIKE '%FOR SHARE OF c,m%')`, holder).Scan(&blocked); err != nil {
			t.Fatal(err)
		}
		if blocked {
			break
		}
		select {
		case <-wait.Done():
			t.Fatal("post did not reach membership lock")
		case <-time.After(5 * time.Millisecond):
		}
	}
	if err = revocation.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	select {
	case w := <-result:
		if w.Code != 403 {
			t.Fatalf("post after revocation returned %d", w.Code)
		}
	case <-ctx.Done():
		t.Fatal("revoked post timed out")
	}
	state(0, 0)
	if len(list(1, "")) != 0 || string(request(0, "GET", path, "", 200)) != original {
		t.Fatal("failed post changed board or membership access")
	}
	if w := submit(); w.Code != 403 {
		t.Fatal("revoked retry", w.Code)
	}
	state(0, 0)
	addMember()
	w := submit()
	var created post
	if w.Code != 201 || json.Unmarshal(w.Body.Bytes(), &created) != nil || created.ID <= 0 || created.Visibility != "private" || created.Content != "revocation fixture" {
		t.Fatal("restored member could not post", w.Code)
	}
	state(1, created.ID)
	if newest := list(0, ""); len(newest) != 1 || newest[0].ID != created.ID {
		t.Fatal("committed post missing from member board")
	}
	replayed := submit()
	var replay post
	if replayed.Code != 201 || json.Unmarshal(replayed.Body.Bytes(), &replay) != nil || replay.ID != created.ID {
		t.Fatal("idempotent retry did not return same post", replayed.Code)
	}
	state(1, created.ID)
	if _, err := db.Exec(ctx, "DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id=$2", id, ids[1]); err != nil {
		t.Fatal(err)
	}
	if w := submit(); w.Code != 404 {
		t.Fatal("revoked receipt leaked private post", w.Code)
	}
	state(1, created.ID)
	if len(list(1, "")) != 0 {
		t.Fatal("revoked member read board")
	}
	report := fmt.Sprintf(`{"targetType":"community","targetId":%d,"reason":"report test"}`, id)
	request(1, "POST", "/api/feed/reports", report, 201)
	var reportID int64
	if err := db.QueryRow(ctx, "SELECT id FROM feed_reports WHERE target_id=$1 AND target_type='community'", id).Scan(&reportID); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, "INSERT INTO feed_moderators(user_id) VALUES($1)", ids[1]); err != nil {
		t.Fatal(err)
	}
	request(1, "PATCH", fmt.Sprintf("/api/feed/moderation/reports/%d", reportID), `{"decision":"remove"}`, 200)
	request(1, "POST", "/api/feed/reports", report, 404)
	if len(list(0, "")) != 1 {
		t.Fatal("delisting removed member access")
	}
}
