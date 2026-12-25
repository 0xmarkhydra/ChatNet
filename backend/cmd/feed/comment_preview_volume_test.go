package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/database"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type previewVolumeTrace struct {
	feedReactionQueryTracer
	capture bool
	query   string
	args    []any
}

func (t *previewVolumeTrace) TraceQueryStart(ctx context.Context, c *pgx.Conn, d pgx.TraceQueryStartData) context.Context {
	if t.capture && strings.HasPrefix(d.SQL, "WITH visible AS MATERIALIZED") {
		t.query = d.SQL
		t.args = slices.Clone(d.Args)
	}
	return t.feedReactionQueryTracer.TraceQueryStart(ctx, c, d)
}

type previewVolumeFixture struct {
	db     *pgxpool.Pool
	trace  *previewVolumeTrace
	s      *server
	viewer int64
	posts  []int64
}

func newPreviewVolumeFixture(t testing.TB, n, roots int) *previewVolumeFixture {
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
	trace := &previewVolumeTrace{}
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
	f := &previewVolumeFixture{db: db, trace: trace, s: &server{db: db}}
	users := make([]int64, 7)
	for i := range users {
		name := fmt.Sprintf("pv_%d_%d_%d", n, time.Now().UnixNano(), i)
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
	f.viewer = users[1]
	exec := func(q string, args ...any) {
		t.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			t.Fatal(e)
		}
	}
	exec("INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted'),($2,$3,$3,'accepted'),($2,$4,$4,'pending'),($2,$5,$5,'accepted')", users[0], f.viewer, users[2], users[4], users[5])
	exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", f.viewer, users[5], users[6])
	rows, e := db.Query(ctx, "INSERT INTO posts(user_id,content,visibility) SELECT $1,'preview fixture','public' FROM generate_series(1,$2::int) RETURNING id", users[3], n+2)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		f.posts = append(f.posts, id)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(f.posts) != n+2 {
		t.Fatalf("post fixture %d: %v", len(f.posts), e)
	}
	exec(`INSERT INTO comments(post_id,user_id,content,created_at,moderation_removed_at)
 SELECT p.id,($2::bigint[])[(i%7)+1],'root '||i,'2026-01-01'::timestamptz+(i%4)*INTERVAL '1 second',CASE WHEN i%11=0 THEN '2026-02-01'::timestamptz END
 FROM unnest($1::bigint[]) AS p(id) CROSS JOIN generate_series(1,$3::int) i ORDER BY p.id,i`, f.posts[:n], users, roots)
	exec(`INSERT INTO comments(post_id,user_id,content,parent_id,created_at,moderation_removed_at)
 SELECT c.post_id,($2::bigint[])[(c.id%7)+1],'reply',c.id,'2026-01-03'::timestamptz,CASE WHEN c.id%17=0 THEN '2026-02-01'::timestamptz END
 FROM comments c WHERE c.post_id=ANY($1::bigint[]) AND c.parent_id IS NULL ORDER BY c.id`, f.posts[:n], users)
	exec(`INSERT INTO comments(post_id,user_id,content,parent_id,created_at)
 SELECT c.post_id,$2,'nested',c.id,'2026-01-04'::timestamptz FROM comments c WHERE c.post_id=ANY($1::bigint[]) AND c.parent_id IS NOT NULL AND c.id%3=0 ORDER BY c.id`, f.posts[:n], users[3])
	// Last two posts exercise truly empty and entirely invisible previews.
	exec("INSERT INTO comments(post_id,user_id,content) VALUES($1,$2,'hidden'),($1,$3,'reverse hidden')", f.posts[n+1], users[5], users[6])
	exec(`INSERT INTO comment_likes(comment_id,user_id)
 SELECT c.id,u.uid FROM comments c CROSS JOIN unnest($2::bigint[]) WITH ORDINALITY AS u(uid,ord)
 WHERE c.post_id=ANY($1::bigint[]) AND c.id%(u.ord+2)=0`, f.posts, users)
	// An unrelated post contains substantial likes, but is not part of the requested page.
	var other int64
	if e = db.QueryRow(ctx, "INSERT INTO posts(user_id,content,visibility) VALUES($1,'unrelated','public') RETURNING id", users[3]).Scan(&other); e != nil {
		t.Fatal(e)
	}
	exec("INSERT INTO comments(post_id,user_id,content) SELECT $1,$2,'unrelated' FROM generate_series(1,$3::int)", other, users[3], max(roots, n*roots/2))
	exec("INSERT INTO comment_likes(comment_id,user_id) SELECT id,$2 FROM comments WHERE post_id=$1", other, f.viewer)
	exec("ANALYZE comments")
	exec("ANALYZE comment_likes")
	exec("ANALYZE friend_connections")
	exec("ANALYZE user_blocks")
	return f
}

