package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"strconv"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func BenchmarkNearbyUsers(b *testing.B) {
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
	b.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		b.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	b.Cleanup(func() { rdb.Close() })
	fixture := redis.NewClient(&redis.Options{Addr: addr})
	b.Cleanup(func() { fixture.Close() })
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	prefix := fmt.Sprintf("nearbybench_%d", time.Now().UnixNano())
	oldKeys := nearbyKeys
	nearbyKeys = []string{prefix + ":geo", prefix + ":active", prefix + ":cache"}
	var ids []int64
	var keys []string
	keys = append(keys, nearbyKeys...)
	b.Cleanup(func() {
		nearbyKeys = oldKeys
		if err := fixture.Del(ctx, keys...).Err(); err != nil {
			b.Error(err)
		}
		if _, err := db.Exec(ctx, `DELETE FROM users WHERE id=ANY($1::bigint[])`, ids); err != nil {
			b.Error(err)
		}
	})
	for i := 0; i <= 100; i++ {
		name := fmt.Sprintf("%s_%d", prefix, i)
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name,show_online_status) VALUES($1,$2,'!',$2,true) RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
			b.Fatal(err)
		}
		ids = append(ids, id)
		if i > 0 {
			key := presenceKey(id)
			keys = append(keys, key)
			if err := fixture.Set(ctx, key, "1", time.Minute*10).Err(); err != nil {
				b.Fatal(err)
			}
		}
	}
	rateKey := "chatnet:nearby:rate:" + strconv.FormatInt(ids[0], 10)
	keys = append(keys, rateKey)
	token, err := authx.Sign("fixture-only", ids[0], prefix+"_0", "viewer")
	if err != nil {
		b.Fatal(err)
	}
	h := authx.Middleware("fixture-only", http.HandlerFunc((&server{db: db, redis: rdb}).findNearby))
	for _, n := range []int{20, 100} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			if err := fixture.Del(ctx, nearbyKeys...).Err(); err != nil {
				b.Fatal(err)
			}
			for i := 1; i <= n; i++ {
				if err := nearbyScript.Run(ctx, fixture, nearbyKeys, "find", strconv.FormatInt(ids[i], 10), 106.69+float64(i)*0.00001, 10.77, 5).Err(); err != nil {
					b.Fatal(err)
				}
			}
			request := func() *httptest.ResponseRecorder {
				r := httptest.NewRequest(http.MethodPost, "/api/users/nearby", strings.NewReader(`{"latitude":10.77,"longitude":106.69,"radiusKm":5}`))
				r.Header.Set("Authorization", "Bearer "+token)
				w := httptest.NewRecorder()
				h.ServeHTTP(w, r)
				return w
			}
			if err := fixture.Del(ctx, rateKey).Err(); err != nil {
				b.Fatal(err)
			}
			w := request()
			var got struct {
				Users []map[string]any `json:"users"`
			}
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got.Users) != n {
				b.Fatalf("status=%d rows=%d", w.Code, len(got.Users))
			}
			lats := make([]int64, b.N)
			qt.queries.Store(0)
			rt.trips.Store(0)
			rt.commands.Store(0)
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				b.StopTimer()
				if err := fixture.Del(ctx, rateKey).Err(); err != nil {
					b.Fatal(err)
				}
				b.StartTimer()
				start := time.Now()
				if w := request(); w.Code != 200 {
					b.Fatalf("status=%d", w.Code)
				}
				lats[i] = time.Since(start).Nanoseconds()
			}
			b.StopTimer()
			slices.Sort(lats)
			b.ReportMetric(float64(qt.queries.Load())/float64(b.N), "sql-queries/op")
			b.ReportMetric(float64(rt.trips.Load())/float64(b.N), "redis-trips/op")
			b.ReportMetric(float64(rt.commands.Load())/float64(b.N), "redis-commands/op")
			for _, q := range []int{50, 95, 99} {
				b.ReportMetric(float64(lats[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
			}
		})
	}
}
