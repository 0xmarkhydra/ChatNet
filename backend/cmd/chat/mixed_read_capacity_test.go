package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"runtime"
	"slices"
	"sync"
	"testing"
	"time"

	"chatnet/internal/authx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// Isolated read-only mixed workload after synthetic fixture setup. This measures
// in-process handlers with actual dependencies, not HTTP network or production capacity.
func TestPhase3MixedReadCapacity(t *testing.T) {
	if os.Getenv("CHATNET_PHASE3_K01B") != "isolated-disposable" {
		t.Skip("dedicated K01 fixture required")
	}
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	cfg, err := parseChatVolumeFixtureConfig(dsn)
	if err != nil || cfg.ConnConfig.Host != "127.0.0.1" || cfg.ConnConfig.Port != 5432 || cfg.ConnConfig.Database != "test_phase3_k01b" || len(cfg.ConnConfig.Fallbacks) != 0 || len(cfg.ConnConfig.RuntimeParams) != 0 || os.Getenv("CHATNET_TEST_REDIS_ADDR") != "127.0.0.1:6379" {
		t.Fatal("wrong isolated fixture")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	admin, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	var name, marker string
	err = admin.QueryRow(ctx, "SELECT current_database(), COALESCE(shobj_description(oid,'pg_database'),'') FROM pg_database WHERE datname=current_database()").Scan(&name, &marker)
	admin.Close()
	if err != nil || name != "test_phase3_k01b" || marker != "chatnet-disposable-migration-fixture" {
		t.Fatal("marker required")
	}
	cache := redis.NewClient(&redis.Options{Addr: "127.0.0.1:6379", DB: 15, PoolSize: 8, MaxActiveConns: 8, MaxRetries: -1})
	defer cache.Close()
	if n, err := cache.DBSize(ctx).Result(); err != nil || n != 0 {
		t.Fatal("empty dedicated Redis DB required")
	}
	t.Setenv("CHATNET_CONTACTS_ENTITY_PILOT", "1")
	f := newProfileFriendVolumeFixture(t, 100, 0)
	f.s.redis = cache
	f.check(t, false)
	f.check(t, true)
	call := func(kind int) *httptest.ResponseRecorder {
		if kind < 2 {
			return f.get(kind == 1)
		}
		c, stop := context.WithTimeout(context.Background(), 15*time.Second)
		defer stop()
		path := "/api/friends"
		h := f.s.listFriends
		if kind == 3 {
			path = "/api/v1/entities/contacts?limit=100"
			h = f.s.listEntityContacts
		}
		r := httptest.NewRequest("GET", path, nil).WithContext(c)
		r.Header.Set("Authorization", "Bearer "+f.ownerToken)
		w := httptest.NewRecorder()
		authx.Middleware("profile-friend-volume", http.HandlerFunc(h)).ServeHTTP(w, r)
		return w
	}
	names := [4]string{"profile_viewer", "profile_owner", "friends", "contacts_pilot"}
	want := [4][]byte{}
	headers := [4]string{}
	tags := [4]string{}
	for kind := range names {
		w := call(kind)
		if w.Code != 200 {
			t.Fatalf("baseline %s status %d", names[kind], w.Code)
		}
		want[kind] = bytes.Clone(w.Body.Bytes())
		headers[kind] = w.Header().Get("Cache-Control")
		tags[kind] = w.Header().Get("ETag")
	}
	var friends []struct {
		ID             int64
		Online         bool
		BlockedByMe    bool
		BlockedByOther bool
	}
	if err := json.Unmarshal(want[2], &friends); err != nil || len(friends) != 85 {
		t.Fatalf("legacy friend shape count=%d err=%v", len(friends), err)
	}
	ids := map[int64]bool{}
	for _, v := range friends {
		_, exists := ids[v.ID]
		if v.ID <= 0 || exists || v.Online {
			t.Fatal("invalid baseline friend identity or presence")
		}
		ids[v.ID] = !v.BlockedByMe && !v.BlockedByOther
	}
	var contacts struct {
		Has    map[string][]int64
		Object map[string]map[string]json.RawMessage
		Meta   struct{ HasMore bool }
	}
	if err := json.Unmarshal(want[3], &contacts); err != nil || int64(len(contacts.Has["contact:all"])) != f.wantFriends || contacts.Meta.HasMore || len(contacts.Object["user"]) != int(f.wantFriends) || len(contacts.Object["contact"]) != int(f.wantFriends) || tags[3] == "" {
		t.Fatalf("normalized contacts baseline shape mismatch: %v", err)
	}
	seen := map[int64]bool{}
	for _, id := range contacts.Has["contact:all"] {
		if !ids[id] || seen[id] || contacts.Object["user"][fmt.Sprint(id)] == nil || contacts.Object["contact"][fmt.Sprint(id)] == nil {
			t.Fatal("invalid normalized contact identity or blocked relationship")
		}
		seen[id] = true
	}
	const requests = 240
	for run, workers := range []int{1, 4, 8, 8, 4, 1} {
		t.Run(fmt.Sprintf("run_%d_workers_%d", run+1, workers), func(t *testing.T) {
			lat := make([]int64, requests)
			valid := make([]bool, requests)
			f.trace.queries.Store(0)
			beforeDB := f.db.Stat()
			beforeRedis := cache.PoolStats()
			var before, after runtime.MemStats
			runtime.ReadMemStats(&before)
			start := time.Now()
			var wg sync.WaitGroup
			for worker := range workers {
				wg.Add(1)
				go func() {
					defer wg.Done()
					for i := worker; i < requests; i += workers {
						kind := (i + i/8) % 4
						begin := time.Now()
						w := call(kind)
						lat[i] = time.Since(begin).Nanoseconds()
						valid[i] = w.Code == 200 && w.Header().Get("Cache-Control") == headers[kind] && w.Header().Get("ETag") == tags[kind] && bytes.Equal(w.Body.Bytes(), want[kind])
					}
				}()
			}
			wg.Wait()
			elapsed := time.Since(start)
			runtime.ReadMemStats(&after)
			afterDB := f.db.Stat()
			afterRedis := cache.PoolStats()
			for i, ok := range valid {
				if !ok {
					t.Fatalf("mixed result mismatch index=%d type=%s", i, names[(i+i/8)%4])
				}
			}
			q := f.trace.queries.Load()
			if q <= 0 || q > requests*5 || afterDB.AcquiredConns() != 0 || afterDB.CanceledAcquireCount() != beforeDB.CanceledAcquireCount() || afterRedis.Timeouts != beforeRedis.Timeouts || afterRedis.Hits+afterRedis.Misses <= beforeRedis.Hits+beforeRedis.Misses || afterRedis.IdleConns != afterRedis.TotalConns {
				t.Fatalf("unexpected pool or SQL counters queries=%d acquired=%d redis before=%+v after=%+v", q, afterDB.AcquiredConns(), beforeRedis, afterRedis)
			}
			percent := func(a []int64, p int) time.Duration { return time.Duration(a[(p*len(a)+99)/100-1]) }
			for k, name := range names {
				a := make([]int64, 0, requests/4)
				for i := range lat {
					if (i+i/8)%4 == k {
						a = append(a, lat[i])
					}
				}
				if len(a) != requests/4 {
					t.Fatalf("class=%s incorrect sample count %d", name, len(a))
				}
				slices.Sort(a)
				t.Logf("class=%s n=%d p50=%s p95=%s p99=%s", name, len(a), percent(a, 50), percent(a, 95), percent(a, 99))
			}
			slices.Sort(lat)
			t.Logf("mixed run=%d workers=%d n=%d elapsed=%s rps=%.2f p50=%s p95=%s p99=%s sql_per_request=%.3f alloc_bytes_per_request=%.0f pg_acquire=%d pg_empty=%d pg_cancel=%d pg_acquire_us=%d redis_hit=%d redis_miss=%d redis_timeout=%d redis_total=%d", run+1, workers, requests, elapsed, requests/elapsed.Seconds(), percent(lat, 50), percent(lat, 95), percent(lat, 99), float64(q)/requests, float64(after.TotalAlloc-before.TotalAlloc)/requests, afterDB.AcquireCount()-beforeDB.AcquireCount(), afterDB.EmptyAcquireCount()-beforeDB.EmptyAcquireCount(), afterDB.CanceledAcquireCount()-beforeDB.CanceledAcquireCount(), (afterDB.AcquireDuration() - beforeDB.AcquireDuration()).Microseconds(), afterRedis.Hits-beforeRedis.Hits, afterRedis.Misses-beforeRedis.Misses, afterRedis.Timeouts-beforeRedis.Timeouts, afterRedis.TotalConns)
		})
	}
	end, stop := context.WithTimeout(context.Background(), 5*time.Second)
	defer stop()
	if n, err := cache.DBSize(end).Result(); err != nil || n != 0 {
		t.Fatal("unexpected Redis writes")
	}
	if t.Failed() {
		return
	}
	t.Log("mixed parity=1440 redis_keys=0")
}
