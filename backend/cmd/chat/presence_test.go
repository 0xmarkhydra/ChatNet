package main

import (
	"context"
	"os/exec"
	"path/filepath"
	"testing"
	"time"

	"github.com/redis/go-redis/v9"
)

func TestPresenceLeases(t *testing.T) {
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
	defer func() { _ = cmd.Process.Kill(); _ = cmd.Wait() }()
	ctx := context.Background()
	client := redis.NewClient(&redis.Options{Network: "unix", Addr: socket})
	defer client.Close()
	for i := 0; i < 50 && client.Ping(ctx).Err() != nil; i++ {
		time.Sleep(20 * time.Millisecond)
	}
	key := presenceKey(7)
	keys := []string{key, key + ":streams", key + ":offlineSince"}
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
