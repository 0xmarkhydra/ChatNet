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

func nearbyPageFixture(b testing.TB) (http.Handler, string, string, *feedReactionQueryTracer) {
	b.Helper()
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
	prefix := fmt.Sprintf("benchnear_%d", time.Now().UnixNano())
	var ids [3]int64
	for i := range ids {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err = pool.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			b.Fatal(err)
		}
		id := ids[i]
		b.Cleanup(func() {
			if _, err := pool.Exec(ctx, `DELETE FROM users WHERE id=$1`, id); err != nil {
				b.Error(err)
			}
		})
	}
	if _, err = pool.Exec(ctx, `INSERT INTO posts(user_id,content,visibility,publish_location) SELECT $1,$2::text||i,'public','{"latitude":-77.123,"longitude":32.456}'::jsonb FROM generate_series(1,30) i`, ids[0], prefix); err != nil {
		b.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO comments(post_id,user_id,content) SELECT id,$2::bigint,'fixture nearby comment' FROM posts WHERE user_id=$1 UNION ALL SELECT id,$3::bigint,'fixture nearby comment' FROM posts WHERE user_id=$1`, ids[0], ids[1], ids[2]); err != nil {
		b.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO post_likes(post_id,user_id,emoji) SELECT id,$2::bigint,'👍' FROM posts WHERE user_id=$1`, ids[0], ids[1]); err != nil {
		b.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `INSERT INTO post_attachments(post_id,storage_ref,original_name,content_type,size_bytes,kind) SELECT id,'nearby-fixture-'||id,'photo.jpg','image/jpeg',1,'image' FROM posts WHERE user_id=$1`, ids[0]); err != nil {
		b.Fatal(err)
	}
	token, err := authx.Sign("fixture-only", ids[1], prefix+"_1", prefix+"_1")
	if err != nil {
		b.Fatal(err)
	}
	handler := authx.Middleware("fixture-only", http.HandlerFunc((&server{db: pool}).nearbyPosts))
	return handler, token, prefix, tracer
}

func TestNearbyPageEnrichmentQueryBudgetIntegration(t *testing.T) {
	handler, token, prefix, tracer := nearbyPageFixture(t)
	for _, limit := range []int{1, 15, 30} {
		t.Run(fmt.Sprint(limit), func(t *testing.T) {
			lat, lon := -77.123, 32.456
			body, err := json.Marshal(nearbyPostsInput{Latitude: &lat, Longitude: &lon, RadiusKm: 5, Limit: limit, Query: prefix})
			if err != nil {
				t.Fatal(err)
			}
			r := httptest.NewRequest(http.MethodPost, "/api/posts/nearby", strings.NewReader(string(body)))
			r.Header.Set("Authorization", "Bearer "+token)
			w := httptest.NewRecorder()
			tracer.queries.Store(0)
			handler.ServeHTTP(w, r)
			var page struct {
				Posts []nearbyPost `json:"posts"`
			}
			if w.Code != http.StatusOK || json.Unmarshal(w.Body.Bytes(), &page) != nil || len(page.Posts) != limit {
				t.Fatalf("status=%d length=%d want=%d", w.Code, len(page.Posts), limit)
			}
			if q := tracer.queries.Load(); q > 6 {
				t.Fatalf("nearby feed query budget exceeded: %d", q)
			}
			if w.Header().Get("Cache-Control") != "no-store" {
				t.Fatal("nearby feed must not be cached")
			}
			for _, p := range page.Posts {
				if !p.Liked || len(p.Attachments) != 1 || p.CommentCount == nil || *p.CommentCount != 2 || p.OriginalPost != nil || p.DistanceMeters != 0 {
					t.Fatal("nearby fixture enrichment changed")
				}
			}
		})
	}
}

func BenchmarkNearbyPageEnrichment(b *testing.B) {
	handler, token, prefix, tracer := nearbyPageFixture(b)
	for _, n := range []int{15, 30} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			lat, lon := -77.123, 32.456
			body, err := json.Marshal(nearbyPostsInput{Latitude: &lat, Longitude: &lon, RadiusKm: 5, Limit: n, Query: prefix})
			if err != nil {
				b.Fatal(err)
			}
			request := func() *httptest.ResponseRecorder {
				r := httptest.NewRequest(http.MethodPost, "/api/posts/nearby", strings.NewReader(string(body)))
				r.Header.Set("Authorization", "Bearer "+token)
				w := httptest.NewRecorder()
				handler.ServeHTTP(w, r)
				return w
			}
			w := request()
			var page struct {
				Posts []nearbyPost `json:"posts"`
			}
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &page) != nil || len(page.Posts) != n {
				b.Fatalf("unexpected nearby status=%d posts=%d", w.Code, len(page.Posts))
			}
			for _, p := range page.Posts {
				if !p.Liked || len(p.Attachments) != 1 || p.CommentCount == nil || *p.CommentCount != 2 {
					b.Fatal("unexpected nearby fixture content")
				}
			}
			latencies := make([]int64, b.N)
			tracer.queries.Store(0)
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
			b.ReportMetric(float64(tracer.queries.Load())/float64(b.N), "queries/op")
			for _, q := range []int{50, 95, 99} {
				b.ReportMetric(float64(latencies[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
			}
		})
	}
}
