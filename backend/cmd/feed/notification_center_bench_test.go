package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func BenchmarkNotificationCenterHistory(b *testing.B) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		b.Skip("isolated PostgreSQL required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		b.Fatal(err)
	}
	qt := &feedReactionQueryTracer{}
	cfg.ConnConfig.Tracer = qt
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		b.Fatal(err)
	}
	b.Cleanup(db.Close)
	if err := database.Migrate(ctx, db); err != nil {
		b.Fatal(err)
	}
	prefix := fmt.Sprintf("bench_notice_%d", time.Now().UnixNano())
	var ids [3]int64
	b.Cleanup(func() {
		if _, err := db.Exec(ctx, `DELETE FROM users WHERE id=ANY($1::bigint[])`, ids[:]); err != nil {
			b.Error(err)
		}
	})
	for i := range ids {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&ids[i]); err != nil {
			b.Fatal(err)
		}
	}
	if _, err := db.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$2,'pending'),($1,$3,$1,'accepted'),($2,$3,$2,'accepted')`, ids[0], ids[1], ids[2]); err != nil {
		b.Fatal(err)
	}
	token, err := authx.Sign("fixture-only", ids[0], prefix+"_0", "viewer")
	if err != nil {
		b.Fatal(err)
	}
	h := authx.Middleware("fixture-only", http.HandlerFunc((&server{db: db}).notificationCenter))
	prev := 0
	for _, n := range []int{100, 5000, 50000} {
		if _, err := db.Exec(ctx, `INSERT INTO friend_request_events(sender_id,recipient_id,created_at,read_at) SELECT $1,$2,now()-g*interval '1 minute',CASE WHEN g%2=0 THEN now() ELSE NULL END FROM generate_series($3::int,$4::int) g`, ids[1], ids[0], prev+1, n); err != nil {
			b.Fatal(err)
		}
		prev = n
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			for _, filter := range []string{"all", "unread"} {
				b.Run(filter, func(b *testing.B) {
					request := func() *httptest.ResponseRecorder {
						r := httptest.NewRequest(http.MethodGet, "/api/feed/notifications?limit=30&filter="+filter, nil)
						r.Header.Set("Authorization", "Bearer "+token)
						w := httptest.NewRecorder()
						h.ServeHTTP(w, r)
						return w
					}
					w := request()
					var result struct {
						Items  []map[string]any `json:"items"`
						Unread map[string]int64 `json:"unreadCounts"`
						Next   *string          `json:"nextCursor"`
					}
					if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &result) != nil || len(result.Items) != 30 || result.Unread["all"] != int64(n/2) || result.Next == nil {
						b.Fatalf("status=%d items=%d unread=%v", w.Code, len(result.Items), result.Unread)
					}
					times := make([]int64, b.N)
					qt.queries.Store(0)
					b.ReportAllocs()
					b.ResetTimer()
					for i := range times {
						start := time.Now()
						if w := request(); w.Code != 200 {
							b.Fatalf("status=%d", w.Code)
						}
						times[i] = time.Since(start).Nanoseconds()
					}
					b.StopTimer()
					slices.Sort(times)
					b.ReportMetric(float64(qt.queries.Load())/float64(b.N), "sql-queries/op")
					for _, q := range []int{50, 95, 99} {
						b.ReportMetric(float64(times[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
					}
				})
			}
		})
	}
}
