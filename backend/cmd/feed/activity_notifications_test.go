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

func TestActivityNotificationInboxIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL database required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	for i := range ids {
		name := fmt.Sprintf("notice_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.com", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), `DELETE FROM users WHERE id=$1`, ids[i])
		tokens[i], err = authx.Sign("test", ids[i], name, name)
		if err != nil {
			t.Fatal(err)
		}
	}
	var postID int64
	if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES($1,'notification test','public') RETURNING id`, ids[0]).Scan(&postID); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	mount := func(pattern string, handler http.HandlerFunc) { mux.Handle(pattern, authx.Middleware("test", handler)) }
	mount("POST /api/posts/{id}/reactions", s.react)
	mount("POST /api/posts/{id}/comments", s.addComment)
	mount("POST /api/posts/{id}/repost", s.createRepost)
	mount("GET /api/feed/mentions", s.listPostMentions)
	mount("POST /api/feed/mentions/{id}/read", s.readPostMention)
	mount("POST /api/feed/mentions/{id}/unread", func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "unread", false) })
	mount("POST /api/feed/mentions/{id}/hide", func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "hide", false) })
	mount("POST /api/feed/mentions/read-all", func(w http.ResponseWriter, r *http.Request) { s.updateNotificationState(w, r, "read", true) })
	call := func(user int, method, path, body string, status int) []byte {
		t.Helper()
		r := httptest.NewRequest(method, path, strings.NewReader(body))
		r.Header.Set("Authorization", "Bearer "+tokens[user])
		w := httptest.NewRecorder()
		mux.ServeHTTP(w, r)
		if w.Code != status {
			t.Fatalf("%s %s: got %d want %d: %s", method, path, w.Code, status, w.Body.String())
		}
		return w.Body.Bytes()
	}
	list := func(user int) []postMention {
		t.Helper()
		var items []postMention
		if err := json.Unmarshal(call(user, "GET", "/api/feed/mentions", "", 200), &items); err != nil {
			t.Fatal(err)
		}
		return items
	}
	path := fmt.Sprintf("/api/posts/%d", postID)
	call(1, "POST", path+"/reactions", `{"emoji":"👍"}`, 200)
	call(1, "POST", path+"/reactions", `{"emoji":"❤️"}`, 200)
	var p post
	if err := json.Unmarshal(call(1, "POST", path+"/comments", `{"content":"root"}`, 201), &p); err != nil {
		t.Fatal(err)
	}
	rootID := p.Comments[0].ID
	call(2, "POST", path+"/comments", fmt.Sprintf(`{"content":"reply","parentId":%d}`, rootID), 201)
	call(1, "POST", path+"/repost", `{"kind":"quick","content":""}`, 201)
	items := list(0)
	counts := map[string]int{}
	var target int64
	for _, item := range items {
		counts[item.Kind]++
		if item.Kind == "reaction" {
			target = item.ID
		}
	}
	if counts["reaction"] != 1 || counts["comment"] != 2 || counts["repost"] != 1 || len(items) != 4 {
		t.Fatalf("owner notifications: %+v", counts)
	}
	reply := list(1)
	if len(reply) != 1 || reply[0].Kind != "reply" || reply[0].CommentID == 0 {
		t.Fatalf("reply notifications: %+v", reply)
	}
	if len(list(2)) != 0 {
		t.Fatal("actor received own notification")
	}
	notice := fmt.Sprintf("/api/feed/mentions/%d", target)
	call(2, "POST", notice+"/read", "", 404)
	call(0, "POST", notice+"/read", "", 204)
	call(0, "POST", notice+"/unread", "", 204)
	call(0, "POST", "/api/feed/mentions/read-all", "", 204)
	for _, item := range list(0) {
		if item.ReadAt == nil {
			t.Fatal("bulk read failed")
		}
	}
	call(0, "POST", notice+"/hide", "", 204)
	if len(list(0)) != 3 {
		t.Fatal("hidden notification still listed")
	}
	call(0, "POST", notice+"/unread", "", 404)
	if _, err := db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)`, ids[0], ids[1]); err != nil {
		t.Fatal(err)
	}
	for _, item := range list(0) {
		if item.Kind == "repost" {
			t.Fatal("blocked actor visible")
		}
	}
}
