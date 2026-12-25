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
	"sort"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type commentVolumeTrace struct {
	feedReactionQueryTracer
	capture    bool
	query      string
	args       []any
	countQuery string
	countArgs  []any
}

func (t *commentVolumeTrace) TraceQueryStart(ctx context.Context, c *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	if t.capture && strings.HasPrefix(d.SQL, "WITH RECURSIVE visible AS MATERIALIZED") {
		t.query = d.SQL
		t.args = slices.Clone(d.Args)
	}
	if t.capture && strings.HasPrefix(d.SQL, "WITH visible AS MATERIALIZED") {
		t.countQuery = d.SQL
		t.countArgs = slices.Clone(d.Args)
	}
	return t.feedReactionQueryTracer.TraceQueryStart(ctx, c, d)
}

type commentVolumeFixture struct {
	db                  *pgxpool.Pool
	trace               *commentVolumeTrace
	viewer, owner, post int64
	token               string
	handler             http.Handler
}

func newCommentVolumeFixture(t testing.TB, n int) *commentVolumeFixture {
	t.Helper()
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("disposable PostgreSQL required")
	}
	cfg, e := pgxpool.ParseConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") && cfg.ConnConfig.Database != "chatnet_it" {
		t.Fatal("requires test database")
	}
	trace := &commentVolumeTrace{}
	cfg.ConnConfig.Tracer = trace
	ctx := context.Background()
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	t.Cleanup(db.Close)
	if e = database.Migrate(ctx, db); e != nil {
		t.Fatal(e)
	}
	f := &commentVolumeFixture{db: db, trace: trace}
	users := make([]int64, 4)
	for i := range users {
		name := fmt.Sprintf("cv_%d_%d_%d", n, time.Now().UnixNano(), i)
		if e = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&users[i]); e != nil {
			t.Fatal(e)
		}
		id := users[i]
		t.Cleanup(func() {
			if _, e := db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id); e != nil {
				t.Error(e)
			}
		})
	}
	f.owner, f.viewer = users[0], users[1]
	f.token, e = authx.Sign("comment-volume", f.viewer, "viewer", "viewer")
	if e != nil {
		t.Fatal(e)
	}
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'fixture','public') RETURNING id", f.owner).Scan(&f.post); e != nil {
		t.Fatal(e)
	}
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", f.viewer, users[2], users[3])
	exec(`INSERT INTO comments(post_id,user_id,content,created_at,moderation_removed_at)
 SELECT $1,CASE WHEN i%17=0 THEN $3::bigint WHEN i%23=0 THEN $4::bigint ELSE $2::bigint END,'root '||i,
 '2026-01-01'::timestamptz+(i%7)*INTERVAL '1 second',CASE WHEN i%19=0 THEN '2026-01-02'::timestamptz END
 FROM generate_series(1,$5::int) i`, f.post, f.owner, users[2], users[3], n)
	exec(`INSERT INTO comments(post_id,user_id,content,parent_id,created_at,moderation_removed_at)
 SELECT $1,CASE WHEN id%13=0 THEN $3::bigint ELSE $2::bigint END,'reply',id,'2026-01-03'::timestamptz,
 CASE WHEN id%29=0 THEN '2026-01-04'::timestamptz END FROM comments WHERE post_id=$1 AND parent_id IS NULL ORDER BY id`, f.post, f.viewer, users[2])
	exec(`INSERT INTO comments(post_id,user_id,content,parent_id,created_at)
 SELECT $1,$2,'nested',id,'2026-01-04'::timestamptz FROM comments WHERE post_id=$1 AND parent_id IS NOT NULL AND id%3=0 ORDER BY id`, f.post, f.owner)
	// Add a bounded deep chain on the first visible root.
	var parent int64
	if e = db.QueryRow(ctx, "SELECT min(id) FROM comments WHERE post_id=$1 AND parent_id IS NULL AND user_id=$2 AND moderation_removed_at IS NULL", f.post, f.owner).Scan(&parent); e != nil {
		t.Fatal(e)
	}
	for range 12 {
		var id int64
		if e = db.QueryRow(ctx, "INSERT INTO comments(post_id,user_id,content,parent_id,created_at) VALUES($1,$2,'chain',$3,'2026-01-05') RETURNING id", f.post, f.owner, parent).Scan(&id); e != nil {
			t.Fatal(e)
		}
		parent = id
	}
	exec(`INSERT INTO comment_likes(comment_id,user_id)
 SELECT c.id,u.uid FROM comments c CROSS JOIN unnest($2::bigint[]) WITH ORDINALITY AS u(uid,ord)
 WHERE c.post_id=$1 AND c.id%(u.ord+2)=0`, f.post, users)
	// Large unrelated likes must not be included in the score or cause a global scan.
	var unrelated int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'unrelated','public') RETURNING id", f.owner).Scan(&unrelated); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO comments(post_id,user_id,content) SELECT $1,$2,'other' FROM generate_series(1,$3::int)", unrelated, f.owner, n)
	exec("INSERT INTO comment_likes(comment_id,user_id) SELECT id,$2 FROM comments WHERE post_id=$1", unrelated, f.viewer)
	exec("ANALYZE comments")
	exec("ANALYZE comment_likes")
	exec("ANALYZE user_blocks")
	s := &server{db: db}
	f.handler = authx.Middleware("comment-volume", http.HandlerFunc(s.listCommentPage))
	return f
}
func (f *commentVolumeFixture) get(q string) *httptest.ResponseRecorder {
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	req := httptest.NewRequest("GET", fmt.Sprintf("/api/posts/%d/comments?%s", f.post, q), nil).WithContext(ctx)
	req.SetPathValue("id", strconv.FormatInt(f.post, 10))
	req.Header.Set("Authorization", "Bearer "+f.token)
	w := httptest.NewRecorder()
	f.handler.ServeHTTP(w, req)
	return w
}
func (f *commentVolumeFixture) page(t testing.TB, q string) commentPage {
	t.Helper()
	w := f.get(q)
	if w.Code != 200 {
		t.Fatalf("page %s status %d: %s", q, w.Code, w.Body.String())
	}
	var p commentPage
	if e := json.Unmarshal(w.Body.Bytes(), &p); e != nil {
		t.Fatal(e)
	}
	return p
}

