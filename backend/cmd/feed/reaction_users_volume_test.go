package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"slices"
	"sort"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
)

type reactionVolumeFixture struct {
	*commentVolumeFixture
	commentID                   int64
	postHandler, commentHandler http.Handler
	users                       []reactionUser
	blocked                     map[int64]bool
}

func newReactionVolumeFixture(t testing.TB, n, contacts int) *reactionVolumeFixture {
	t.Helper()
	c := newCommentVolumeFixture(t, 1)
	f := &reactionVolumeFixture{commentVolumeFixture: c, blocked: map[int64]bool{}}
	ctx := context.Background()
	// Separate reaction targets avoid the comment model's preexisting likes.
	if err := f.db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'reaction volume','public') RETURNING id", f.owner).Scan(&f.post); err != nil {
		t.Fatal(err)
	}
	if err := f.db.QueryRow(ctx, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'reaction volume') RETURNING id", f.post, f.owner).Scan(&f.commentID); err != nil {
		t.Fatal(err)
	}
	prefix := fmt.Sprintf("rv_%d_", time.Now().UnixNano())
	rows, err := f.db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
 SELECT $1||i||'@example.invalid',$1||i,'!',$1||i FROM generate_series(1,$2::int)i RETURNING id,username,display_name`, prefix, n)
	if err != nil {
		t.Fatal(err)
	}
	var ids []int64
	for rows.Next() {
		var x reactionUser
		if err = rows.Scan(&x.UserID, &x.Username, &x.DisplayName); err != nil {
			rows.Close()
			t.Fatal(err)
		}
		f.users = append(f.users, x)
		ids = append(ids, x.UserID)
	}
	rows.Close()
	if err = rows.Err(); err != nil || len(ids) != n {
		t.Fatalf("seed users %d %v", len(ids), err)
	}
	t.Cleanup(func() {
		for chunk := range slices.Chunk(ids, 250) {
			if _, err := f.db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1::bigint[])", chunk); err != nil {
				t.Error(err)
			}
		}
	})
	slices.SortFunc(f.users, func(a, b reactionUser) int {
		if a.UserID < b.UserID {
			return -1
		}
		if a.UserID > b.UserID {
			return 1
		}
		return 0
	})
	slices.Sort(ids)
	exec := func(q string, args ...any) {
		t.Helper()
		if _, err := f.db.Exec(ctx, q, args...); err != nil {
			t.Fatal(err)
		}
	}
	exec(`INSERT INTO post_likes(post_id,user_id,emoji,created_at)
 SELECT $1,id,CASE WHEN id%2=0 THEN '❤️' ELSE '👍' END,'2026-01-01'::timestamptz+(id%7)*INTERVAL '1 second' FROM unnest($2::bigint[]) AS u(id)`, f.post, ids)
	exec("INSERT INTO comment_likes(comment_id,user_id) SELECT $1,id FROM unnest($2::bigint[]) AS u(id)", f.commentID, ids)
	exec("INSERT INTO post_likes(post_id,user_id,emoji,created_at) VALUES($1,$2,'❤️','2026-01-01'::timestamptz+($2::bigint%7)*INTERVAL '1 second')", f.post, f.viewer)
	exec("INSERT INTO comment_likes(comment_id,user_id) VALUES($1,$2)", f.commentID, f.viewer)
	var blocked []int64
	for i := range f.users {
		x := &f.users[i]
		x.Emoji = "👍"
		if x.UserID%2 == 0 {
			x.Emoji = "❤️"
		}
		zero := int64(0)
		x.MutualFriendsCount = &zero
		if i%11 == 0 {
			f.blocked[x.UserID] = true
			blocked = append(blocked, x.UserID)
		}
	}
	for chunk := range slices.Chunk(blocked, 100) {
		exec(`INSERT INTO user_blocks(blocker_id,blocked_id) SELECT CASE WHEN id%2=0 THEN $1::bigint ELSE id END, CASE WHEN id%2=0 THEN id ELSE $1::bigint END FROM unnest($2::bigint[]) AS u(id)`, f.viewer, chunk)
	}
	// A real common accepted contact, and selected participant edges.
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES(LEAST($1::bigint,$2::bigint),GREATEST($1::bigint,$2::bigint),$1,'accepted')", f.viewer, f.owner)
	var mutual []int64
	for i := range f.users {
		x := &f.users[i]
		if i%97 == 1 && !f.blocked[x.UserID] {
			one := int64(1)
			x.MutualFriendsCount = &one
			mutual = append(mutual, x.UserID)
		}
	}
	exec(`INSERT INTO friend_connections(user_low,user_high,requested_by,status)SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM unnest($2::bigint[]) AS u(id)`, f.owner, mutual)
	var self reactionUser
	if err = f.db.QueryRow(ctx, "SELECT id,username,display_name FROM users WHERE id=$1", f.viewer).Scan(&self.UserID, &self.Username, &self.DisplayName); err != nil {
		t.Fatal(err)
	}
	self.Emoji = "❤️"
	f.users = append(f.users, self)
	if contacts > 0 {
		(&previewVolumeFixture{db: f.db, viewer: f.viewer}).addUnrelatedContacts(t, contacts)
	}
	exec("ANALYZE post_likes; ANALYZE comment_likes; ANALYZE user_blocks; ANALYZE friend_connections; ANALYZE users")
	s := &server{db: f.db}
	f.postHandler = authx.Middleware("comment-volume", http.HandlerFunc(s.listPostReactionUsers))
	f.commentHandler = authx.Middleware("comment-volume", http.HandlerFunc(s.listCommentReactionUsers))
	return f
}

func (f *reactionVolumeFixture) getReactions(comment bool, query string) *httptest.ResponseRecorder {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	req := httptest.NewRequest("GET", "/api/reactions?"+query, nil).WithContext(ctx)
	req.SetPathValue("id", strconv.FormatInt(f.post, 10))
	req.SetPathValue("commentId", strconv.FormatInt(f.commentID, 10))
	req.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	h := f.postHandler
	if comment {
		h = f.commentHandler
	}
	h.ServeHTTP(w, req)
	return w
}

type reactionVolumePage struct {
	Items   []reactionUser `json:"items"`
	HasMore bool           `json:"hasMore"`
}

func (f *reactionVolumeFixture) expected(comment bool, emoji string, offset int) reactionVolumePage {
	items := []reactionUser{}
	for _, x := range f.users {
		if f.blocked[x.UserID] {
			continue
		}
		if comment {
			x.Emoji = "❤️"
		}
		if emoji != "" && emoji != x.Emoji {
			continue
		}
		items = append(items, x)
	}
	sort.Slice(items, func(i, j int) bool {
		a, b := items[i].UserID, items[j].UserID
		if !comment && a%7 != b%7 {
			return a%7 > b%7
		}
		return a > b
	})
	offset = min(offset, len(items))
	end := min(offset+50, len(items))
	return reactionVolumePage{Items: append([]reactionUser{}, items[offset:end]...), HasMore: end < len(items)}
}
func (f *reactionVolumeFixture) check(t testing.TB, comment bool, emoji string, offset int) {
	t.Helper()
	q := url.Values{"emoji": {emoji}, "offset": {strconv.Itoa(offset)}}
	w := f.getReactions(comment, q.Encode())
	if w.Code != 200 {
		t.Fatalf("comment=%v %s status %d: %s", comment, q, w.Code, w.Body.String())
	}
	var got reactionVolumePage
	if err := json.Unmarshal(w.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	want := f.expected(comment, emoji, offset)
	a, _ := json.Marshal(got)
	b, _ := json.Marshal(want)
	if string(a) != string(b) {
		t.Fatalf("comment=%v %s mismatch\ngot %s\nwant %s", comment, q, a, b)
	}
}

func TestReactionUsersVolumeIntegration(t *testing.T) {
	f := newReactionVolumeFixture(t, 12000, 5000)
	for _, comment := range []bool{false, true} {
		t.Run(fmt.Sprint(comment), func(t *testing.T) {
			for _, emoji := range []string{"", "❤️", "👍", "unknown"} {
				for _, offset := range []int{0, 49, 5000, 10000} {
					f.check(t, comment, emoji, offset)
				}
			}
			for _, q := range []string{"offset=-1", "offset=10001", "offset=no", "emoji=" + strings.Repeat("a", 33)} {
				if w := f.getReactions(comment, q); w.Code != 400 {
					t.Fatal(q, w.Code)
				}
			}
		})
	}
	ctx := context.Background()
	// A blocked author must hide the comment even when the post remains public.
	originalComment := f.commentID
	for blockedID := range f.blocked {
		if err := f.db.QueryRow(ctx, "INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'blocked author') RETURNING id", f.post, blockedID).Scan(&f.commentID); err != nil {
			t.Fatal(err)
		}
		if w := f.getReactions(true, ""); w.Code != 404 {
			t.Fatal("blocked author", w.Code)
		}
		break
	}
	f.commentID = originalComment
	if _, err := f.db.Exec(ctx, "UPDATE comments SET moderation_removed_at=NOW() WHERE id=$1", f.commentID); err != nil {
		t.Fatal(err)
	}
	if w := f.getReactions(true, ""); w.Code != 404 {
		t.Fatal("removed comment", w.Code)
	}
	if _, err := f.db.Exec(ctx, "UPDATE posts SET visibility='private' WHERE id=$1", f.post); err != nil {
		t.Fatal(err)
	}
	if w := f.getReactions(false, ""); w.Code != 404 {
		t.Fatal("private post", w.Code)
	}
}

func BenchmarkReactionUsersVolume(b *testing.B) {
	for _, tc := range []struct{ n, contacts int }{{100, 0}, {5000, 0}, {12000, 5000}} {
		b.Run(fmt.Sprintf("%d_%d", tc.n, tc.contacts), func(b *testing.B) {
			f := newReactionVolumeFixture(b, tc.n, tc.contacts)
			for _, comment := range []bool{false, true} {
				for _, offset := range []int{0, min(tc.n/2, 10000), min(tc.n-1, 10000)} {
					b.Run(fmt.Sprintf("comment=%v/offset=%d", comment, offset), func(b *testing.B) {
						q := fmt.Sprintf("offset=%d", offset)
						lat := make([]int64, b.N)
						f.trace.queries.Store(0)
						b.ReportAllocs()
						b.ResetTimer()
						for i := range lat {
							start := time.Now()
							w := f.getReactions(comment, q)
							lat[i] = time.Since(start).Nanoseconds()
							if w.Code != 200 {
								b.Fatalf("status %d %s", w.Code, w.Body.String())
							}
						}
						b.StopTimer()
						slices.Sort(lat)
						b.ReportMetric(float64(f.trace.queries.Load())/float64(b.N), "sql-queries/op")
						for _, q := range []int{50, 95, 99} {
							b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
						}
					})
				}
			}
		})
	}
}
