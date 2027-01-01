package redisx

import (
	"context"
	"fmt"
	"net"
	"os"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

// Exercise the actual publish script rather than duplicating its trimming and TTL logic.
func TestPublishRealtimeRetentionIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	host, _, err := net.SplitHostPort(addr)
	if err != nil || (host != "localhost" && !net.ParseIP(host).IsLoopback()) {
		t.Fatal("requires loopback disposable Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	client := redis.NewClient(&redis.Options{Addr: addr, DB: 15})
	defer client.Close()
	user := time.Now().UnixNano()
	key := RealtimeStreamKey(user)
	if n, err := client.Exists(ctx, key).Result(); err != nil || n != 0 {
		t.Fatalf("fixture key must be absent: n=%d err=%v", n, err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		if err := client.Del(cleanup, key).Err(); err != nil {
			t.Errorf("cleanup owned key: %v", err)
		}
	}()
	now, err := client.Time(ctx).Result()
	if err != nil {
		t.Fatal(err)
	}
	oldID := fmt.Sprintf("%d-0", now.Add(-25*time.Hour).UnixMilli())
	if err := client.XAdd(ctx, &redis.XAddArgs{Stream: key, ID: oldID, Values: map[string]any{"data": "stale"}}).Err(); err != nil {
		t.Fatal(err)
	}
	if err := PublishRealtime(ctx, client, user, "event-0"); err != nil {
		t.Fatal(err)
	}
	entries, err := client.XRange(ctx, key, "-", "+").Result()
	if err != nil || len(entries) != 1 || entries[0].Values["data"] != "event-0" {
		t.Fatalf("old entry must be trimmed: entries=%d err=%v", len(entries), err)
	}
	for first := 1; first <= 1001; first += 50 {
		_, err := client.Pipelined(ctx, func(pipe redis.Pipeliner) error {
			for i := first; i < first+50 && i <= 1001; i++ {
				if err := PublishRealtime(ctx, pipe, user, fmt.Sprintf("event-%d", i)); err != nil {
					return err
				}
			}
			return nil
		})
		if err != nil {
			t.Fatal(err)
		}
	}
	entries, err = client.XRange(ctx, key, "-", "+").Result()
	if err != nil || len(entries) != 1000 {
		t.Fatalf("retained count=%d err=%v", len(entries), err)
	}
	for i, entry := range entries {
		if want := fmt.Sprintf("event-%d", i+2); entry.Values["data"] != want {
			t.Fatalf("retained entry %d does not match expected order", i)
		}
	}
	checkTTL := func() {
		t.Helper()
		ttl, err := client.PTTL(ctx, key).Result()
		if err != nil || ttl <= 23*time.Hour+59*time.Minute || ttl > 24*time.Hour {
			t.Fatalf("retention TTL=%s err=%v", ttl, err)
		}
	}
	checkTTL()
	// Shorten only this disposable key to exercise expiry without a day-long test.
	if ok, err := client.PExpire(ctx, key, 50*time.Millisecond).Result(); err != nil || !ok {
		t.Fatalf("fixture expiry: %t %v", ok, err)
	}
	deadline := time.Now().Add(2 * time.Second)
	for {
		n, err := client.Exists(ctx, key).Result()
		if err != nil {
			t.Fatal(err)
		}
		if n == 0 {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("fixture key did not expire")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := PublishRealtime(ctx, client, user, "cold-refill"); err != nil {
		t.Fatal(err)
	}
	entries, err = client.XRange(ctx, key, "-", "+").Result()
	if err != nil || len(entries) != 1 || entries[0].Values["data"] != "cold-refill" {
		t.Fatalf("cold refill entries=%d err=%v", len(entries), err)
	}
	checkTTL()
}
