package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"slices"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type conversationQueryTrace struct{ queries atomic.Int64 }

func (t *conversationQueryTrace) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	t.queries.Add(1)
	return ctx
}
func (*conversationQueryTrace) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

type conversationRedisTrace struct{ trips, commands atomic.Int64 }

func (*conversationRedisTrace) DialHook(next redis.DialHook) redis.DialHook { return next }
func (t *conversationRedisTrace) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		t.trips.Add(1)
		t.commands.Add(1)
		return next(ctx, cmd)
	}
}
func (t *conversationRedisTrace) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, cmds []redis.Cmder) error {
		t.trips.Add(1)
		t.commands.Add(int64(len(cmds)))
		return next(ctx, cmds)
	}
}

func BenchmarkConversationListDirect(b *testing.B) {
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
	if err = database.Migrate(ctx, db); err != nil {
		b.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	b.Cleanup(func() { rdb.Close() })
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	prefix := fmt.Sprintf("benchchat_%d", time.Now().UnixNano())
	users := make([]int64, 101)
	conversations := make([]int64, 0, 100)
	keys := make([]string, 0, 100)
	b.Cleanup(func() {
		if len(keys) > 0 {
			if err := rdb.Del(ctx, keys...).Err(); err != nil {
				b.Error(err)
			}
		}
		if len(conversations) > 0 {
			if _, err := db.Exec(ctx, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", conversations); err != nil {
				b.Error(err)
			}
		}
		if _, err := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", users); err != nil {
			b.Error(err)
		}
	})
	for i := range users {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name,show_online_status) VALUES($1,$2,'!',$2,true) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			b.Fatal(err)
		}
		if i == 0 {
			continue
		}
		var id int64
		if err = db.QueryRow(ctx, `INSERT INTO conversations(type,direct_key,created_by) VALUES('direct',$1,$2) RETURNING id`, fmt.Sprintf("%d:%d", users[0], users[i]), users[0]).Scan(&id); err != nil {
			b.Fatal(err)
		}
		conversations = append(conversations, id)
		if _, err = db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id) VALUES($1,$2),($1,$3)`, id, users[0], users[i]); err != nil {
			b.Fatal(err)
		}
		if _, err = db.Exec(ctx, `INSERT INTO messages(conversation_id,user_id,text) VALUES($1,$2,'fixture conversation message')`, id, users[i]); err != nil {
			b.Fatal(err)
		}
		key := presenceKey(users[i])
		keys = append(keys, key)
		if i%2 == 0 {
			if err = rdb.Set(ctx, key, "1", time.Minute*10).Err(); err != nil {
				b.Fatal(err)
			}
		}
	}
	token, err := authx.Sign("fixture-only", users[0], prefix+"_0", prefix+"_0")
	if err != nil {
		b.Fatal(err)
	}
	h := authx.Middleware("fixture-only", http.HandlerFunc((&server{db: db, redis: rdb}).listConversations))
	for _, n := range []int{20, 100} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			path := fmt.Sprintf("/api/conversations?limit=%d&type=direct", n)
			request := func() *httptest.ResponseRecorder {
				r := httptest.NewRequest(http.MethodGet, path, nil)
				r.Header.Set("Authorization", "Bearer "+token)
				w := httptest.NewRecorder()
				h.ServeHTTP(w, r)
				return w
			}
			w := request()
			var got []conversation
			if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got) != n {
				b.Fatalf("status=%d rows=%d", w.Code, len(got))
			}
			for _, v := range got {
				if v.OtherUserID == nil || v.OtherUsername == "" {
					b.Fatal("missing direct peer metadata")
				}
			}
			latencies := make([]int64, b.N)
			qt.queries.Store(0)
			rt.trips.Store(0)
			rt.commands.Store(0)
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				s := time.Now()
				if w := request(); w.Code != 200 {
					b.Fatalf("status=%d", w.Code)
				}
				latencies[i] = time.Since(s).Nanoseconds()
			}
			b.StopTimer()
			slices.Sort(latencies)
			b.ReportMetric(float64(qt.queries.Load())/float64(b.N), "sql-queries/op")
			b.ReportMetric(float64(rt.trips.Load())/float64(b.N), "redis-trips/op")
			b.ReportMetric(float64(rt.commands.Load())/float64(b.N), "redis-commands/op")
			for _, q := range []int{50, 95, 99} {
				b.ReportMetric(float64(latencies[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
			}
		})
	}
}