func (f *previewVolumeFixture) input(ids []int64) []*post {
	p := make([]*post, len(ids))
	for i, id := range ids {
		p[i] = &post{ID: id}
	}
	return p
}

func (f *previewVolumeFixture) expected(t testing.TB, preview bool) map[int64]post {
	t.Helper()
	ctx := context.Background()
	blocked, friends := map[int64]bool{}, map[int64]bool{}
	rows, e := f.db.Query(ctx, "SELECT blocker_id,blocked_id FROM user_blocks WHERE blocker_id=$1 OR blocked_id=$1", f.viewer)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var a, b int64
		if e = rows.Scan(&a, &b); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		if a == f.viewer {
			blocked[b] = true
		} else {
			blocked[a] = true
		}
	}
	rows.Close()
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
	rows, e = f.db.Query(ctx, "SELECT user_low,user_high,status FROM friend_connections WHERE user_low=$1 OR user_high=$1", f.viewer)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var a, b int64
		var status string
		if e = rows.Scan(&a, &b, &status); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		if status == "accepted" {
			if a == f.viewer {
				friends[b] = true
			} else {
				friends[a] = true
			}
		}
	}
	rows.Close()
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
	type entry struct {
		c          comment
		post, user int64
	}
	entries := map[int64]entry{}
	byPost := map[int64][]int64{}
	rows, e = f.db.Query(ctx, `SELECT c.post_id,c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,c.user_id,c.moderation_removed_at IS NOT NULL
 FROM comments c JOIN users u ON u.id=c.user_id WHERE c.post_id=ANY($1::bigint[]) ORDER BY c.id`, f.posts)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var x entry
		var hidden bool
		if e = rows.Scan(&x.post, &x.c.ID, &x.c.ParentID, &x.c.Author, &x.c.AuthorDisplayName, &x.c.Content, &x.c.CreatedAt, &x.c.UpdatedAt, &x.c.Attachments, &x.user, &hidden); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		if !hidden && !blocked[x.user] {
			entries[x.c.ID] = x
			byPost[x.post] = append(byPost[x.post], x.c.ID)
		}
	}
	rows.Close()
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
	rows, e = f.db.Query(ctx, "SELECT l.comment_id,l.user_id FROM comment_likes l JOIN comments c ON c.id=l.comment_id WHERE c.post_id=ANY($1::bigint[])", f.posts)
	if e != nil {
		t.Fatal(e)
	}
	for rows.Next() {
		var id, uid int64
		if e = rows.Scan(&id, &uid); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		if x, ok := entries[id]; ok {
			x.c.Likes++
			x.c.Liked = x.c.Liked || uid == f.viewer
			entries[id] = x
		}
	}
	rows.Close()
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
	out := map[int64]post{}
	promoted := 0
	for _, id := range f.posts {
		p := post{ID: id, Comments: []comment{}}
		if !preview {
			for _, cid := range byPost[id] {
				p.Comments = append(p.Comments, entries[cid].c)
			}
			out[id] = p
			continue
		}
		count := len(byPost[id])
		p.CommentCount = &count
		children := map[int64]int{}
		var best [3]int64
		for _, cid := range byPost[id] {
			x := entries[cid]
			if x.c.ParentID != nil {
				if parent, ok := entries[*x.c.ParentID]; ok && parent.post == id {
					children[parent.c.ID]++
					continue
				}
				promoted++
			}
			cat := 2
			if x.user == f.viewer {
				cat = 1
			} else if friends[x.user] {
				cat = 0
			}
			old := entries[best[cat]].c
			if best[cat] == 0 || x.c.CreatedAt.After(old.CreatedAt) || x.c.CreatedAt.Equal(old.CreatedAt) && x.c.ID > old.ID {
				best[cat] = cid
			}
		}
		for _, cid := range best {
			if cid != 0 {
				c := entries[cid].c
				n := children[cid]
				c.ReplyCount = &n
				c.ThreadReplyCount = &n
				p.Comments = append(p.Comments, c)
			}
		}
		sort.Slice(p.Comments, func(i, j int) bool { return p.Comments[i].ID < p.Comments[j].ID })
		out[id] = p
	}
	if preview && promoted == 0 {
		t.Fatal("fixture lacks promoted roots")
	}
	return out
}

