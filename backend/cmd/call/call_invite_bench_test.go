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

func BenchmarkCallInviteRecipients(b *testing.B) {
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
	rt := &expiryRedisTrace{}
	rdb.AddHook(rt)
	if err = rdb.Ping(ctx).Err(); err != nil {
		b.Fatal(err)
	}
	prefix := fmt.Sprintf("invitebench_%d_", time.Now().UnixNano())
	var ids []int64
	var group int64
	b.Cleanup(func() {
		if _, e := db.Exec(ctx, "DELETE FROM conversations WHERE id=$1", group); e != nil {
			b.Error(e)
		}
		if _, e := db.Exec(ctx, "DELETE FROM users WHERE id=ANY($1::bigint[])", ids); e != nil {
			b.Error(e)
		}
	})
	rows, err := db.Query(ctx, "INSERT INTO users(email,username,password_hash,display_name) SELECT $1||g||'@example.invalid',$1||g,'!',$1||g FROM generate_series(1,33) g RETURNING id", prefix)
	if err != nil {
		b.Fatal(err)
	}
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			b.Fatal(err)
		}
		ids = append(ids, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil || len(ids) != 33 {
		b.Fatal("seed accounts", len(ids), err)
	}
	if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','invite benchmark',$1) RETURNING id", ids[0]).Scan(&group); err != nil {
		b.Fatal(err)
	}
	if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) SELECT $1,id,CASE WHEN id=$2 THEN 'owner' ELSE 'member' END FROM unnest($3::bigint[]) id", group, ids[0], ids); err != nil {
		b.Fatal(err)
	}
	token, err := authx.Sign("invite-benchmark-fixture", ids[0], prefix+"1", "fixture")
	if err != nil {
		b.Fatal(err)
	}
	s := &server{db: db, redis: rdb, limiter: ratelimit.Limiter{Redis: rdb}}
	handler := authx.Middleware("invite-benchmark-fixture", http.HandlerFunc(s.inviteCall))
	for _, n := range []int{1, 16, 32} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			callID, err := secureID("call_", 16)
			if err != nil {
				b.Fatal(err)
			}
			room, err := secureID("cn_", 16)
			if err != nil {
				b.Fatal(err)
			}
			if _, err = db.Exec(ctx, "INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room) VALUES($1,$2,$3,'audio','active',$4)", callID, group, ids[0], room); err != nil {
				b.Fatal(err)
			}
			b.Cleanup(func() {
				if _, e := db.Exec(ctx, "DELETE FROM call_sessions WHERE id=$1", callID); e != nil {
					b.Error(e)
				}
			})
			if _, err = db.Exec(ctx, "INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW())", callID, ids[0]); err != nil {
				b.Fatal(err)
			}
			targets := ids[1 : n+1]
			raw, err := json.Marshal(map[string][]int64{"userIds": targets})
			if err != nil {
				b.Fatal(err)
			}
			lat := make([]int64, b.N)
			var sql, trips, commands int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				b.StopTimer()
				bucket := time.Now().Unix() / 60
				if e := rdb.Del(ctx, fmt.Sprintf("chatnet:rate:call-invite:%d:u:%d", bucket, ids[0])).Err(); e != nil {
					b.Fatal(e)
				}
				q.queries.Store(0)
				rt.trips.Store(0)
				rt.commands.Store(0)
				b.StartTimer()
				start := time.Now()
				req := httptest.NewRequest("POST", "/api/calls/"+callID+"/invite", strings.NewReader(string(raw)))
				req.SetPathValue("id", callID)
				req.Header.Set("Authorization", "Bearer "+token)
				rec := httptest.NewRecorder()
				handler.ServeHTTP(rec, req)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				sql += q.queries.Load()
				trips += rt.trips.Load()
				commands += rt.commands.Load()
				var response struct {
					Invited []int64 `json:"invitedUserIds"`
				}
				if rec.Code != 200 || json.Unmarshal(rec.Body.Bytes(), &response) != nil || len(response.Invited) != len(targets) {
					b.Fatalf("invite response status=%d count=%d", rec.Code, len(response.Invited))
				}
				for j, id := range targets {
					if response.Invited[j] != id {
						b.Fatal("invitation order changed")
					}
				}
				if tag, e := db.Exec(ctx, "DELETE FROM call_participants WHERE call_id=$1 AND user_id<>$2", callID, ids[0]); e != nil || tag.RowsAffected() != int64(n) {
					b.Fatal("invite rows", tag, e)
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
