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
	"strconv"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"chatnet/internal/onesignalx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func BenchmarkCreateGroupFriends(b *testing.B) { benchmarkGroupFriends(b, false) }
func BenchmarkAddGroupFriends(b *testing.B)    { benchmarkGroupFriends(b, true) }

func benchmarkGroupFriends(b *testing.B, add bool) {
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
	rt := &conversationRedisTrace{}
	rdb.AddHook(rt)
	prefix := fmt.Sprintf("groupbench_%d", time.Now().UnixNano())
	var users []int64
	var names []string
	b.Cleanup(func() {
		if len(users) > 0 {
			if _, err := db.Exec(ctx, `DELETE FROM conversations WHERE created_by=$1`, users[0]); err != nil {
				b.Error(err)
			}
			if _, err := db.Exec(ctx, `DELETE FROM users WHERE id=ANY($1::bigint[])`, users); err != nil {
				b.Error(err)
			}
		}
	})
	for i := 0; i <= 50; i++ {
		name := fmt.Sprintf("%s_%d", prefix, i)
		var id int64
		if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
			b.Fatal(err)
		}
		users = append(users, id)
		names = append(names, name)
		if i > 0 {
			if _, err := db.Exec(ctx, `INSERT INTO friend_connections(user_low,user_high,requested_by,status) VALUES($1,$2,$1,'accepted')`, users[0], id); err != nil {
				b.Fatal(err)
			}
		}
	}
	token, err := authx.Sign("fixture-only", users[0], names[0], "owner")
	if err != nil {
		b.Fatal(err)
	}
	s := &server{db: db, redis: rdb, push: onesignalx.New("", "")}
	handler := s.createGroup
	if add {
		handler = s.addGroupMembers
	}
	h := authx.Middleware("fixture-only", http.HandlerFunc(handler))
	for _, n := range []int{10, 50} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			var groupID int64
			if add {
				if err := db.QueryRow(ctx, `INSERT INTO conversations(type,name,created_by) VALUES('group','fixture group',$1) RETURNING id`, users[0]).Scan(&groupID); err != nil {
					b.Fatal(err)
				}
				if _, err := db.Exec(ctx, `INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')`, groupID, users[0]); err != nil {
					b.Fatal(err)
				}
			}
			raw, err := json.Marshal(map[string]any{"name": "fixture group", "usernames": names[1 : n+1]})
			if err != nil {
				b.Fatal(err)
			}
			lat := make([]int64, b.N)
			var q, trips, commands int64
			b.ReportAllocs()
			b.ResetTimer()
			for i := range lat {
				qt.queries.Store(0)
				rt.trips.Store(0)
				rt.commands.Store(0)
				start := time.Now()
				req := httptest.NewRequest(http.MethodPost, "/api/conversations/groups", bytes.NewReader(raw))
				if add {
					req = httptest.NewRequest(http.MethodPost, fmt.Sprintf("/api/conversations/%d/members", groupID), bytes.NewReader(raw))
					req.SetPathValue("id", strconv.FormatInt(groupID, 10))
				}
				req.Header.Set("Authorization", "Bearer "+token)
				w := httptest.NewRecorder()
				h.ServeHTTP(w, req)
				lat[i] = time.Since(start).Nanoseconds()
				b.StopTimer()
				q += qt.queries.Load()
				trips += rt.trips.Load()
				commands += rt.commands.Load()
				if add {
					var got struct {
						Added []int64 `json:"addedUserIds"`
						Count int     `json:"memberCount"`
					}
					if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &got) != nil || len(got.Added) != n || got.Count != n+1 {
						b.Fatalf("status=%d response=%s", w.Code, w.Body.String())
					}
					if _, err := db.Exec(ctx, `DELETE FROM conversation_members WHERE conversation_id=$1 AND user_id<>$2`, groupID, users[0]); err != nil {
						b.Fatal(err)
					}
					if _, err := db.Exec(ctx, `DELETE FROM group_admin_audit WHERE conversation_id=$1`, groupID); err != nil {
						b.Fatal(err)
					}
				} else {
					var got conversation
					if w.Code != 201 || json.Unmarshal(w.Body.Bytes(), &got) != nil || got.MemberCount != n+1 {
						b.Fatalf("status=%d response=%s", w.Code, w.Body.String())
					}
					if _, err := db.Exec(ctx, `DELETE FROM conversations WHERE id=$1`, got.ID); err != nil {
						b.Fatal(err)
					}
				}
				b.StartTimer()
			}
			b.StopTimer()
			slices.Sort(lat)
			b.ReportMetric(float64(q)/float64(b.N), "sql-queries/op")
			b.ReportMetric(float64(trips)/float64(b.N), "redis-trips/op")
			b.ReportMetric(float64(commands)/float64(b.N), "redis-commands/op")
			for _, p := range []int{50, 95, 99} {
				b.ReportMetric(float64(lat[(p*b.N+99)/100-1]), fmt.Sprintf("p%d-ns", p))
			}
		})
	}
}