func checkPreviewVolume(t *testing.T, got []*post, want map[int64]post) {
	t.Helper()
	for _, p := range got {
		a, _ := json.Marshal(p)
		b, _ := json.Marshal(want[p.ID])
		if string(a) != string(b) {
			t.Fatalf("preview %d mismatch\ngot %s\nwant %s", p.ID, a, b)
		}
	}
}

func TestCommentPreviewVolumeOracleIntegration(t *testing.T) {
	f := newPreviewVolumeFixture(t, 20, 40)
	if _, e := f.db.Exec(context.Background(), `INSERT INTO user_blocks(blocker_id,blocked_id)
	SELECT blocked_id,blocker_id FROM user_blocks WHERE blocker_id=$1 ORDER BY blocked_id LIMIT 1 ON CONFLICT DO NOTHING`, f.viewer); e != nil {
		t.Fatal(e)
	}
	want := f.expected(t, true)
	// Every branch uses independent raw-row model, rather than comparing only the two SQL paths.
	for _, size := range []int{0, 1, 10, len(f.posts)} {
		for _, reverse := range []bool{false, true} {
			t.Run(fmt.Sprintf("%d/reverse=%v", size, reverse), func(t *testing.T) {
				ids := slices.Clone(f.posts[:size])
				if reverse {
					slices.Reverse(ids)
				}
				p := f.input(ids)
				f.trace.queries.Store(0)
				if e := f.s.attachPageComments(context.Background(), indexFeedPage(p), f.viewer, true); e != nil {
					t.Fatal(e)
				}
				checkPreviewVolume(t, p, want)
				if q := f.trace.queries.Load(); size > 0 && q != 1 || size == 0 && q != 0 {
					t.Fatalf("query budget %d", q)
				}
			})
		}
	}
	for _, id := range f.posts {
		p := &post{ID: id}
		r := httptest.NewRequest("GET", "/api/posts", nil)
		f.trace.queries.Store(0)
		if e := f.s.attachCommentPreview(r, p, f.viewer); e != nil {
			t.Fatal(e)
		}
		if q := f.trace.queries.Load(); q != 1 {
			t.Fatalf("single preview queries %d", q)
		}
		checkPreviewVolume(t, []*post{p}, want)
	}
	empty := f.input(f.posts[len(f.posts)-2:])
	f.trace.queries.Store(0)
	if e := f.s.attachPageComments(context.Background(), indexFeedPage(empty), f.viewer, true); e != nil {
		t.Fatal(e)
	}
	checkPreviewVolume(t, empty, want)
	if q := f.trace.queries.Load(); q != 1 {
		t.Fatalf("empty page query count %d", q)
	}
	p := f.input(f.posts)
	if e := f.s.attachPageComments(context.Background(), indexFeedPage(p), f.viewer, false); e != nil {
		t.Fatal(e)
	}
	checkPreviewVolume(t, p, f.expected(t, false))
}

func TestCommentPreviewLargeOracleIntegration(t *testing.T) {
	f := newPreviewVolumeFixture(t, 100, 100)
	want := f.expected(t, true)
	p := f.input(f.posts)
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	f.trace.capture = true
	if e := f.s.attachPageComments(ctx, indexFeedPage(p), f.viewer, true); e != nil {
		t.Fatal(e)
	}
	f.trace.capture = false
	checkPreviewVolume(t, p, want)
	if f.trace.query == "" {
		t.Fatal("missing plan query")
	}
	rows, e := f.db.Query(ctx, "EXPLAIN (ANALYZE,BUFFERS) "+f.trace.query, f.trace.args...)
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	for rows.Next() {
		var line string
		if e = rows.Scan(&line); e != nil {
			t.Fatal(e)
		}
		t.Log(line)
	}
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}
}

