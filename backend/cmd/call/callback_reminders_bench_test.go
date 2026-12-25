package main

import (
	"context"
	"fmt"
	"os"
	"slices"
	"testing"
	"time"

	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func BenchmarkCallbackReminders(b *testing.B) {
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
	defer db.Close()
	if err := database.Migrate(ctx, db); err != nil {
		b.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	defer rdb.Close()
	rt := &expiryRedisTrace{}
	rdb.AddHook(rt)
	exec := func(q string, args ...any) {
		b.Helper()
		if _, e := db.Exec(ctx, q, args...); e != nil {
			b.Fatal(e)
		}
	}
	prefix := fmt.Sprintf("cbbench_%d", time.Now().UnixNano())
	var users [2]int64
	for i := range users {
		name := fmt.Sprintf("%s_%d", prefix, i)
		if e := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&users[i]); e != nil {
			b.Fatal(e)
		}
		defer exec("DELETE FROM users WHERE id=$1", users[i])
	}
	var room int64
	if e := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','callback benchmark',$1) RETURNING id`, users[0]).Scan(&room); e != nil {
		b.Fatal(e)
	}
	defer exec("DELETE FROM conversations WHERE id=$1", room)
	exec(`INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner'),($1,$3,'member')`, room, users[0], users[1])
	var ids []string
	for i := range 32 {
		cid := fmt.Sprintf("%s_%d", prefix, i)
		ids = append(ids, cid)
		exec(`INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room,ended_at) VALUES($1,$2,$3,'audio','cancelled',$1,NOW())`, cid, room, users[0])
		exec(`INSERT INTO call_participants(call_id,user_id,role) VALUES($1,$2,'host'),($1,$3,'participant')`, cid, users[0], users[1])
		exec(`INSERT INTO call_callback_reminders(call_id,user_id,due_at) VALUES($1,$2,NOW()+INTERVAL '1 day')`, cid, users[1])
	}
	s := &server{db: db, redis: rdb}
	for _, n := range []int{1, 16, 32} {
		for _, blocked := range []bool{false, true} {
			b.Run(fmt.Sprintf("%d/blocked=%t", n, blocked), func(b *testing.B) {
				if blocked {
					exec("INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2)", users[1], users[0])
					defer exec("DELETE FROM user_blocks WHERE blocker_id=$1 AND blocked_id=$2", users[1], users[0])
				}
				lat := make([]int64, b.N)
				var queries, trips int64
				b.ReportAllocs()
				b.ResetTimer()
				for i := range lat {
					b.StopTimer()
					exec(`UPDATE call_callback_reminders SET notified_at=NULL,cancelled_at=NULL,due_at=NOW()+INTERVAL '1 day' WHERE call_id=ANY($1::varchar[])`, ids)
					exec(`UPDATE call_callback_reminders SET due_at=NOW()-INTERVAL '1 minute' WHERE call_id=ANY($1::varchar[])`, ids[:n])
					qt.queries.Store(0)
					rt.trips.Store(0)
					b.StartTimer()
					start := time.Now()
					for j := 0; j < n; j++ {
						processed, e := s.processCallbackReminder(ctx)
						if e != nil || !processed {
							b.Fatalf("processed %v: %v", processed, e)
						}
					}
					lat[i] = time.Since(start).Nanoseconds()
					b.StopTimer()
					queries += qt.queries.Load()
					trips += rt.trips.Load()
					var terminal int
					if e := db.QueryRow(ctx, `SELECT count(*) FROM call_callback_reminders WHERE call_id=ANY($1::varchar[]) AND (notified_at IS NOT NULL)=$2 AND (cancelled_at IS NOT NULL)=$3`, ids[:n], !blocked, blocked).Scan(&terminal); e != nil || terminal != n {
						b.Fatalf("terminal=%d want %d: %v", terminal, n, e)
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
