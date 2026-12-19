package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"net/netip"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

func presenceTestLoopbackAddress(raw string) bool {
	addr, err := netip.ParseAddrPort(raw)
	return err == nil && addr.Addr().IsLoopback() && addr.Port() != 0
}

func TestPresenceTestLoopbackAddress(t *testing.T) {
	for _, tc := range []struct {
		raw string
		ok  bool
	}{
		{"127.0.0.1:6379", true},
		{"[::1]:6379", true},
		{"127.0.0.1:0", false},
		{"127.0.0.1", false},
		{"localhost:6379", false},
		{"redis://127.0.0.1:6379", false},
		{"192.0.2.1:6379", false},
		{"0.0.0.0:6379", false},
	} {
		if got := presenceTestLoopbackAddress(tc.raw); got != tc.ok {
			t.Errorf("presenceTestLoopbackAddress(%q) = %t; want %t", tc.raw, got, tc.ok)
		}
	}
}

func presenceTestRedis(t *testing.T, ctx context.Context) *redis.Client {
	t.Helper()
	if addr := os.Getenv("CHATNET_TEST_REDIS_ADDR"); addr != "" {
		if !presenceTestLoopbackAddress(addr) {
			t.Fatal("CHATNET_TEST_REDIS_ADDR must be a numeric loopback address with a nonzero port")
		}
		client := redis.NewClient(&redis.Options{
			Addr: addr, ContextTimeoutEnabled: true, MaxRetries: -1,
		})
		t.Cleanup(func() { _ = client.Close() })
		if err := client.Ping(ctx).Err(); err != nil {
			t.Fatalf("explicit test Redis fixture unavailable: %v", err)
		}
		return client
	}

	bin, err := exec.LookPath("redis-server")
	if err != nil {
		t.Skip("redis-server unavailable")
	}
	dir := t.TempDir()
	socket := filepath.Join(dir, "p.sock")
	cmd := exec.Command(bin, "--port", "0", "--unixsocket", socket, "--save", "", "--dir", dir)
	if err := cmd.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = cmd.Process.Kill(); _ = cmd.Wait() })
	client := redis.NewClient(&redis.Options{Network: "unix", Addr: socket, ContextTimeoutEnabled: true})
	t.Cleanup(func() { _ = client.Close() })
	for i := 0; i < 50 && client.Ping(ctx).Err() != nil; i++ {
		time.Sleep(20 * time.Millisecond)
	}
	return client
}

func TestPresenceLeases(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	client := presenceTestRedis(t, ctx)
	var nonce [16]byte
	if _, err := rand.Read(nonce[:]); err != nil {
		t.Fatal(err)
	}
	key := "chatnet:test:presence:" + hex.EncodeToString(nonce[:])
	keys := []string{key, key + ":streams", key + ":offlineSince"}
	t.Cleanup(func() {
		cleanup, cancel := context.WithTimeout(context.Background(), 2*time.Second)
		defer cancel()
		if err := client.Del(cleanup, keys...).Err(); err != nil {
			t.Errorf("clean up presence test keys: %v", err)
		}
	})
	check := func(id string, on bool, want int) {
		t.Helper()
		got, err := presenceLease.Run(ctx, client, keys, id, on).Int()
		if err != nil || got != want {
			t.Fatalf("lease %s %t: got %d expected %d error %v", id, on, got, want, err)
		}
	}
	check("phone", true, 1)
	check("phone", true, 0)
	check("web", true, 0)
	check("web", false, 0)
	if client.Exists(ctx, key).Val() != 1 || client.TTL(ctx, key).Val() <= 0 {
		t.Fatal("missing active lease")
	}
	if since := client.Get(ctx, keys[2]).Val(); since == "" {
		t.Fatal("missing fallback for expired streams")
	}
	check("phone", false, -1)
	since, err := client.Get(ctx, keys[2]).Int64()
	if err != nil || time.Since(time.Unix(since, 0)).Abs() > 5*time.Second {
		t.Fatalf("unexpected offline time %d: %v", since, err)
	}
	check("phone", false, 0)
	if client.Exists(ctx, keys[:2]...).Val() != 0 {
		t.Fatal("stale presence")
	}
}
