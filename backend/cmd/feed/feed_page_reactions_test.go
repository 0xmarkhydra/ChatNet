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
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type feedReactionQueryTracer struct {
	queries         atomic.Int64
	reactionQueries atomic.Int64
}

func (t *feedReactionQueryTracer) TraceQueryStart(ctx context.Context, _ *pgx.Conn, data pgx.TraceQueryStartData) context.Context {
	t.queries.Add(1)
	if strings.Contains(data.SQL, "FROM post_likes WHERE post_id=") && strings.Contains(data.SQL, "BOOL_OR(user_id=$2)") {
		t.reactionQueries.Add(1)
	}
	return ctx
}
func (*feedReactionQueryTracer) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

func TestFeedPageReactionsIntegration(t *testing.T) {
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
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	if err = database.Migrate(ctx, pool); err != nil {
		t.Fatal(err)
	}
	prefix := fmt.Sprintf("pagereact_%d", time.Now().UnixNano())
	var users [3]int64
	for i := range users {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err = pool.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			t.Fatal(err)
		}
		id := users[i]
		t.Cleanup(func() {
			if _, e := pool.Exec(ctx, `DELETE FROM users WHERE id=$1`, id); e != nil {
				t.Error(e)
			}
		})
	}
	var ids [4]int64
	for i, visibility := range []string{"public", "public", "public", "private"} {
		if err = pool.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES($1,'page reactions fixture',$2) RETURNING id`, users[0], visibility).Scan(&ids[i]); err != nil {
			t.Fatal(err)
		}
	}
	if _, err = pool.Exec(ctx, `INSERT INTO post_likes(post_id,user_id,emoji) VALUES($1,$4,'👍'),($1,$5,'❤️'),($2,$5,'❤️'),($3,$4,'😮')`, ids[0], ids[1], ids[3], users[1], users[2]); err != nil {
		t.Fatal(err)
	}
	s := &server{db: pool}
	secret := "fixture-only"
	token, err := authx.Sign(secret, users[1], prefix+"_1", prefix+"_1")
	if err != nil {
		t.Fatal(err)
	}
	h := authx.Middleware(secret, http.HandlerFunc(s.list))
	request := func(author string) []post {
		t.Helper()
		r := httptest.NewRequest(http.MethodGet, "/api/posts?author="+author+"&limit=20&comments=preview", nil)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		var got []post
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil {
			t.Fatalf("unexpected feed response status=%d", w.Code)
		}
		return got
	}
	tracer.reactionQueries.Store(0)
	got := request(prefix + "_0")
	if len(got) != 3 || tracer.reactionQueries.Load() != 1 {
		t.Fatalf("feed length=%d, reaction queries=%d", len(got), tracer.reactionQueries.Load())
	}
	for i, p := range got {
		if p.ID != ids[2-i] {
			t.Fatalf("unexpected visible post order at %d", i)
		}
		want := post{ID: p.ID}
		if err = s.attachPostReactions(ctx, &want, users[1]); err != nil {
			t.Fatal(err)
		}
		if p.Liked != want.Liked || p.MyReaction != want.MyReaction || !slices.Equal(p.Reactions, want.Reactions) {
			t.Fatalf("reaction result differs for post %d", p.ID)
		}
	}
	tracer.reactionQueries.Store(0)
	if got := request(prefix + "_missing"); len(got) != 0 || tracer.reactionQueries.Load() != 0 {
		t.Fatalf("empty page length=%d, reaction queries=%d", len(got), tracer.reactionQueries.Load())
	}
	if _, err := pool.Exec(ctx, `INSERT INTO posts(user_id,content,visibility) SELECT $1,'page budget fixture','public' FROM generate_series(1,97)`, users[0]); err != nil {
		t.Fatal(err)
	}
	for _, limit := range []int{1, 20, 100} {
		for _, mode := range []string{"", "&comments=preview"} {
			t.Run(fmt.Sprintf("limit=%d/mode=%s", limit, mode), func(t *testing.T) {
				tracer.queries.Store(0)
				r := httptest.NewRequest(http.MethodGet, fmt.Sprintf("/api/posts?author=%s_0&limit=%d%s", prefix, limit, mode), nil)
				r.Header.Set("Authorization", "Bearer "+token)
				w := httptest.NewRecorder()
				h.ServeHTTP(w, r)
				var got []post
				if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got) != limit {
					t.Fatalf("feed status=%d length=%d want=%d", w.Code, len(got), limit)
				}
				if q := tracer.queries.Load(); q > 7 {
					t.Fatalf("feed query budget exceeded: %d", q)
				}
			})
		}
	}
}

func BenchmarkFeedPageReactions(b *testing.B) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		b.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		b.Fatal(err)
	}
	tracer := &feedReactionQueryTracer{}
	cfg.ConnConfig.Tracer = tracer
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		b.Fatal(err)
	}
	b.Cleanup(pool.Close)
	if err = database.Migrate(ctx, pool); err != nil {
		b.Fatal(err)
	}
	prefix := fmt.Sprintf("benchreact_%d", time.Now().UnixNano())
	ids := make([]int64, 3)
	for i := range ids {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err = pool.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			b.Fatal(err)
		}
		id := ids[i]
		b.Cleanup(func() {
			_, e := pool.Exec(ctx, `DELETE FROM users WHERE id=$1`, id)
			if e != nil {
				b.Error(e)
			}
		})
	}
	if _, err = pool.Exec(ctx, `INSERT INTO posts(user_id,content,visibility) SELECT $1,'benchmark reaction fixture '||i,'public' FROM generate_series(1,100) i`, ids[0]); err != nil {
		b.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO post_likes(post_id,user_id,emoji) SELECT id,$2::bigint,'👍' FROM posts WHERE user_id=$1 UNION ALL SELECT id,$3::bigint,'❤️' FROM posts WHERE user_id=$1 AND id%2=0`, ids[0], ids[1], ids[2]); err != nil {
		b.Fatal(err)
	}
	s := &server{db: pool}
	secret := "fixture-only"
	token, err := authx.Sign(secret, ids[1], prefix+"_1", prefix+"_1")
	if err != nil {
		b.Fatal(err)
	}
	h := authx.Middleware(secret, http.HandlerFunc(s.list))
	for _, n := range []int{20, 100} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			path := fmt.Sprintf("/api/posts?author=%s_0&limit=%d&comments=preview", prefix, n)
			request := func() *httptest.ResponseRecorder {
				r := httptest.NewRequest(http.MethodGet, path, nil)
				r.Header.Set("Authorization", "Bearer "+token)
				w := httptest.NewRecorder()
				h.ServeHTTP(w, r)
				return w
			}
			warm := request()
			var got []post
			if warm.Code != 200 || json.Unmarshal(warm.Body.Bytes(), &got) != nil || len(got) != n {
				b.Fatalf("unexpected fixture response status=%d count=%d", warm.Code, len(got))
			}
			for _, p := range got {
				if p.MyReaction != "👍" || !p.Liked || len(p.Reactions) == 0 {
					b.Fatal("incorrect reaction fixture")
				}
			}
			tracer.queries.Store(0)
			tracer.reactionQueries.Store(0)
			latencies := make([]int64, b.N)
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				started := time.Now()
				if w := request(); w.Code != 200 {
					b.Fatalf("status=%d", w.Code)
				}
				latencies[i] = time.Since(started).Nanoseconds()
			}
			b.StopTimer()
			slices.Sort(latencies)
			for _, percentile := range []int{50, 95, 99} {
				index := (percentile*b.N+99)/100 - 1
				b.ReportMetric(float64(latencies[index]), fmt.Sprintf("p%d-ns", percentile))
			}
			b.ReportMetric(float64(tracer.queries.Load())/float64(b.N), "queries/op")
			b.ReportMetric(float64(tracer.reactionQueries.Load())/float64(b.N), "reaction-queries/op")
		})
	}
	rows, err := pool.Query(ctx, `SELECT id FROM posts WHERE user_id=$1 ORDER BY id DESC`, ids[0])
	if err != nil {
		b.Fatal(err)
	}
	var page []*post
	for rows.Next() {
		p := &post{}
		if err := rows.Scan(&p.ID); err != nil {
			rows.Close()
			b.Fatal(err)
		}
		page = append(page, p)
	}
	rows.Close()
	if err := rows.Err(); err != nil || len(page) != 100 {
		b.Fatalf("fixture posts=%d err=%v", len(page), err)
	}
	for _, n := range []int{20, 100} {
		for _, batch := range []bool{false, true} {
			b.Run(fmt.Sprintf("enrichment/%d/batch=%t", n, batch), func(b *testing.B) {
				tracer.reactionQueries.Store(0)
				b.ReportAllocs()
				b.ResetTimer()
				for i := 0; i < b.N; i++ {
					if batch {
						if err := s.attachPagePostReactions(ctx, page[:n], ids[1]); err != nil {
							b.Fatal(err)
						}
					} else {
						for _, p := range page[:n] {
							if err := s.attachPostReactions(ctx, p, ids[1]); err != nil {
								b.Fatal(err)
							}
						}
					}
				}
				b.StopTimer()
				b.ReportMetric(float64(tracer.reactionQueries.Load())/float64(b.N), "reaction-queries/op")
			})
		}
	}
}
