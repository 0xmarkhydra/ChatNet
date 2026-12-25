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
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

type currentCallsTestFixture struct {
	server   *server
	token    string
	expected map[string]bool
	q        *expiryQueryTrace
	r        *expiryRedisTrace
}

func newCurrentCallsTestFixture(t testing.TB, n int) currentCallsTestFixture {
	t.Helper()
	dsn, addr := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if dsn == "" || addr == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx := context.Background()
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	if name := cfg.ConnConfig.Database; name != "chatnet_it" && !strings.HasPrefix(name, "test_") {
		t.Fatal("requires a disposable integration database")
	}
	q := &expiryQueryTrace{}
	cfg.ConnConfig.Tracer = q
	db, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(db.Close)
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	rdb := redis.NewClient(&redis.Options{Addr: addr})
	t.Cleanup(func() { rdb.Close() })
	rtrace := &expiryRedisTrace{}
	rdb.AddHook(rtrace)
	if err = rdb.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	name := fmt.Sprintf("current_calls_fixture_%d", time.Now().UnixNano())
	var user int64
	if err = db.QueryRow(ctx, "INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'!',$2) RETURNING id", name+"@example.invalid", name).Scan(&user); err != nil {
		t.Fatal(err)
	}
	var rooms []int64
	var keys []string
	t.Cleanup(func() {
		if len(keys) > 0 {
			if err := rdb.Del(ctx, keys...).Err(); err != nil {
				t.Error(err)
			}
		}
		if _, err := db.Exec(ctx, "DELETE FROM conversations WHERE id=ANY($1::bigint[])", rooms); err != nil {
			t.Error(err)
		}
		if _, err := db.Exec(ctx, "DELETE FROM users WHERE id=$1", user); err != nil {
			t.Error(err)
		}
	})
	expected := make(map[string]bool, n)
	for i := 0; i < n; i++ {
		var room int64
		if err = db.QueryRow(ctx, "INSERT INTO conversations(type,name,created_by) VALUES('group','fixture',$1) RETURNING id", user).Scan(&room); err != nil {
			t.Fatal(err)
		}
		rooms = append(rooms, room)
		if _, err = db.Exec(ctx, "INSERT INTO conversation_members(conversation_id,user_id,role) VALUES($1,$2,'owner')", room, user); err != nil {
			t.Fatal(err)
		}
		callID, err := secureID("call_", 16)
		if err != nil {
			t.Fatal(err)
		}
		liveRoom, err := secureID("cn_", 16)
		if err != nil {
			t.Fatal(err)
		}
		if _, err = db.Exec(ctx, "INSERT INTO call_sessions(id,conversation_id,created_by,media_type,status,livekit_room) VALUES($1,$2,$3,'audio','ringing',$4)", callID, room, user, liveRoom); err != nil {
			t.Fatal(err)
		}
		if _, err = db.Exec(ctx, "INSERT INTO call_participants(call_id,user_id,role,joined_at) VALUES($1,$2,'host',NOW())", callID, user); err != nil {
			t.Fatal(err)
		}
		// The existing readiness field tests key existence only; no crypto is enabled.
		expected[callID] = i%2 == 0
		key := publicKeyRedisKey(callID, user)
		keys = append(keys, key)
		if expected[callID] {
			if i%4 == 0 {
				err = rdb.HSet(ctx, key, "fixture", "true").Err()
			} else {
				err = rdb.Set(ctx, key, "fixture", time.Minute).Err()
			}
			if err != nil {
				t.Fatal(err)
			}
		}
	}
	token, err := authx.Sign("fixture-only", user, name, name)
	if err != nil {
		t.Fatal(err)
	}
	return currentCallsTestFixture{server: &server{db: db, redis: rdb}, token: token, expected: expected, q: q, r: rtrace}
}

func checkCurrentCallsFixture(t testing.TB, f currentCallsTestFixture, handler http.Handler, expectReady bool) {
	t.Helper()
	req := httptest.NewRequest("GET", "/api/calls/current", nil)
	req.Header.Set("Authorization", "Bearer "+f.token)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	var got []callView
	if rec.Code != 200 || json.Unmarshal(rec.Body.Bytes(), &got) != nil || len(got) != len(f.expected) || strings.Contains(rec.Body.String(), `"roomName"`) {
		t.Fatalf("current call response status=%d count=%d", rec.Code, len(got))
	}
	seen := map[string]bool{}
	for _, v := range got {
		ready, ok := f.expected[v.ID]
		if !ok || seen[v.ID] || !v.Joined || v.Role != "host" || !v.CanEnd || v.Incoming || v.Configured || v.Status != "ringing" || v.E2EEReady != (ready && expectReady) {
			t.Fatalf("unexpected current call view %s readiness=%t", v.ID, v.E2EEReady)
		}
		seen[v.ID] = true
	}
}
func TestCurrentCallsReadyBatchIntegration(t *testing.T) {
	f := newCurrentCallsTestFixture(t, 20)
	h := authx.Middleware("fixture-only", http.HandlerFunc(f.server.currentCalls))
	f.r.trips.Store(0)
	f.r.commands.Store(0)
	checkCurrentCallsFixture(t, f, h, true)
	trips, commands := f.r.trips.Load(), f.r.commands.Load()
	closed := redis.NewClient(&redis.Options{Addr: os.Getenv("CHATNET_TEST_REDIS_ADDR")})
	closed.Close()
	failed := *f.server
	failed.redis = closed
	checkCurrentCallsFixture(t, f, authx.Middleware("fixture-only", http.HandlerFunc(failed.currentCalls)), false)
	if trips != 1 || commands != 20 {
		t.Fatalf("readiness must use one pipeline, trips=%d commands=%d", trips, commands)
	}
}
func BenchmarkCurrentCallsReadiness(b *testing.B) {
	for _, n := range []int{1, 20} {
		b.Run(fmt.Sprint(n), func(b *testing.B) {
			f := newCurrentCallsTestFixture(b, n)
			h := authx.Middleware("fixture-only", http.HandlerFunc(f.server.currentCalls))
			checkCurrentCallsFixture(b, f, h, true)
			f.q.queries.Store(0)
			f.r.commands.Store(0)
			f.r.trips.Store(0)
			latencies := make([]int64, b.N)
			b.ReportAllocs()
			b.ResetTimer()
			for i := range latencies {
				start := time.Now()
				checkCurrentCallsFixture(b, f, h, true)
				latencies[i] = time.Since(start).Nanoseconds()
			}
			b.StopTimer()
			sort.Slice(latencies, func(i, j int) bool { return latencies[i] < latencies[j] })
			b.ReportMetric(float64(latencies[(len(latencies)*95+99)/100-1]), "p95-ns")
			b.ReportMetric(float64(f.q.queries.Load())/float64(b.N), "sql/op")
			b.ReportMetric(float64(f.r.trips.Load())/float64(b.N), "redis-trips/op")
			b.ReportMetric(float64(f.r.commands.Load())/float64(b.N), "redis-commands/op")
		})
	}
}
