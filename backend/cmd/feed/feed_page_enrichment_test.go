package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestFeedPageEnrichmentParityIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	tracer := &feedReactionQueryTracer{}
	cfg.ConnConfig.Tracer = tracer
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	rowID := func(q string, args ...any) int64 {
		t.Helper()
		var id int64
		if err := db.QueryRow(ctx, q, args...).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}
	var users [5]int64
	for i := range users {
		name := fmt.Sprintf("pageparity_%d_%d", time.Now().UnixNano(), i)
		users[i] = rowID(`INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name)
		id := users[i]
		t.Cleanup(func() {
			if _, err := db.Exec(ctx, `DELETE FROM users WHERE id=$1`, id); err != nil {
				t.Error(err)
			}
		})
	}
	viewer, author, friend, blocked, blocker := users[0], users[1], users[2], users[3], users[4]
	exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')`, viewer, friend)
	exec(`INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)`, viewer, blocked, blocker)
	makePost := func(user int64, visibility string) int64 {
		return rowID(`INSERT INTO posts(user_id,content,visibility) VALUES($1,'enrichment fixture',$2) RETURNING id`, user, visibility)
	}
	root, ownPrivate, empty, hidden := makePost(author, "public"), makePost(viewer, "private"), makePost(friend, "public"), makePost(blocked, "public")
	makeRepost := func(user, source int64, kind string) int64 {
		content := "fixture quote"
		if kind == "quick" {
			content = ""
		}
		return rowID(`INSERT INTO posts(user_id,content,visibility,repost_of,repost_kind) VALUES($1,$4,'public',$2,$3) RETURNING id`, user, source, kind, content)
	}
	quote, quick, hiddenQuote := makeRepost(viewer, root, "quote"), makeRepost(viewer, root, "quick"), makeRepost(author, hidden, "quote")
	// Reposts from users blocked in either direction must not count.
	_ = makeRepost(blocked, root, "quote")
	_ = makeRepost(blocker, root, "quote")
	exec(`INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind,position) VALUES
 ($1,'fixture-b','b.jpg','image/jpeg',1,'image',2),($1,'fixture-a','a.jpg','image/jpeg',1,'image',1),($2,'fixture-hidden','secret.jpg','image/jpeg',1,'image',1)`, root, hidden)
	exec(`INSERT INTO post_thread_parts(post_id,position,content) VALUES($1,3,'third'),($1,2,'second')`, root)
	makeComment := func(user, postID int64, parent *int64) int64 {
		return rowID(`INSERT INTO comments(post_id,user_id,content,parent_id,created_at) VALUES($1,$2,'parity comment',$3,'2026-12-01T00:00:00Z') RETURNING id`, postID, user, parent)
	}
	_ = makeComment(friend, root, nil)
	latestFriend := makeComment(friend, root, nil)
	_ = makeComment(viewer, root, nil)
	_ = makeComment(author, root, nil)
	blockedParent := makeComment(blocked, root, nil)
	_ = makeComment(blocker, root, nil)
	_ = makeComment(friend, root, &latestFriend)
	_ = makeComment(author, root, &blockedParent)
	removed := makeComment(author, root, nil)
	exec(`UPDATE comments SET moderation_removed_at=NOW() WHERE id=$1`, removed)
	_ = makeComment(viewer, ownPrivate, nil)
	exec(`INSERT INTO comment_likes(comment_id,user_id) VALUES($1,$2),($1,$3)`, latestFriend, viewer, author)
	exec(`INSERT INTO post_likes(post_id,user_id,emoji) VALUES($1,$2,'👍'),($1,$3,'❤️')`, root, viewer, friend)
	s := &server{db: db}
	entries := []feedPageRow{
		{post: post{ID: root, Visibility: "public"}},
		{post: post{ID: ownPrivate, Visibility: "private"}},
		{post: post{ID: empty, Visibility: "public"}},
		{post: post{ID: quote, Visibility: "public"}, originalID: root},
		{post: post{ID: quick, Visibility: "public"}, originalID: root},
		{post: post{ID: hiddenQuote, Visibility: "public"}, originalID: hidden},
		{post: post{ID: -1, Visibility: "public"}, originalID: -1},
	}
	// Compare the exact JSON produced by single-item and batch enrichment,
	// including access changes between page selection and source lookup.
	for _, size := range []int{0, 1, 3, len(entries)} {
		for _, reverse := range []bool{false, true} {
			for _, preview := range []bool{false, true} {
				t.Run(fmt.Sprintf("size=%d/reverse=%t/preview=%t", size, reverse, preview), func(t *testing.T) {
					input := slices.Clone(entries[:size])
					if reverse {
						slices.Reverse(input)
					}
					r := httptest.NewRequest("GET", "/api/posts", nil)
					want := make([]post, 0, len(input))
					for _, entry := range input {
						p := entry.post
						if err := s.attachRepost(ctx, &p, entry.originalID, viewer); err != nil {
							if errors.Is(err, pgx.ErrNoRows) {
								continue
							}
							t.Fatal(err)
						}
						if err := s.attachPostReactions(ctx, &p, viewer); err != nil {
							t.Fatal(err)
						}
						if preview {
							if err := s.attachCommentPreview(r, &p, viewer); err != nil {
								t.Fatal(err)
							}
						} else {
							p.Comments = s.comments(r, p.ID, viewer)
						}
						p.Attachments = s.postAttachments(ctx, p.ID)
						if err := s.attachThreadParts(ctx, &p); err != nil {
							t.Fatal(err)
						}
						want = append(want, p)
					}
					tracer.queries.Store(0)
					if err := s.attachPageReposts(ctx, input, viewer); err != nil {
						t.Fatal(err)
					}
					items := make([]*post, 0, len(input))
					for i := range input {
						if input[i].originalID == 0 || input[i].OriginalPost != nil {
							items = append(items, &input[i].post)
						}
					}
					if err := s.attachPagePostReactions(ctx, items, viewer); err != nil {
						t.Fatal(err)
					}
					page := indexFeedPage(items)
					if err := s.attachPageComments(ctx, page, viewer, preview); err != nil {
						t.Fatal(err)
					}
					s.attachPageAttachments(ctx, items, page.ids)
					if err := s.attachPageThreadParts(ctx, page); err != nil {
						t.Fatal(err)
					}
					got := make([]post, 0, len(items))
					for _, p := range items {
						got = append(got, *p)
					}
					wantJSON, err := json.Marshal(want)
					if err != nil {
						t.Fatal(err)
					}
					gotJSON, err := json.Marshal(got)
					if err != nil {
						t.Fatal(err)
					}
					if string(gotJSON) != string(wantJSON) {
						t.Fatalf("batch and legacy response differ\ngot: %s\nwant: %s", gotJSON, wantJSON)
					}
					if q := tracer.queries.Load(); q > 7 || (size == 0 && q != 0) {
						t.Fatalf("enrichment query budget: %d for %d entries", q, size)
					}
				})
			}
		}
	}
	var authorName, viewerName string
	if err := db.QueryRow(ctx, `SELECT username FROM users WHERE id=$1`, author).Scan(&authorName); err != nil {
		t.Fatal(err)
	}
	if err := db.QueryRow(ctx, `SELECT username FROM users WHERE id=$1`, viewer).Scan(&viewerName); err != nil {
		t.Fatal(err)
	}
	token, err := authx.Sign("fixture-only", viewer, viewerName, viewerName)
	if err != nil {
		t.Fatal(err)
	}
	h := authx.Middleware("fixture-only", http.HandlerFunc(s.list))
	for _, tc := range []struct {
		path     string
		id, mine int64
		count    int
	}{
		{"/api/posts?author=" + authorName, root, quick, 2},
		{"/api/posts?scope=mine", ownPrivate, 0, 0},
	} {
		r := httptest.NewRequest(http.MethodGet, tc.path, nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		var got []post
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil {
			t.Fatalf("unexpected feed status=%d", w.Code)
		}
		found := false
		for _, p := range got {
			if p.ID == hiddenQuote {
				t.Fatal("blocked original was exposed")
			}
			if p.ID == tc.id {
				found = true
				if p.RepostCount != tc.count || p.MyRepostID != tc.mine {
					t.Fatalf("repost SQL counts: got %d/%d, want %d/%d", p.RepostCount, p.MyRepostID, tc.count, tc.mine)
				}
			}
		}
		if !found {
			t.Fatal("expected root missing from feed")
		}
	}
}