func BenchmarkCommentPreviewVolume(b *testing.B) {
	for _, tc := range []struct{ posts, roots int }{{1, 10}, {10, 20}, {100, 1}, {50, 100}, {100, 100}, {100, 200}} {
		b.Run(fmt.Sprintf("%d-%d", tc.posts, tc.roots), func(b *testing.B) {
			f := newPreviewVolumeFixture(b, tc.posts, tc.roots)
			lat := make([]int64, b.N)
			f.trace.queries.Store(0)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				start := time.Now()
				ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
				p := f.input(f.posts)
				e := f.s.attachPageComments(ctx, indexFeedPage(p), f.viewer, true)
				cancel()
				lat[i] = time.Since(start).Nanoseconds()
				if e != nil {
					b.Fatal(e)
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

func BenchmarkCommentPreviewSingle(b *testing.B) {
	for _, n := range []int{10, 100, 2000} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			f := newPreviewVolumeFixture(b, 1, n)
			lat := make([]int64, b.N)
			f.trace.queries.Store(0)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				start := time.Now()
				ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
				p := &post{ID: f.posts[0]}
				r := httptest.NewRequest("GET", "/api/posts", nil).WithContext(ctx)
				e := f.s.attachCommentPreview(r, p, f.viewer)
				cancel()
				lat[i] = time.Since(start).Nanoseconds()
				if e != nil {
					b.Fatal(e)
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

// Populate contacts that never comment on the requested page, including both
// directions of blocking. This distinguishes a bounded author lookup from a
// scan/materialization of the viewer's entire social graph.
func (f *previewVolumeFixture) addUnrelatedContacts(t testing.TB, n int) {
	t.Helper()
	ctx := context.Background()
	prefix := fmt.Sprintf("pvd_%d_", time.Now().UnixNano())
	rows, e := f.db.Query(ctx, `INSERT INTO users(email,username,password_hash,display_name)
	SELECT $1||i||'@example.invalid',$1||i,'!',$1||i FROM generate_series(1,$2::int)i RETURNING id`, prefix, n*2)
	if e != nil {
		t.Fatal(e)
	}
	var ids []int64
	for rows.Next() {
		var id int64
		if e = rows.Scan(&id); e != nil {
			rows.Close()
			t.Fatal(e)
		}
		ids = append(ids, id)
	}
	rows.Close()
	if e = rows.Err(); e != nil || len(ids) != n*2 {
		t.Fatalf("contacts %d: %v", len(ids), e)
	}
	t.Cleanup(func() {
		for chunk := range slices.Chunk(ids, 250) {
			if _, e := f.db.Exec(context.Background(), "DELETE FROM users WHERE id=ANY($1::bigint[])", chunk); e != nil {
				t.Error(e)
			}
		}
	})
	if _, e = f.db.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status)
	SELECT LEAST($1::bigint,id),GREATEST($1::bigint,id),$1,'accepted' FROM unnest($2::bigint[]) AS ids(id)`, f.viewer, ids[:n]); e != nil {
		t.Fatal(e)
	}
	// Block triggers acquire per-pair transaction locks. Seed bounded
	// batches rather than increasing the test database's shared lock budget.
	for chunk := range slices.Chunk(ids[n:], 100) {
		if _, e = f.db.Exec(ctx, `INSERT INTO user_blocks(blocker_id,blocked_id)
		SELECT CASE WHEN ord%2=0 THEN $1::bigint ELSE id END, CASE WHEN ord%2=0 THEN id ELSE $1::bigint END
		FROM unnest($2::bigint[]) WITH ORDINALITY AS ids(id,ord)`, f.viewer, chunk); e != nil {
			t.Fatalf("seed blocks: %v", e)
		}
	}
	if _, e = f.db.Exec(ctx, "ANALYZE friend_connections; ANALYZE user_blocks"); e != nil {
		t.Fatal(e)
	}
}
func TestCommentPreviewDenseContactsIntegration(t *testing.T) {
	f := newPreviewVolumeFixture(t, 50, 100)
	f.addUnrelatedContacts(t, 5000)
	want := f.expected(t, true)
	p := f.input(f.posts)
	f.trace.capture = true
	if e := f.s.attachPageComments(context.Background(), indexFeedPage(p), f.viewer, true); e != nil {
		t.Fatal(e)
	}
	f.trace.capture = false
	checkPreviewVolume(t, p, want)
	single := &post{ID: f.posts[0]}
	if e := f.s.attachCommentPreview(httptest.NewRequest("GET", "/api/posts", nil), single, f.viewer); e != nil {
		t.Fatal(e)
	}
	checkPreviewVolume(t, []*post{single}, want)
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if f.trace.query == "" {
		t.Fatal("missing dense query")
	}
	rows, e := f.db.Query(ctx, "EXPLAIN (ANALYZE,BUFFERS) "+f.trace.query, f.trace.args...)
	if e != nil {
		t.Fatal(e)
	}
	defer rows.Close()
	for rows.Next() {
		var line string
		if e = rows.Scan(&line); e != nil {
			t.Fatal(e)
		}
		t.Log(line)
	}
	if e = rows.Err(); e != nil {
		t.Fatal(e)
	}

}

// Construct each costly social graph once in the parent benchmark, so
// Go's child calibration does not repeat fixture creation and deletion.
func benchmarkCommentPreviewDense(b *testing.B, posts, roots int) {
	f := newPreviewVolumeFixture(b, posts, roots)
	f.addUnrelatedContacts(b, 5000)
	b.Run("attach", func(b *testing.B) {
		lat := make([]int64, b.N)
		f.trace.queries.Store(0)
		b.ReportAllocs()
		b.ResetTimer()
		for i := range lat {
			start := time.Now()
			ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
			p := f.input(f.posts)
			e := f.s.attachPageComments(ctx, indexFeedPage(p), f.viewer, true)
			cancel()
			lat[i] = time.Since(start).Nanoseconds()
			if e != nil {
				b.Fatal(e)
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
func BenchmarkCommentPreviewDenseSmall(b *testing.B) { benchmarkCommentPreviewDense(b, 1, 10) }
func BenchmarkCommentPreviewDenseLarge(b *testing.B) { benchmarkCommentPreviewDense(b, 50, 100) }

// Previous single-post statement kept as a test-only latency comparator.
func (s *server) attachCommentPreviewBaseline(r *http.Request, p *post, uid int64) error {
	var count int
	if err := s.db.QueryRow(r.Context(), `SELECT COUNT(*) FROM comments c WHERE `+visibleCommentSQL, p.ID, uid).Scan(&count); err != nil {
		return err
	}
	p.CommentCount = &count
	p.Comments = []comment{}
	if count == 0 {
		return nil
	}
	rows, err := s.db.Query(r.Context(), `WITH visible AS MATERIALIZED (
  SELECT c.id,c.parent_id,c.user_id,c.created_at FROM comments c WHERE `+visibleCommentSQL+`
 ), ranked AS (
  SELECT v.*, CASE WHEN v.user_id=$2 THEN 1 WHEN EXISTS(SELECT 1 FROM friend_connections f WHERE f.user_low=LEAST(v.user_id,$2) AND f.user_high=GREATEST(v.user_id,$2) AND f.status='accepted') THEN 0 ELSE 2 END AS category
  FROM visible v WHERE v.parent_id IS NULL OR NOT EXISTS(SELECT 1 FROM visible parent WHERE parent.id=v.parent_id)
 ), selected AS (
  SELECT DISTINCT ON (category) id FROM ranked ORDER BY category,created_at DESC,id DESC
 ) SELECT c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
 EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
 (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id),
 (SELECT COUNT(*) FROM visible v WHERE v.parent_id=c.id)
 FROM selected x JOIN comments c ON c.id=x.id JOIN users u ON u.id=c.user_id ORDER BY c.id`, p.ID, uid)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var c comment
		var replies int
		if err := rows.Scan(&c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes, &replies); err != nil {
			return err
		}
		for i := range c.Attachments {
			mediax.SignAttachment(s.storage, &c.Attachments[i])
		}
		c.ReplyCount = &replies
		c.ThreadReplyCount = &replies
		p.Comments = append(p.Comments, c)
	}
	return rows.Err()
}

func BenchmarkCommentPreviewSinglePaired(b *testing.B) {
	for _, n := range []int{10, 100, 2000} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			f := newPreviewVolumeFixture(b, 1, n)
			methods := []func(*http.Request, *post, int64) error{f.s.attachCommentPreviewBaseline, f.s.attachCommentPreview}
			lat := [2][]int64{make([]int64, b.N), make([]int64, b.N)}
			b.ResetTimer()
			for i := range b.N {
				for off := range 2 {
					variant := (i + off) % 2
					ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
					r := httptest.NewRequest("GET", "/api/posts", nil).WithContext(ctx)
					p := &post{ID: f.posts[0]}
					start := time.Now()
					e := methods[variant](r, p, f.viewer)
					lat[variant][i] = time.Since(start).Nanoseconds()
					cancel()
					if e != nil {
						b.Fatal(e)
					}
				}
			}
			b.StopTimer()
			for i, name := range []string{"old", "new"} {
				var sum int64
				for _, v := range lat[i] {
					sum += v
				}
				slices.Sort(lat[i])
				b.ReportMetric(float64(sum)/float64(b.N), name+"-mean-ns")
				for _, q := range []int{50, 95, 99} {
					b.ReportMetric(float64(lat[i][(q*b.N+99)/100-1]), fmt.Sprintf("%s-p%d-ns", name, q))
				}
			}
		})
	}
}

// Previous batch preview path for paired benchmarking, never used by the service.
func (s *server) attachPageCommentsBaseline(ctx context.Context, page feedPageIndex, viewer int64, preview bool) error {
	if len(page.ids) == 0 {
		return nil
	}
	var countsByIndex []int
	if preview {
		countsByIndex = make([]int, len(page.ids))
	}
	for i, id := range page.ids {
		p := page.byID[id]
		p.Comments = []comment{}
		if preview {
			p.CommentCount = &countsByIndex[i]
		}
	}
	if !preview {
		rows, err := s.db.Query(ctx, `SELECT c.post_id,c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
 EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
 (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id)
 FROM comments c JOIN users u ON u.id=c.user_id
 WHERE c.post_id=ANY($1::bigint[]) AND `+visibleCommentViewerSQL+` ORDER BY c.post_id,c.id`, page.ids, viewer)
		if err != nil {
			return nil // Matches the legacy full-comment loader's empty fallback.
		}
		defer rows.Close()
		for rows.Next() {
			var id int64
			var c comment
			if rows.Scan(&id, &c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes) == nil {
				for i := range c.Attachments {
					mediax.SignAttachment(s.storage, &c.Attachments[i])
				}
				p := page.byID[id]
				p.Comments = append(p.Comments, c)
			}
		}
		return nil
	}
	counts, err := s.db.Query(ctx, `SELECT c.post_id,COUNT(*) FROM comments c WHERE c.post_id=ANY($1::bigint[]) AND `+visibleCommentViewerSQL+` GROUP BY c.post_id`, page.ids, viewer)
	if err != nil {
		return err
	}
	visibleIDs := make([]int64, 0, len(page.ids))
	for counts.Next() {
		var id int64
		var count int
		if err := counts.Scan(&id, &count); err != nil {
			counts.Close()
			return err
		}
		*page.byID[id].CommentCount = count
		visibleIDs = append(visibleIDs, id)
	}
	counts.Close()
	if err := counts.Err(); err != nil {
		return err
	}
	if len(visibleIDs) == 0 {
		return nil
	}
	rows, err := s.db.Query(ctx, `WITH visible AS MATERIALIZED (
 SELECT c.post_id,c.id,c.parent_id,c.user_id,c.created_at FROM comments c WHERE c.post_id=ANY($1::bigint[]) AND `+visibleCommentViewerSQL+`
 ), ranked AS (
 SELECT v.*,CASE WHEN v.user_id=$2 THEN 1 WHEN EXISTS(SELECT 1 FROM friend_connections f WHERE f.user_low=LEAST(v.user_id,$2) AND f.user_high=GREATEST(v.user_id,$2) AND f.status='accepted') THEN 0 ELSE 2 END AS category
 FROM visible v WHERE v.parent_id IS NULL OR NOT EXISTS(SELECT 1 FROM visible parent WHERE parent.post_id=v.post_id AND parent.id=v.parent_id)
 ), selected AS (
 SELECT DISTINCT ON (post_id,category) post_id,id FROM ranked ORDER BY post_id,category,created_at DESC,id DESC
 ) SELECT c.post_id,c.id,c.parent_id,u.username,u.display_name,c.content,c.created_at,c.updated_at,c.attachments,
 EXISTS(SELECT 1 FROM comment_likes l WHERE l.comment_id=c.id AND l.user_id=$2),
 (SELECT COUNT(*) FROM comment_likes l WHERE l.comment_id=c.id),
 (SELECT COUNT(*) FROM visible v WHERE v.post_id=c.post_id AND v.parent_id=c.id)
 FROM selected x JOIN comments c ON c.id=x.id JOIN users u ON u.id=c.user_id ORDER BY c.post_id,c.id`, visibleIDs, viewer)
	if err != nil {
		return err
	}
	defer rows.Close()
	for rows.Next() {
		var id int64
		var c comment
		var replies int
		if err := rows.Scan(&id, &c.ID, &c.ParentID, &c.Author, &c.AuthorDisplayName, &c.Content, &c.CreatedAt, &c.UpdatedAt, &c.Attachments, &c.Liked, &c.Likes, &replies); err != nil {
			return err
		}
		for i := range c.Attachments {
			mediax.SignAttachment(s.storage, &c.Attachments[i])
		}
		c.ReplyCount, c.ThreadReplyCount = &replies, &replies
		p := page.byID[id]
		p.Comments = append(p.Comments, c)
	}
	return rows.Err()
}

func BenchmarkCommentPreviewBatchPaired(b *testing.B) {
	for _, tc := range []struct{ posts, roots int }{{1, 10}, {10, 20}, {100, 1}, {100, 200}} {
		b.Run(fmt.Sprintf("%d-%d", tc.posts, tc.roots), func(b *testing.B) {
			f := newPreviewVolumeFixture(b, tc.posts, tc.roots)
			methods := []func(context.Context, feedPageIndex, int64, bool) error{f.s.attachPageCommentsBaseline, f.s.attachPageComments}
			lat := [2][]int64{make([]int64, b.N), make([]int64, b.N)}
			b.ResetTimer()
			for i := range b.N {
				for off := range 2 {
					variant := (i + off) % 2
					ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
					start := time.Now()
					p := f.input(f.posts)
					e := methods[variant](ctx, indexFeedPage(p), f.viewer, true)
					lat[variant][i] = time.Since(start).Nanoseconds()
					cancel()
					if e != nil {
						b.Fatal(e)
					}
				}
			}
			b.StopTimer()
			for i, name := range []string{"old", "new"} {
				var sum int64
				for _, v := range lat[i] {
					sum += v
				}
				slices.Sort(lat[i])
				b.ReportMetric(float64(sum)/float64(b.N), name+"-mean-ns")
				for _, q := range []int{50, 95, 99} {
					b.ReportMetric(float64(lat[i][(q*b.N+99)/100-1]), fmt.Sprintf("%s-p%d-ns", name, q))
				}
			}
		})
	}
}

// Pair on one dense social graph: distinguish tail noise from the cost of
// reading a large block set for a nearly empty preview.
func BenchmarkCommentPreviewDenseSmallPaired(b *testing.B) {
	f := newPreviewVolumeFixture(b, 1, 10)
	f.addUnrelatedContacts(b, 5000)
	b.Run("attach", func(b *testing.B) {
		methods := []func(context.Context, feedPageIndex, int64, bool) error{f.s.attachPageCommentsBaseline, f.s.attachPageComments}
		lat := [2][]int64{make([]int64, b.N), make([]int64, b.N)}
		b.ResetTimer()
		for i := range b.N {
			for off := range 2 {
				variant := (i + off) % 2
				ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
				start := time.Now()
				p := f.input(f.posts)
				e := methods[variant](ctx, indexFeedPage(p), f.viewer, true)
				lat[variant][i] = time.Since(start).Nanoseconds()
				cancel()
				if e != nil {
					b.Fatal(e)
				}
			}
		}
		b.StopTimer()
		for i, name := range []string{"old", "new"} {
			var sum int64
			for _, v := range lat[i] {
				sum += v
			}
			slices.Sort(lat[i])
			b.ReportMetric(float64(sum)/float64(b.N), name+"-mean-ns")
			for _, q := range []int{50, 95, 99} {
				b.ReportMetric(float64(lat[i][(q*b.N+99)/100-1]), fmt.Sprintf("%s-p%d-ns", name, q))
			}
		}
	})
}
