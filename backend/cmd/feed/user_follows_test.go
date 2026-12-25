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

func TestFollowedUserFeedAndInboxIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	var ids [3]int64
	var names, tokens [3]string
	for i := range ids {
		names[i] = fmt.Sprintf("follow_feed_%d_%d", time.Now().UnixNano(), i)
		if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", names[i]+"@example.invalid", names[i]).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", ids[i])
		tokens[i], err = authx.Sign("follow-feed", ids[i], names[i], names[i])
		if err != nil {
			t.Fatal(err)
		}
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec("INSERT INTO user_follows(follower_id,followed_id) VALUES($1,$2)", ids[0], ids[1])
	for _, v := range []string{"public", "friends", "private"} {
		exec("INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,$3)", ids[1], v, v)
	}
	exec("INSERT INTO posts(user_id,content,visibility) VALUES($1,'unrelated','public')", ids[2])
	var group int64
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by,group_visibility) VALUES('group','follow group',$1,'public') RETURNING id", ids[1]).Scan(&group); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM conversations WHERE id=$1", group)
	exec("INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", group, ids[1])
	exec("INSERT INTO posts(user_id,content,visibility,community_id) VALUES($1,'group','private',$2)", ids[1], group)
	var notice int64
	if err = db.QueryRow(ctx, "INSERT INTO user_follow_notifications(user_id,actor_id) VALUES($1,$2) RETURNING id", ids[1], ids[0]).Scan(&notice); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	for path, h := range map[string]http.HandlerFunc{"GET /api/posts": s.list, "GET /api/feed/mentions": s.listPostMentions, "POST /api/feed/mentions/{id}/read": s.readPostMention, "POST /api/feed/mentions/{id}/unread": func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "unread", false) }, "POST /api/feed/mentions/{id}/hide": func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "hide", false) }, "POST /api/feed/mentions/read-all": func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "read", true) }} {
		mux.Handle(path, authx.Middleware("follow-feed", h))
	}
	call := func(actor int, method, path string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader("")).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+tokens[actor])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	list := func() []post {
		t.Helper()
		var p []post
		if err := json.Unmarshal(call(0, "GET", "/api/posts?scope=following&limit=100", 200), &p); err != nil {
			t.Fatal(err)
		}
		return p
	}
	inbox := func(actor int) []postMention {
		t.Helper()
		var p []postMention
		if err := json.Unmarshal(call(actor, "GET", "/api/feed/mentions", 200), &p); err != nil {
			t.Fatal(err)
		}
		return p
	}
	if p := list(); len(p) != 1 || p[0].Content != "public" {
		t.Fatalf("follow-only feed %+v", p)
	}
	if p := inbox(1); len(p) != 1 || p[0].Kind != "follow" || p[0].ID != notice || p[0].Author != names[0] || p[0].PostID != 0 {
		t.Fatalf("follow inbox %+v", p)
	}
	path := fmt.Sprintf("/api/feed/mentions/%d", notice)
	call(2, "POST", path+"/read", 404)
	call(1, "POST", path+"/read", 204)
	if p := inbox(1); len(p) != 1 || p[0].ReadAt == nil {
		t.Fatalf("read %+v", p)
	}
	call(1, "POST", path+"/unread", 204)
	call(1, "POST", "/api/feed/mentions/read-all", 204)
	if p := inbox(1); len(p) != 1 || p[0].ReadAt == nil {
		t.Fatalf("bulk read %+v", p)
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", ids[1], ids[0])
	if p := list(); len(p) != 0 {
		t.Fatalf("blocked feed %+v", p)
	}
	if p := inbox(1); len(p) != 0 {
		t.Fatalf("blocked inbox %+v", p)
	}
	call(1, "POST", path+"/read", 404)
	exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", ids[1], ids[0])
	call(1, "POST", path+"/hide", 204)
	if p := inbox(1); len(p) != 0 {
		t.Fatalf("hidden notification %+v", p)
	}
}