type commentVolumeModel struct {
	items   map[int64]comment
	roots   map[int64]int64
	rootIDs []int64
}

func (f *commentVolumeFixture) model(t testing.TB) commentVolumeModel {
	t.Helper()
	ctx := context.Background()
	rows, e := f.db.Query(ctx, `SELECT c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,c.user_id,c.moderation_removed_at IS NOT NULL
 FROM comments c JOIN users u ON u.id=c.user_id WHERE c.post_id=$1 ORDER BY c.id`, f.post)
	if e != nil {
		t.Fatal(e)
	}
	type entry struct {
		c       comment
		user    int64
		removed bool
	}
	var entries []entry
	for rows.Next() {
		var x entry
		if e = rows.Scan(&x.c.ID, &x.c.ParentID, &x.c.Author, &x.c.AuthorDisplayName, &x.c.Content, &x.c.CreatedAt, &x.c.UpdatedAt, &x.c.Attachments, &x.user, &x.removed); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		entries = append(entries, x)
	}
	rows.Close()
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
	blockRows, e := f.db.Query(ctx, "SELECT blocker_id,blocked_id FROM user_blocks WHERE blocker_id=$1 OR blocked_id=$1", f.viewer)
	if e != nil {
		t.Fatal(e)
	}
	blocked := map[int64]bool{}
	for blockRows.Next() {
		var a, b int64
		if e = blockRows.Scan(&a, &b); e != nil {
			blockRows.Close()
			t.Fatal(e)
		}
		if a == f.viewer {
			blocked[b] = true
		} else {
			blocked[a] = true
		}
	}
	blockRows.Close()
	if e = blockRows.Err(); e != nil {
		t.Fatal(e)
	}
	m := commentVolumeModel{items: map[int64]comment{}, roots: map[int64]int64{}}
	children, desc := map[int64]int{}, map[int64]int{}
	for _, x := range entries {
		if x.removed || blocked[x.user] {
			continue
		}
		c := x.c
		root := c.ID
		if c.ParentID != nil {
			if parentRoot, ok := m.roots[*c.ParentID]; ok {
				root = parentRoot
				children[*c.ParentID]++
			}
		}
		m.roots[c.ID] = root
		if root == c.ID {
			m.rootIDs = append(m.rootIDs, root)
		} else {
			desc[root]++
		}
		m.items[c.ID] = c
	}
	likes, e := f.db.Query(ctx, "SELECT l.comment_id,l.user_id FROM comment_likes l JOIN comments c ON c.id=l.comment_id WHERE c.post_id=$1", f.post)
	if e != nil {
		t.Fatal(e)
	}
	for likes.Next() {
		var id, user int64
		if e = likes.Scan(&id, &user); e != nil {
			likes.Close()
			t.Fatal(e)
		}
		if c, ok := m.items[id]; ok {
			c.Likes++
			c.Liked = c.Liked || user == f.viewer
			m.items[id] = c
		}
	}
	likes.Close()
	if e = likes.Err(); e != nil {
		t.Fatal(e)
	}
	for id, c := range m.items {
		direct, thread := children[id], desc[id]
		c.ReplyCount = &direct
		c.ThreadReplyCount = &thread
		m.items[id] = c
	}
	return m
}
func (m commentVolumeModel) ordered(mode string, root int64) []comment {
	out := []comment{}
	for id, c := range m.items {
		if root == 0 && m.roots[id] == id || root != 0 && m.roots[id] == root && id != root {
			out = append(out, c)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := out[i], out[j]
		if root != 0 {
			return a.ID < b.ID
		}
		if mode == "engagement" {
			as, bs := a.Likes+*a.ThreadReplyCount, b.Likes+*b.ThreadReplyCount
			if as != bs {
				return as > bs
			}
		}
		if !a.CreatedAt.Equal(b.CreatedAt) {
			if mode == "oldest" {
				return a.CreatedAt.Before(b.CreatedAt)
			}
			return a.CreatedAt.After(b.CreatedAt)
		}
		if mode == "oldest" {
			return a.ID < b.ID
		}
		return a.ID > b.ID
	})
	return out
}
func checkCommentVolumePage(t *testing.T, got commentPage, m commentVolumeModel, expected []comment, limit, offset int, root, focus int64, mode string) {
	t.Helper()
	end := min(len(expected), offset+limit)
	want := commentPage{Items: append([]comment{}, expected[offset:end]...), TotalCount: len(m.items), RootCount: len(m.rootIDs)}
	if end < len(expected) {
		want.HasMore = true
		c := expected[end-1]
		want.NextCursor = strconv.FormatInt(c.ID, 10)
		if root == 0 {
			want.NextCursor = fmt.Sprintf("%d.%d", c.CreatedAt.UnixMicro(), c.ID)
			if mode == "engagement" {
				want.NextCursor = fmt.Sprintf("%d.%s", c.Likes+*c.ThreadReplyCount, want.NextCursor)
			}
		}
	}
	if focus != 0 && root == 0 && m.roots[focus] == focus {
		c := m.items[focus]
		want.Focused = &c
	}
	// Canonical JSON compares every response field, not just IDs or counts.
	a, _ := json.Marshal(got)
	b, _ := json.Marshal(want)
	if string(a) != string(b) {
		t.Fatalf("page mismatch mode=%s root=%d offset=%d\ngot %s\nwant %s", mode, root, offset, a, b)
	}
}
func TestCommentVolumeOracleIntegration(t *testing.T) {
	f := newCommentVolumeFixture(t, 160)
	m := f.model(t)
	if len(m.rootIDs) == 0 || len(m.items) <= len(m.rootIDs) {
		t.Fatal("fixture lacks threads")
	}
	promoted := 0
	for _, id := range m.rootIDs {
		if m.items[id].ParentID != nil {
			promoted++
		}
	}
	if promoted == 0 {
		t.Fatal("fixture lacks promoted roots")
	}
	for _, mode := range []string{"newest", "oldest", "engagement"} {
		for _, limit := range []int{1, 17, 50} {
			t.Run(fmt.Sprintf("%s/%d", mode, limit), func(t *testing.T) {
				want := m.ordered(mode, 0)
				cursor := ""
				focus := m.rootIDs[0]
				for offset := 0; offset < len(want); offset += limit {
					q := url.Values{"sort": {mode}, "limit": {strconv.Itoa(limit)}, "focus": {strconv.FormatInt(focus, 10)}}
					if cursor != "" {
						q.Set("cursor", cursor)
					}
					page := f.page(t, q.Encode())
					checkCommentVolumePage(t, page, m, want, limit, offset, 0, focus, mode)
					cursor = page.NextCursor
				}
			})
		}
	}
	for _, root := range []int64{m.rootIDs[0], m.rootIDs[len(m.rootIDs)-1], -1} {
		if root < 0 {
			root = f.post + 99999999
		}
		want := m.ordered("newest", root)
		cursor := ""
		for offset := 0; offset == 0 || offset < len(want); offset += 3 {
			q := url.Values{"sort": {"engagement"}, "limit": {"3"}, "root": {strconv.FormatInt(root, 10)}, "focus": {strconv.FormatInt(m.rootIDs[0], 10)}}
			if cursor != "" {
				q.Set("cursor", cursor)
			}
			page := f.page(t, q.Encode())
			checkCommentVolumePage(t, page, m, want, 3, offset, root, m.rootIDs[0], "engagement")
			cursor = page.NextCursor
		}
	}
	if _, e := f.db.Exec(context.Background(), "UPDATE posts SET visibility='private' WHERE id=$1", f.post); e != nil {
		t.Fatal(e)
	}
	if w := f.get("sort=engagement"); w.Code != 404 {
		t.Fatalf("private status %d", w.Code)
	}
}
func TestCommentVolumeLargeOracleIntegration(t *testing.T) {
	f := newCommentVolumeFixture(t, 2000)
	m := f.model(t)
	var focus int64
	for _, id := range m.rootIDs {
		if m.items[id].ParentID != nil {
			focus = id
			break
		}
	}
	if focus == 0 || len(m.items) < 4000 {
		t.Fatal("large fixture lacks promoted roots or replies")
	}
	for _, mode := range []string{"newest", "oldest", "engagement"} {
		t.Run(mode, func(t *testing.T) {
			want := m.ordered(mode, 0)
			cursor := ""
			for offset := 0; offset < 150; offset += 50 {
				q := url.Values{"sort": {mode}, "limit": {"50"}, "focus": {strconv.FormatInt(focus, 10)}}
				if cursor != "" {
					q.Set("cursor", cursor)
				}
				page := f.page(t, q.Encode())
				checkCommentVolumePage(t, page, m, want, 50, offset, 0, focus, mode)
				cursor = page.NextCursor
			}
		})
	}
	// Focus of a hidden or nonroot comment must never elevate it into a root.
	for id, root := range m.roots {
		if id != root {
			page := f.page(t, fmt.Sprintf("sort=engagement&limit=1&focus=%d", id))
			checkCommentVolumePage(t, page, m, m.ordered("engagement", 0), 1, 0, 0, id, "engagement")
			break
		}
	}
	// All hidden comments, an empty tree, then an inaccessible post.
	if _, e := f.db.Exec(context.Background(), "UPDATE comments SET moderation_removed_at=NOW() WHERE post_id=$1", f.post); e != nil {
		t.Fatal(e)
	}
	empty := f.model(t)
	page := f.page(t, fmt.Sprintf("sort=engagement&focus=%d", focus))
	checkCommentVolumePage(t, page, empty, []comment{}, 10, 0, 0, focus, "engagement")
	if _, e := f.db.Exec(context.Background(), "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", f.owner, f.viewer); e != nil {
		t.Fatal(e)
	}
	if w := f.get("sort=engagement"); w.Code != 404 {
		t.Fatalf("blocked owner status %d", w.Code)
	}
}

