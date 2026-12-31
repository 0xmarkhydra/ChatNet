package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"slices"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestRepostTimelineRankingIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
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

	const secret = "repost-ranking-test-key"
	var users [4]int64
	var token string
	for i := range users {
		name := fmt.Sprintf("repost_rank_%d_%d", time.Now().UnixNano(), i)
		if err := db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", users[i])
		if i == 0 {
			token, err = authx.Sign(secret, users[i], name, name)
			if err != nil {
				t.Fatal(err)
			}
		}
	}
	exec := func(query string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, query, args...); err != nil {
			t.Fatal(err)
		}
	}
	for _, friend := range users[1:3] {
		exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status)
			VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')`, users[0], friend)
	}
	var source, normal int64
	if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,created_at,likes_count,topic_keys,topic_names)
		VALUES($1,'original','public',now()-INTERVAL '7 days',10,ARRAY['du lịch'],ARRAY['Du lịch']) RETURNING id`, users[3]).Scan(&source); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,created_at) VALUES($1,'normal',now()-INTERVAL '10 minutes') RETURNING id`, users[1]).Scan(&normal); err != nil {
		t.Fatal(err)
	}
	repost := func(user int64, kind, content string, age time.Duration) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,repost_of,repost_kind,created_at)
			VALUES($1,$2,$3,$4,$5) RETURNING id`, user, content, source, kind, time.Now().Add(-age)).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	first := repost(users[1], "quick", "", 5*time.Minute)
	quote := repost(users[1], "quote", "my opinion", 4*time.Minute)
	latest := repost(users[2], "quick", "", 2*time.Minute)
	stranger := repost(users[3], "quick", "", time.Minute)
	exec("INSERT INTO topic_preferences(user_id,topic_key,preference) VALUES($1,'du lịch','follow')", users[0])

	s := &server{db: db}
	mux := http.NewServeMux()
	mux.Handle("GET /api/posts", authx.Middleware(secret, http.HandlerFunc(s.list)))
	read := func(path string, dst any) {
		t.Helper()
		req := httptest.NewRequest(http.MethodGet, path, nil)
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusOK {
			t.Fatalf("%s: status=%d body=%s", path, rec.Code, rec.Body.String())
		}
		if err := json.Unmarshal(rec.Body.Bytes(), dst); err != nil {
			t.Fatal(err)
		}
	}
	ranked := func(cursor string) rankedFeedPage {
		t.Helper()
		var page rankedFeedPage
		read("/api/posts?ranked=1&limit=1&comments=preview&cursor="+url.QueryEscape(cursor), &page)
		return page
	}
	firstPage := ranked("")
	if len(firstPage.Posts) != 1 || firstPage.Posts[0].ID != latest || firstPage.NextCursor == "" {
		t.Fatalf("fresh friend repost must win before page limit: %+v", firstPage)
	}
	winner := firstPage.Posts[0]
	if winner.OriginalPost == nil || winner.OriginalPost.ID != source || winner.RecommendationScore == nil || *winner.RecommendationScore < 75 {
		t.Fatalf("repost must preserve original credit and topic/engagement signals: %+v", winner)
	}
	// New activity must not displace the selected repost within the existing snapshot.
	newActivity := repost(users[0], "quick", "", 0)
	seen := map[int64]bool{winner.ID: true}
	for cursor, n := firstPage.NextCursor, 0; cursor != ""; n++ {
		if n >= 100 {
			t.Fatal("pagination did not terminate")
		}
		page := ranked(cursor)
		for _, p := range page.Posts {
			if seen[p.ID] {
				t.Fatalf("duplicate post across pages: %d", p.ID)
			}
			seen[p.ID] = true
		}
		cursor = page.NextCursor
	}
	if seen[source] || seen[first] || seen[stranger] || seen[newActivity] || !seen[quote] || !seen[normal] {
		t.Fatalf("expected one quick repost and independent quote/normal post: %v", seen)
	}

	exec("DELETE FROM posts WHERE id=$1", newActivity)

	var following, tail []post
	read("/api/posts?scope=following&limit=1", &following)
	if len(following) != 1 || following[0].ID != latest {
		t.Fatalf("unexpected following head: %+v", following)
	}
	read(fmt.Sprintf("/api/posts?scope=following&limit=100&before=%d", latest), &tail)
	foundQuote := false
	for _, p := range tail {
		if p.ID == source || p.ID == first || p.ID == latest || p.ID == stranger {
			t.Fatalf("duplicate quick repost/source in following tail: %d", p.ID)
		}
		foundQuote = foundQuote || p.ID == quote
	}
	if !foundQuote {
		t.Fatal("following lost quote")
	}
	// Saved posts retain their individual identities, unlike the home timeline.
	wantSaved := []int64{latest, quote, first, source}
	for _, id := range wantSaved {
		exec("INSERT INTO saved_posts(user_id,post_id) VALUES($1,$2)", users[0], id)
	}
	for _, limit := range []int{1, 2, 100} {
		t.Run(fmt.Sprintf("saved-repost-pagination/limit=%d", limit), func(t *testing.T) {
			var got []int64
			path := fmt.Sprintf("/api/posts?scope=saved&limit=%d", limit)
			for n := 0; ; n++ {
				if n > len(wantSaved) {
					t.Fatal("saved pagination did not terminate")
				}
				var page []post
				read(path, &page)
				if len(page) == 0 {
					break
				}
				if len(page) > limit {
					t.Fatalf("saved page exceeds limit: %d", len(page))
				}
				for _, p := range page {
					if !p.Saved || (p.ID != source && (p.OriginalPost == nil || p.OriginalPost.ID != source)) {
						t.Fatalf("saved identity/attribution changed for %d", p.ID)
					}
					if p.ID == quote && (p.RepostKind != "quote" || p.Content != "my opinion") {
						t.Fatal("saved quote content changed")
					}
					got = append(got, p.ID)
				}
				path = fmt.Sprintf("/api/posts?scope=saved&limit=%d&before=%d", limit, page[len(page)-1].ID)
			}
			if !slices.Equal(got, wantSaved) {
				t.Fatalf("saved ids/order: got %v, want %v", got, wantSaved)
			}
		})
	}
	exec("DELETE FROM saved_posts WHERE user_id=$1", users[0])
	// Report feedback stays personal and is applied before the page limit.
	exec("INSERT INTO feed_reports(reporter_id,target_type,target_id,reason) VALUES($1,'post',$2,'spam test')", users[0], source)
	if page := ranked(""); len(page.Posts) != 1 || page.Posts[0].ID != normal {
		t.Fatalf("reported original resurfaced or displaced eligible content: %+v", page)
	}
	var afterReport []post
	read("/api/posts?scope=following&limit=100", &afterReport)
	for _, p := range afterReport {
		if p.ID == source || p.OriginalPost != nil && p.OriginalPost.ID == source {
			t.Fatal("reported original in following")
		}
	}
	exec("UPDATE feed_reports SET status='dismissed' WHERE reporter_id=$1 AND target_type='post' AND target_id=$2", users[0], source)
	if page := ranked(""); len(page.Posts) != 1 || page.Posts[0].ID != latest {
		t.Fatal("dismissed report still hiding content")
	}
	// Muting the original topic must also hide the friend reposts.
	exec("UPDATE topic_preferences SET preference='mute' WHERE user_id=$1 AND topic_key='du lịch'", users[0])
	var muted rankedFeedPage
	read("/api/posts?ranked=1&limit=100", &muted)
	for _, p := range muted.Posts {
		if p.ID == source || p.OriginalPost != nil && p.OriginalPost.ID == source {
			t.Fatalf("muted original resurfaced through repost: %d", p.ID)
		}
	}
	exec("DELETE FROM topic_preferences WHERE user_id=$1 AND topic_key='du lịch'", users[0])
	own := repost(users[0], "quick", "", time.Second)
	if page := ranked(""); len(page.Posts) != 1 || page.Posts[0].ID != own {
		t.Fatalf("own fresh repost should be visible at the head: %+v", page)
	}
	exec("DELETE FROM posts WHERE id=$1", own)
	exec("DELETE FROM posts WHERE id=$1", latest)
	if page := ranked(""); len(page.Posts) != 1 || page.Posts[0].ID != quote {
		t.Fatalf("undo must restore the next eligible activity: %+v", page)
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[3], users[0])
	var blocked rankedFeedPage
	read("/api/posts?ranked=1&limit=100", &blocked)
	for _, p := range blocked.Posts {
		if p.ID == source || p.OriginalPost != nil && p.OriginalPost.ID == source {
			t.Fatalf("blocked original resurfaced through repost: %d", p.ID)
		}
	}
}
