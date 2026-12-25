package ratelimit

import (
	"context"
	"fmt"
	"os"
	"sync"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

func TestDisabledLimiter(t *testing.T) {
	for _, tc := range []struct {
		limiter Limiter
		limit   int64
		window  time.Duration
	}{
		{Limiter{}, 1, time.Second},
		{Limiter{Redis: &redis.Client{}}, 0, time.Second},
		{Limiter{Redis: &redis.Client{}}, 1, 0},
		{Limiter{Redis: &redis.Client{}}, 1, -time.Second},
	} {
		allowed, count, err := tc.limiter.Allow(context.Background(), "fixture", "viewer", tc.limit, tc.window)
		if !allowed || count != 0 || err != nil {
			t.Fatalf("disabled limiter = %t, %d, %v", allowed, count, err)
		}
	}
}

func TestLimiterRedisErrorFailsClosed(t *testing.T) {
	client := redis.NewClient(&redis.Options{Addr: "127.0.0.1:1"})
	if err := client.Close(); err != nil {
		t.Fatal(err)
	}
	allowed, count, err := (Limiter{Redis: client}).Allow(context.Background(), "fixture", "viewer", 1, time.Second)
	if err == nil || allowed || count != 0 {
		t.Fatalf("redis failure must deny request: %t,%d,%v", allowed, count, err)
	}
}

func fixtureRedis(t *testing.T) (*redis.Client, string) {
	t.Helper()
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	client := redis.NewClient(&redis.Options{Addr: addr})
	if err := client.Ping(context.Background()).Err(); err != nil {
		client.Close()
		t.Fatal(err)
	}
	scope := fmt.Sprintf("limiter_fixture_%d", time.Now().UnixNano())
	t.Cleanup(func() {
		defer client.Close()
		ctx := context.Background()
		iter := client.Scan(ctx, 0, "chatnet:rate:"+scope+":*", 100).Iterator()
		for iter.Next(ctx) {
			if err := client.Del(ctx, iter.Val()).Err(); err != nil {
				t.Error(err)
			}
		}
		if err := iter.Err(); err != nil {
			t.Error(err)
		}
	})
	return client, scope
}

func TestLimiterSubsecondWindowIntegration(t *testing.T) {
	client, scope := fixtureRedis(t)
	for _, window := range []time.Duration{time.Nanosecond, time.Millisecond, 500 * time.Millisecond, 999 * time.Millisecond, time.Second, 1500 * time.Millisecond} {
		t.Run(window.String(), func(t *testing.T) {
			allowed, count, err := (Limiter{Redis: client}).Allow(context.Background(), scope, window.String(), 1, window)
			if err != nil || !allowed || count != 1 {
				t.Fatalf("first window request = %t,%d,%v", allowed, count, err)
			}
		})
	}
}

func TestLimiterConcurrentQuotaIntegration(t *testing.T) {
	client, scope := fixtureRedis(t)
	ctx := context.Background()
	limiter := Limiter{Redis: client}
	const requests = 128
	const limit = 17
	// Keep this run away from the edge of a fixed bucket even if started
	// just before midnight. Only fixture keys are deleted during cleanup.
	window := 24 * time.Hour
	for time.Now().Unix()%int64(window.Seconds()) > int64(window.Seconds())-60 {
		window += time.Hour
	}
	type result struct {
		allowed bool
		count   int64
		err     error
	}
	results := make(chan result, requests)
	var wg sync.WaitGroup
	for i := 0; i < requests; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			allowed, count, err := limiter.Allow(ctx, scope, " viewer ", limit, window)
			results <- result{allowed, count, err}
		}()
	}
	wg.Wait()
	close(results)
	seen := make(map[int64]bool, requests)
	allowedCount := 0
	for r := range results {
		if r.err != nil || r.count < 1 || r.count > requests || seen[r.count] || r.allowed != (r.count <= limit) {
			t.Fatalf("unexpected concurrent quota result: %+v", r)
		}
		seen[r.count] = true
		if r.allowed {
			allowedCount++
		}
	}
	if len(seen) != requests || allowedCount != limit {
		t.Fatalf("unique counts=%d, allowed=%d", len(seen), allowedCount)
	}
	key := fmt.Sprintf("chatnet:rate:%s:%d:viewer", scope, time.Now().Unix()/int64(window.Seconds()))
	if ttl, err := client.TTL(ctx, key).Result(); err != nil || ttl <= 0 || ttl > window+30*time.Second {
		t.Fatalf("fixture quota TTL=%s, error=%v", ttl, err)
	}
	allowed, count, err := limiter.Allow(ctx, scope, "other", 1, window)
	if err != nil || !allowed || count != 1 {
		t.Fatal("quota leaked between subjects")
	}
	allowed, count, err = limiter.Allow(ctx, scope, " ", 1, window)
	if err != nil || !allowed || count != 1 {
		t.Fatal("empty subject did not use independent unknown bucket")
	}
}
