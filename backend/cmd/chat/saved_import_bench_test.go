package main

import (
	"bytes"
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
	"github.com/redis/go-redis/v9"
)

func BenchmarkSavedImport(b *testing.B)     { benchmarkSavedImport(b, false) }
func BenchmarkSavedImportLong(b *testing.B) { benchmarkSavedImport(b, true) }

func benchmarkSavedImport(b *testing.B, long bool) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		b.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		b.Fatal(err)
	}
	qt := &conversationQueryTrace{}
	cfg.ConnConfig.Tracer = qt
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		b.Fatal(err)
	}
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		b.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	name := fmt.Sprintf("savedbench_%d", time.Now().UnixNano())
	var user int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&user); err != nil {
		b.Fatal(err)
	}
	defer db.Exec(ctx, "DELETE FROM users WHERE id=$1", user)
	token, err := authx.Sign("fixture-only", user, name, name)
	if err != nil {
		b.Fatal(err)
	}
	s := &server{db: db, redis: rdb}
	h := authx.Middleware("fixture-only", http.HandlerFunc(s.importSavedMessages))
	request := func(raw []byte) *httptest.ResponseRecorder {
		r := httptest.NewRequest("POST", "/api/conversations/saved/import", bytes.NewReader(raw)).WithContext(ctx)
		r.Header.Set("Authorization", "Bearer "+token)
		w := httptest.NewRecorder()
		h.ServeHTTP(w, r)
		return w
	}
	items := make([]map[string]string, 100)
	for i := range items {
		text := fmt.Sprintf("note %03d", i)
		if long {
			text += strings.Repeat("x", 4000-len(text))
		}
		items[i] = map[string]string{"id": fmt.Sprint(i), "text": text}
	}
	encode := func(n int) []byte {
		raw, e := json.Marshal(map[string]any{"items": items[:n]})
		if e != nil {
			b.Fatal(e)
		}
		return raw
	}
	sizes := []int{1, 20, 100}
	if long {
		sizes = []int{100}
	}
	for _, n := range sizes {
		for _, mode := range []string{"fresh", "replay", "mixed"} {
			b.Run(fmt.Sprintf("%d/%s", n, mode), func(b *testing.B) {
				raw := encode(n)
				pre := 0
				if mode == "replay" {
					pre = n
				}
				if mode == "mixed" {
					pre = n / 2
				}
				lat := make([]int64, b.N)
				var queries, trips int64
				b.ReportAllocs()
				b.ResetTimer()
				for i := range lat {
					b.StopTimer()
					if _, e := db.Exec(ctx, "DELETE FROM messages WHERE user_id=$1", user); e != nil {
						b.Fatal(e)
					}
					if pre > 0 {
						if w := request(encode(pre)); w.Code != 200 {
							b.Fatalf("seed %d %s", w.Code, w.Body.String())
						}
					}
					qt.queries.Store(0)
					rt.trips.Store(0)
					b.StartTimer()
					start := time.Now()
					w := request(raw)
					lat[i] = time.Since(start).Nanoseconds()
					b.StopTimer()
					queries += qt.queries.Load()
					trips += rt.trips.Load()
					var got struct{ Imported, Duplicates int }
					if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || got.Imported != n-pre || got.Duplicates != pre {
						b.Fatalf("wrong response %d %s", w.Code, w.Body.String())
					}
					b.StartTimer()
				}
				b.StopTimer()
				slices.Sort(lat)
				b.ReportMetric(float64(queries)/float64(b.N), "sql-queries/op")
				b.ReportMetric(float64(trips)/float64(b.N), "redis-trips/op")
				for _, q := range []int{50, 95, 99} {
					b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
				}
			})
		}
	}
}