func BenchmarkCommentVolume(b *testing.B) {
	for _, n := range []int{10, 500, 2000, 5000} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			f := newCommentVolumeFixture(b, n)
			for _, mode := range []string{"newest", "engagement"} {
				b.Run(mode, func(b *testing.B) {
					query := "limit=50&sort=" + mode
					lat := make([]int64, b.N)
					f.trace.queries.Store(0)
					b.ReportAllocs()
					b.ResetTimer()
					for i := range lat {
						start := time.Now()
						w := f.get(query)
						lat[i] = time.Since(start).Nanoseconds()
						if w.Code != 200 {
							b.Fatalf("status %d: %s", w.Code, w.Body.String())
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
		})
	}
}
func TestCommentVolumeExplainIntegration(t *testing.T) {
	f := newCommentVolumeFixture(t, 2000)
	f.trace.capture = true
	f.page(t, "sort=engagement&limit=50")
	f.trace.capture = false
	if f.trace.query == "" {
		t.Fatal("missing actual statement")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	rows, e := f.db.Query(ctx, "EXPLAIN (ANALYZE,BUFFERS) "+f.trace.query, f.trace.args...)
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	for rows.Next() {
		var l string
		if e = rows.Scan(&l); e != nil {
			t.Fatal(e)
		}
		t.Log(l)
	}
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
}

func BenchmarkCommentVolumeReplies(b *testing.B) {
	for _, n := range []int{10, 500, 2000} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			f := newCommentVolumeFixture(b, n)
			m := f.model(b)
			var root int64
			maxReplies := -1
			for _, id := range m.rootIDs {
				if *m.items[id].ThreadReplyCount > maxReplies {
					root, maxReplies = id, *m.items[id].ThreadReplyCount
				}
			}
			query := fmt.Sprintf("limit=50&root=%d", root)
			lat := make([]int64, b.N)
			f.trace.queries.Store(0)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				start := time.Now()
				w := f.get(query)
				lat[i] = time.Since(start).Nanoseconds()
				if w.Code != 200 {
					b.Fatalf("status %d: %s", w.Code, w.Body.String())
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

// A large unrelated graph must not change visibility, counts, or thread ordering.
func TestCommentVolumeDenseContactsIntegration(t *testing.T) {
	f := newCommentVolumeFixture(t, 2000)
	(&previewVolumeFixture{db: f.db, viewer: f.viewer}).addUnrelatedContacts(t, 5000)
	m := f.model(t)
	var focus int64
	for _, id := range m.rootIDs {
		if m.items[id].ParentID != nil {
			focus = id
			break
		}
	}
	if focus == 0 || len(m.items) < 4000 {
		t.Fatal("fixture lacks promoted roots or replies")
	}
	for _, mode := range []string{"newest", "oldest", "engagement"} {
		t.Run(mode, func(t *testing.T) {
			want := m.ordered(mode, 0)
			cursor := ""
			for offset := 0; offset < 100; offset += 50 {
				q := url.Values{"sort": {mode}, "limit": {"50"}, "focus": {strconv.FormatInt(focus, 10)}}
				if cursor != "" {
					q.Set("cursor", cursor)
				}
				f.trace.capture = true
				start := time.Now()
				page := f.page(t, q.Encode())
				f.trace.capture = false
				t.Logf("page latency %s", time.Since(start))
				checkCommentVolumePage(t, page, m, want, 50, offset, 0, focus, mode)
				cursor = page.NextCursor
			}
		})
	}
	// Repeat after the prepared statement is warm: the generic plan must
	// preserve the same results as the first execution.
	for range 8 {
		page := f.page(t, "sort=engagement&limit=50")
		checkCommentVolumePage(t, page, m, m.ordered("engagement", 0), 50, 0, 0, 0, "engagement")
	}
	root := m.rootIDs[0]
	page := f.page(t, fmt.Sprintf("root=%d&limit=50", root))
	checkCommentVolumePage(t, page, m, m.ordered("newest", root), 50, 0, root, 0, "newest")
	for _, q := range []struct {
		name, sql string
		args      []any
	}{{"count", f.trace.countQuery, f.trace.countArgs}, {"page", f.trace.query, f.trace.args}} {
		if q.sql == "" {
			t.Fatal("missing captured query", q.name)
		}
		ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
		rows, e := f.db.Query(ctx, "EXPLAIN (ANALYZE,BUFFERS) "+q.sql, q.args...)
		if e != nil {
			cancel()
			t.Fatal(e)
		}
		for rows.Next() {
			var line string
			if e = rows.Scan(&line); e != nil {
				rows.Close()
				cancel()
				t.Fatal(e)
			}
			t.Log(q.name, line)
		}
		e = rows.Err()
		rows.Close()
		cancel()
		if e != nil {
			t.Fatal(e)
		}
	}
	if _, e := f.db.Exec(context.Background(), "UPDATE posts SET visibility='private' WHERE id=$1", f.post); e != nil {
		t.Fatal(e)
	}
	if w := f.get("sort=engagement"); w.Code != 404 {
		t.Fatalf("private status %d", w.Code)
	}
}

func BenchmarkCommentVolumeDense(b *testing.B) {
	for _, n := range []int{500, 2000} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			f := newCommentVolumeFixture(b, n)
			(&previewVolumeFixture{db: f.db, viewer: f.viewer}).addUnrelatedContacts(b, 5000)
			for _, mode := range []string{"newest", "engagement", "replies"} {
				b.Run(mode, func(b *testing.B) {
					query := "limit=50&sort=" + mode
					if mode == "replies" {
						query = fmt.Sprintf("limit=50&root=%d", f.model(b).rootIDs[0])
					}
					lat := make([]int64, b.N)
					f.trace.queries.Store(0)
					b.ReportAllocs()
					b.ResetTimer()
					for i := range lat {
						start := time.Now()
						w := f.get(query)
						lat[i] = time.Since(start).Nanoseconds()
						if w.Code != 200 {
							b.Fatalf("status %d: %s", w.Code, w.Body.String())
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
		})
	}
}
