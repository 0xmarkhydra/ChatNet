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
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestValidThreadPart(t *testing.T) {
	for _, tc := range []struct {
		position int
		text     string
		want     bool
	}{
		{2, "phần 2", true}, {10, "cuối", true}, {1, "gốc", false}, {11, "quá", false},
		{2, "", false}, {2, strings.Repeat("😀", 5000), true},
		{2, strings.Repeat("😀", 5001), false}, {2, "bad\x00value", false},
	} {
		if got := validThreadPart(tc.position, tc.text); got != tc.want {
			t.Errorf("validThreadPart(%d, %d bytes) = %v, want %v", tc.position, len(tc.text), got, tc.want)
		}
	}
}

func TestThreadPartsIntegration(t *testing.T) {
	url := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if url == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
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

	const secret = "thread-parts-integration-test-key"
	var ids [2]int64
	var tokens [3]string
	for i := range ids {
		name := fmt.Sprintf("thread_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 VALUES($1,$2,'!', $2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
		id := ids[i]
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
		tokens[i], err = authx.Sign(secret, id, name, name)
		if err != nil {
			t.Fatal(err)
		}
		if i == 0 {
			tokens[2], err = authx.Sign(secret, id, name, name, "thread-fixture-second-device")
			if err != nil {
				t.Fatal(err)
			}
		}
	}
	var rootID int64
	if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES ($1,'phần 1','public') RETURNING id`, ids[0]).Scan(&rootID); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	for route, handler := range map[string]http.HandlerFunc{
		"GET /api/posts":                    s.list,
		"GET /api/posts/{id}":               s.detailPost,
		"POST /api/posts/{id}/thread-parts": s.addThreadPart,
		"POST /api/posts/{id}/repost":       s.createRepost,
	} {
		mux.Handle(route, authx.Middleware(secret, handler))
	}
	request := func(actor int, method, path, body string, want int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[actor])
		res := httptest.NewRecorder()
		mux.ServeHTTP(res, req)
		if res.Code != want {
			t.Fatalf("%s %s as %d: got %d, want %d: %s", method, path, actor, res.Code, want, res.Body.String())
		}
		return res.Body.Bytes()
	}
	readPost := func(b []byte) (p post) {
		t.Helper()
		if err := json.Unmarshal(b, &p); err != nil {
			t.Fatal(err)
		}
		return p
	}
	partsPath := fmt.Sprintf("/api/posts/%d/thread-parts", rootID)

	created := readPost(request(0, "POST", partsPath, `{"position":2,"content":" phần 2 "}`, 201))
	if len(created.ThreadParts) != 1 || created.ThreadParts[0].Content != "phần 2" {
		t.Fatalf("part not stored: %+v", created.ThreadParts)
	}
	// A retry of the same part is idempotent.
	retried := readPost(request(0, "POST", partsPath, `{"position":2,"content":"phần 2"}`, 200))
	if len(retried.ThreadParts) != 1 {
		t.Fatalf("retry duplicated the part: %+v", retried.ThreadParts)
	}
	// Skipping or rewriting a position is refused.
	request(0, "POST", partsPath, `{"position":4,"content":"nhảy cóc"}`, 409)
	request(0, "POST", partsPath, `{"position":2,"content":"khác"}`, 409)
	// Only the author may continue the post.
	request(1, "POST", partsPath, `{"position":3,"content":"không phải của tôi"}`, 404)
	request(0, "POST", partsPath, `{"position":3,"content":"phần 3","extra":1}`, 400)
	request(0, "POST", partsPath, `{"position":3,"content":"phần 3"}`, 201)

	// Readers see the parts in order with the post, in detail and in the feed.
	detail := readPost(request(1, "GET", fmt.Sprintf("/api/posts/%d", rootID), "", 200))
	if len(detail.ThreadParts) != 2 || detail.ThreadParts[1].Position != 3 {
		t.Fatalf("detail parts: %+v", detail.ThreadParts)
	}
	var feed []post
	if err := json.Unmarshal(request(1, "GET", "/api/posts?scope=public", "", 200), &feed); err != nil {
		t.Fatal(err)
	}
	found := false
	for _, p := range feed {
		if p.ID == rootID {
			found = len(p.ThreadParts) == 2
		}
	}
	if !found {
		t.Fatal("feed did not carry the thread parts")
	}

	// Fill the remaining positions using both synthetic author tokens. A
	// full thread must survive retries and migration replay without changing
	// earlier part IDs, timestamps, or content.
	expected := slices.Clone(detail.ThreadParts)
	payload := func(position int, content string) string {
		t.Helper()
		b, err := json.Marshal(map[string]any{"position": position, "content": content})
		if err != nil {
			t.Fatal(err)
		}
		return string(b)
	}
	for position := 4; position <= 10; position++ {
		content := fmt.Sprintf("Phần %d · 日本 🌍", position)
		if position == 10 {
			content = strings.Repeat("🌍", 5000)
		}
		actor := 2 * (position % 2)
		added := readPost(request(actor, "POST", partsPath, payload(position, " "+content+" "), 201))
		if len(added.ThreadParts) != position-1 || !slices.Equal(added.ThreadParts[:len(expected)], expected) {
			t.Fatalf("append %d changed prior parts", position)
		}
		part := added.ThreadParts[len(expected)]
		if part.ID <= 0 || part.Position != position || part.Content != content || part.CreatedAt.IsZero() {
			t.Fatalf("append %d did not retain exact content or identity", position)
		}
		expected = append(expected, part)
	}
	checkFull := func() {
		t.Helper()
		for _, actor := range []int{0, 1, 2} {
			p := readPost(request(actor, "GET", fmt.Sprintf("/api/posts/%d", rootID), "", 200))
			if p.Content != "phần 1" || !slices.Equal(p.ThreadParts, expected) {
				t.Fatalf("actor %d: thread detail differs", actor)
			}
			var posts []post
			if err := json.Unmarshal(request(actor, "GET", "/api/posts?scope=public&q=ph%E1%BA%A7n%201", "", 200), &posts); err != nil {
				t.Fatal(err)
			}
			seen := 0
			for _, p := range posts {
				if p.ID == rootID {
					seen++
					if p.Content != "phần 1" || !slices.Equal(p.ThreadParts, expected) {
						t.Fatalf("actor %d: thread feed differs", actor)
					}
				}
			}
			if seen != 1 {
				t.Fatalf("actor %d: root appears %d times", actor, seen)
			}
		}
	}
	checkFull()
	for _, part := range expected {
		p := readPost(request(2, "POST", partsPath, payload(part.Position, part.Content), 200))
		if !slices.Equal(p.ThreadParts, expected) {
			t.Fatalf("full thread replay changed part %d", part.Position)
		}
	}
	request(0, "POST", partsPath, payload(11, "extra"), 400)
	request(2, "POST", partsPath, payload(10, strings.Repeat("🌍", 5001)), 400)
	request(0, "POST", partsPath, payload(10, "different"), 409)
	checkFull()
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	checkFull()

	// A repost can't be continued as a thread.
	quote := readPost(request(1, "POST", fmt.Sprintf("/api/posts/%d/repost", rootID), `{"kind":"quick"}`, 201))
	request(1, "POST", fmt.Sprintf("/api/posts/%d/thread-parts", quote.MyRepostID), `{"position":2,"content":"x"}`, 404)

	// Deleting the root removes its parts.
	if _, err := db.Exec(ctx, `DELETE FROM posts WHERE id=$1`, rootID); err != nil {
		t.Fatal(err)
	}
	var left int
	if err := db.QueryRow(ctx, `SELECT COUNT(*) FROM post_thread_parts WHERE post_id=$1`, rootID).Scan(&left); err != nil || left != 0 {
		t.Fatalf("parts left after delete: %d %v", left, err)
	}
}
