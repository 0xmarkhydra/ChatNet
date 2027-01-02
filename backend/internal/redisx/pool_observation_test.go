package redisx

import (
	"context"
	"net"
	"os"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

func TestPoolObservationReportsChangesAndStops(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	ticks := make(chan time.Time)
	samples := []poolObservation{{total: 1, idle: 1}, {total: 1, idle: 1}, {total: 1, timeouts: 1, misses: 1}, {total: 1, idle: 1, hits: 1, misses: 1, timeouts: 1}}
	sampled := make(chan struct{}, 4)
	var got []poolObservation
	done := make(chan struct{})
	go func() {
		defer close(done)
		i := 0
		reportPoolObservations(ctx, ticks, func() poolObservation { v := samples[i]; i++; sampled <- struct{}{}; return v }, func(s poolObservation) { got = append(got, s) })
	}()
	for i := 0; i < 3; i++ {
		select {
		case ticks <- time.Now():
		case <-time.After(time.Second):
			t.Fatal("worker stopped early")
		}
		select {
		case <-sampled:
		case <-time.After(time.Second):
			t.Fatal("not sampled")
		}
	}
	cancel()
	select {
	case <-done:
	case <-time.After(time.Second):
		t.Fatal("worker did not stop")
	}
	if len(got) != 3 || got[0] != samples[0] || got[1] != samples[2] || got[2] != samples[3] {
		t.Fatalf("unexpected samples %+v", got)
	}
	ObservePool("translate", "regular", nil)(context.Background())
}

func TestPoolObservationRedisFixture(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis fixture required")
	}
	host, _, err := net.SplitHostPort(addr)
	if err != nil || host != "127.0.0.1" {
		t.Fatal("loopback fixture required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	client := redis.NewClient(&redis.Options{Addr: addr, DB: 15, PoolSize: 1, MaxActiveConns: 1, PoolTimeout: 50 * time.Millisecond, MaxRetries: -1})
	defer client.Close()
	conn := client.Conn()
	defer conn.Close()
	if err := conn.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	before := observePool(client)
	if before.idle != 0 || before.total != 1 {
		t.Fatalf("unexpected held pool %+v", before)
	}
	if err := client.Ping(ctx).Err(); err == nil {
		t.Fatal("pool wait unexpectedly succeeded")
	}
	blocked := observePool(client)
	if blocked.timeouts != before.timeouts+1 || blocked.total != 1 || blocked.idle != 0 {
		t.Fatalf("pool timeout accounting before=%+v blocked=%+v", before, blocked)
	}
	if err := conn.Close(); err != nil {
		t.Fatal(err)
	}
	if err := client.Ping(ctx).Err(); err != nil {
		t.Fatal(err)
	}
	after := observePool(client)
	if after.total != 1 || after.idle != 1 || after.timeouts != blocked.timeouts || after.hits <= blocked.hits {
		t.Fatalf("pool recovery blocked=%+v after=%+v", blocked, after)
	}
	t.Logf("redis pool sample before=%+v blocked=%+v after=%+v", before, blocked, after)
}
