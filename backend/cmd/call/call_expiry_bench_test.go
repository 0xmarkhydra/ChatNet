package main

import (
	"context"
	"fmt"
	"os"
	"slices"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type expiryQueryTrace struct{ queries atomic.Int64 }

func (t *expiryQueryTrace) TraceQueryStart(ctx context.Context, _ *pgx.Conn, _ pgx.TraceQueryStartData) context.Context {
	t.queries.Add(1)
	return ctx
}
func (*expiryQueryTrace) TraceQueryEnd(context.Context, *pgx.Conn, pgx.TraceQueryEndData) {}

type expiryRedisTrace struct{ trips, commands atomic.Int64 }

func (*expiryRedisTrace) DialHook(next redis.DialHook) redis.DialHook { return next }
func (t *expiryRedisTrace) ProcessHook(next redis.ProcessHook) redis.ProcessHook {
	return func(ctx context.Context, cmd redis.Cmder) error {
		t.trips.Add(1)
		t.commands.Add(1)
		return next(ctx, cmd)
	}
}
func (t *expiryRedisTrace) ProcessPipelineHook(next redis.ProcessPipelineHook) redis.ProcessPipelineHook {
	return func(ctx context.Context, cmds []redis.Cmder) error {
		t.trips.Add(1)
		t.commands.Add(int64(len(cmds)))
		return next(ctx, cmds)
	}
}

func BenchmarkExpireRingingCalls(b *testing.B) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		b.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		b.Fatal(err)
	}
	qt := &expiryQueryTrace{}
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
	rt := &expiryRedisTrace{}
	rdb.AddHook(rt)
	prefix := fmt.Sprintf("exp_%d", time.Now().UnixNano())
	var users [2]int64
	var convs []int64
	var calls []string
	b.Cleanup(func() {
		if _, err := db.Exec(ctx, `DELETE FROM call_revocations WHERE call_id=ANY($1::varchar[])`, calls); err != nil {
			b.Error(err)
		}
		if _, err := db.Exec(ctx, `DELETE FROM conversations WHERE id=ANY($1::bigint[])`, convs); err != nil {
			b.Error(err)
		}
		if _, err := db.Exec(ctx, `DELETE FROM users WHERE id=ANY($1::bigint[])`, users[:]); err != nil {
			b.Error(err)
		}
	})
	for i := range users {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); err != nil {
			b.Fatal(err)
		}
	}
	exec := func(q string, args ...any) {
		b.Helper()
		if _, err := db.Exec(ctx, q, args...); err != nil {
			b.Fatal(err)
		}
	}
	s := &server{db: db, redis: rdb}
	prev := 0
	for _, n := range []int{100, 1000} {
		for i := prev; i < n; i++ {
			var id int64
			if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','expiry fixture',$1) RETURNING id`, users[0]).Scan(&id); err != nil {
				b.Fatal(err)
			}
			convs = append(convs, id)
			exec(`INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')`, id, users[0], users[1])
			cid := fmt.Sprintf("%s_%d", prefix, i)
			calls = append(calls, cid)
			exec(`INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,created_at) VALUES($1,$2,$3,'audio','cancelled',$1,now()-interval '10 minutes')`, cid, id, users[0])
			exec(`INSERT INTO call_participants(call_id,user_id,role) VALUES($1,$2,'host'),($1,$3,'participant')`, cid, users[0], users[1])
		}
		prev = n
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			lat := make([]int64, b.N)
			var queries, trips, commands int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				exec(`DELETE FROM call_revocations WHERE call_id=ANY($1::varchar[])`, calls[:n])
				exec(`UPDATE call_sessions SET status='ringing',ended_at=NULL WHERE id=ANY($1::varchar[])`, calls[:n])
				exec(`UPDATE call_participants SET left_at=NULL WHERE call_id=ANY($1::varchar[])`, calls[:n])
				qt.queries.Store(0)
				rt.trips.Store(0)
				rt.commands.Store(0)
				b.StartTimer()
				start := time.Now()
				s.expireRingingCalls(ctx)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				queries += qt.queries.Load()
				trips += rt.trips.Load()
				commands += rt.commands.Load()
				var ended, queued, open int
				if err := db.QueryRow(ctx, `SELECT (SELECT count(*) FROM call_sessions WHERE id=ANY($1::varchar[]) AND status='cancelled' AND ended_at IS NOT NULL),(SELECT count(*) FROM call_revocations WHERE call_id=ANY($1::varchar[]) AND reason='call_finished'),(SELECT count(*) FROM call_participants WHERE call_id=ANY($1::varchar[]) AND left_at IS NULL)`, calls[:n]).Scan(&ended, &queued, &open); err != nil || ended != n || queued != n || open != 0 {
					b.Fatalf("ended=%d queued=%d open=%d err=%v", ended, queued, open, err)
				}
				b.StartTimer()
			}
			b.StopTimer()
			slices.Sort(lat)
			b.ReportMetric(float64(queries)/float64(b.N), "sql-queries/op")
			b.ReportMetric(float64(trips)/float64(b.N), "redis-trips/op")
			b.ReportMetric(float64(commands)/float64(b.N), "redis-commands/op")
			for _, q := range []int{50, 95, 99} {
				b.ReportMetric(float64(lat[(q*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", q))
			}
		})
	}
}
