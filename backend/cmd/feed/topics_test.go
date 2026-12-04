package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestNormalizeTopic(t *testing.T) {
	for _, tc := range []struct{ input, want string }{
		{"  # Flutter   Dev  ", "flutter dev"},
		{"FLUTTER dev", "flutter dev"},
		{"  # Công nghệ ", "công nghệ"},
		{"##", ""},
	} {
		if got := normalizeTopic(tc.input); got != tc.want {
			t.Errorf("normalizeTopic(%q)=%q want %q", tc.input, got, tc.want)
		}
	}
	if validTopic(strings.Repeat("a", 81)) || validTopic("a\x00b") {
		t.Fatal("invalid topic accepted")
	}
}

func TestNormalizeTopics(t *testing.T) {
	names, keys, ok := normalizeTopics([]string{"# Flutter", "flutter", "AI", " Công nghệ "})
	if !ok || strings.Join(names, ",") != "Flutter,AI,Công nghệ" || strings.Join(keys, ",") != "flutter,ai,công nghệ" {
		t.Fatalf("unexpected topics %v %v %v", names, keys, ok)
	}
	for _, invalid := range [][]string{{"##"}, {strings.Repeat("a", 81)}, {"1", "2", "3", "4", "5", "6"}} {
		if _, _, ok := normalizeTopics(invalid); ok {
			t.Fatalf("accepted invalid topics %v", invalid)
		}
	}
}

func TestTopicDiscoveryIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to run PostgreSQL topic discovery test")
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
	secret := "topic-integration-secret"
	key := fmt.Sprintf("test topic %d", time.Now().UnixNano())
	ids := make([]int64, 3)
	tokens := make([]string, 3)
	for i := range ids {
		username := fmt.Sprintf("topic_%d_%d", time.Now().UnixNano(), i)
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
	mux.Handle("GET /api/feed/topics", authx.Middleware(secret, http.HandlerFunc(s.listTopics)))
	mux.Handle("GET /api/posts", authx.Middleware(secret, http.HandlerFunc(s.list)))
	mux.Handle("POST /api/posts", authx.Middleware(secret, http.HandlerFunc(s.create)))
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
	publish := func(actor int, topic string) {
		body, _ := json.Marshal(map[string]any{"content": "topic test", "topic": topic, "visibility": "public", "publishLocation": map[string]any{"latitude": 21.0, "longitude": 105.8, "accuracy": 10, "capturedAt": time.Now().UTC()}})
		request(actor, "POST", "/api/posts", string(body), 201)
	}
	list := func(suggest bool) []topicSummary {
		path := "/api/feed/topics?q=" + url.QueryEscape(key)
		if suggest {
			path += "&suggest=1"
		}
		var topics []topicSummary
		if err := json.Unmarshal(request(2, "GET", path, "", 200), &topics); err != nil {
			t.Fatal(err)
		}
		return topics
	}
	publish(0, "# "+strings.ToUpper(key))
	publish(0, key)
	if got := list(false); len(got) != 0 {
		t.Fatalf("one author must not activate community: %+v", got)
	}
	if got := list(true); len(got) != 1 || got[0].AuthorCount != 1 || got[0].PostCount != 2 {
		t.Fatalf("suggestions: %+v", got)
	}
	request(1, "POST", "/api/posts", fmt.Sprintf(`{"content":"private","topic":%q,"visibility":"private"}`, key), 400)
	publish(1, key)
	if got := list(false); len(got) != 1 || got[0].AuthorCount != 2 || got[0].PostCount != 3 {
		t.Fatalf("community: %+v", got)
	}
	var posts []post
	if err := json.Unmarshal(request(2, "GET", "/api/posts?scope=public&topic="+url.QueryEscape(key), "", 200), &posts); err != nil {
		t.Fatal(err)
	}
	if len(posts) != 3 {
		t.Fatalf("topic filter returned %d posts", len(posts))
	}
	for _, p := range posts {
		if p.TopicKey != key || p.CommunityID != nil {
			t.Fatalf("wrong topic post: %+v", p)
		}
	}
	second := key + " second"
	body, _ := json.Marshal(map[string]any{"content": "multi topic test", "topics": []string{key, second, strings.ToUpper(key)}, "visibility": "public", "publishLocation": map[string]any{"latitude": 21.0, "longitude": 105.8, "accuracy": 10, "capturedAt": time.Now().UTC()}})
	var multi post
	if err := json.Unmarshal(request(0, "POST", "/api/posts", string(body), 201), &multi); err != nil {
		t.Fatal(err)
	}
	if len(multi.Topics) != 2 {
		t.Fatalf("expected two distinct topics: %+v", multi)
	}
	var result []post
	if err := json.Unmarshal(request(2, "GET", "/api/posts?scope=public&topic="+url.QueryEscape(second), "", 200), &result); err != nil {
		t.Fatal(err)
	}
	if len(result) != 1 || result[0].ID != multi.ID || len(result[0].Topics) != 2 {
		t.Fatalf("secondary topic missing post: %+v", result)
	}
}
