package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"sort"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/ratelimit"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func BenchmarkCallCreateRecipients(b *testing.B) {
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		b.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		b.Fatal(err)
	}
	if !strings.HasPrefix(cfg.ConnConfig.Database, "test_") {
		b.Fatal("requires disposable test_* database")
	}
	q := &expiryQueryTrace{}
	cfg.ConnConfig.Tracer = q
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
	rtrace := &expiryRedisTrace{}
	rdb.AddHook(rtrace)
	if err = rdb.Ping(ctx).Err(); err != nil {
		b.Fatal(err)
	}
	prefix := fmt.Sprintf("callbench_%d_", time.Now().UnixNano())
	var ids []int64
	var rooms []int64
	b.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", rooms); e != nil {
			b.Error(e)
		}
		if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids); e != nil {
			b.Error(e)
		}
	})
	rows, err := db.Query(ctx, "INSERT INTO users(email,username,password_hash,display_name) SELECT $1||g||'@example.invalid',$1||g,'!',$1||g FROM generate_series(1,202) g RETURNING id", prefix)
	if err != nil {
		b.Fatal(err)
	}
	for rows.Next() {
		var id int64
		if err := rows.Scan(&id); err != nil {
			rows.Close()
			b.Fatal(err)
		}
		ids = append(ids, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(ids) != 202 {
		b.Fatal("fixture accounts", len(ids), err)
	}
	actor := ids[0]
	if _, err := db.Exec(ctx, "INSERT INTO user_blocks(blocker_id,blocked_id) VALUES($1,$2),($3,$1)", actor, ids[1], ids[2]); err != nil {
		b.Fatal(err)
	}
	token, err := authx.Sign("fixture-only", actor, prefix+"1", "fixture")
	if err != nil {
		b.Fatal(err)
	}
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}, liveKitURL: "wss://rtc.example.invalid", liveKitAPIKey: "fixture", liveKitAPISecret: "fixture-not-a-real-secret"}
	handler := authx.Middleware("fixture-only", http.HandlerFunc(s.createCall))
	for _, n := range []int{10, 100, 200} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			var room int64
			if err := db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture group',$1) RETURNING id", actor).Scan(&room); err != nil {
				b.Fatal(err)
			}
			rooms = append(rooms, room)
			if _, err := db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,uid,CASE WHEN uid=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) uid", room, actor, ids[:n+2]); err != nil {
				b.Fatal(err)
			}
			data := fmt.Sprintf("{\"conversationId\":%d,\"mediaType\":\"audio\"}", room)
			lat := make([]int64, b.N)
			var sql, trips, commands int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				bucket := time.Now().Unix() / 60
				if err := rdb.Del(ctx, fmt.Sprintf("chatnet:rate:call-create:%d:u:%d", bucket, actor)).Err(); err != nil {
					b.Fatal(err)
				}
				q.queries.Store(0)
				rtrace.trips.Store(0)
				rtrace.commands.Store(0)
				b.StartTimer()
				begin := time.Now()
				req := httptest.NewRequest("POST", "/api/calls", strings.NewReader(data))
				req.Header.Set("Authorization", "Bearer "+token)
				rec := httptest.NewRecorder()
				handler.ServeHTTP(rec, req)
				lat[i] = time.Since(begin).Nanoseconds()
				b.StopTimer()
				sql += q.queries.Load()
				trips += rtrace.trips.Load()
				commands += rtrace.commands.Load()
				var c callSession
				if rec.Code != 201 || json.Unmarshal(rec.Body.Bytes(), &c) != nil || c.ID == "" {
					b.Fatalf("creation %d %s", rec.Code, rec.Body.String())
				}
				var total, blocked int
				if err := db.QueryRow(ctx, "SELECT count(*),count(*) FILTER(WHERE user_id=ANY($2::bigint[])) FROM call_participants WHERE call_id=$1", c.ID, ids[1:3]).Scan(&total, &blocked); err != nil || total != n || blocked != 0 {
					b.Fatalf("recipients total=%d blocked=%d err=%v", total, blocked, err)
				}
				if _, err := db.Exec(ctx, "DELETE FROM call_sessions WHERE id=$1", c.ID); err != nil {
					b.Fatal(err)
				}
				b.StartTimer()
			}
			b.StopTimer()
			sort.Slice(lat, func(i, j int) bool { return lat[i] < lat[j] })
			b.ReportMetric(float64(sql)/float64(b.N), "sql/op")
			b.ReportMetric(float64(trips)/float64(b.N), "redis-trips/op")
			b.ReportMetric(float64(commands)/float64(b.N), "redis-commands/op")
			b.ReportMetric(float64(lat[(len(lat)*95+99)/100-1]), "p95-ns")
		})
	}
}
