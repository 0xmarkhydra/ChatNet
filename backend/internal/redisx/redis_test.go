package redisx

import (
	"context"
	"net"
	"os"
	"strings"
	"testing"
	"time"
)

func TestOpenRejectsInvalidRedisURL(t *testing.T) {
	t.Setenv("REDIS_URL", "not-a-redis-url")
	t.Setenv("REDIS_ADDR", "127.0.0.1:1")
	if client, err := Open(context.Background()); err == nil {
		client.Close()
		t.Fatal("accepted invalid Redis URL")
	}
}

func TestOpenReportsLocalConnectionFailure(t *testing.T) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	addr := l.Addr().String()
	if err := l.Close(); err != nil {
		t.Fatal(err)
	}
	t.Setenv("REDIS_URL", "")
	t.Setenv("REDIS_ADDR", addr)
	ctx, cancel := context.WithTimeout(context.Background(), time.Second)
	defer cancel()
	client, err := Open(ctx)
	if client != nil {
		client.Close()
		t.Fatal("closed loopback address unexpectedly returned a client")
	}
	if err == nil || !strings.Contains(err.Error(), "cannot connect to redis:") {
		t.Fatalf("unexpected connection error: %v", err)
	}
}

func TestOpenFixtureAddressAndURLIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	for _, tc := range []struct{ name, url, addr string }{{"address", "", " " + addr + " "}, {"url-precedence", " redis://" + addr + " ", "127.0.0.1:1"}} {
		t.Run(tc.name, func(t *testing.T) {
			t.Setenv("REDIS_URL", tc.url)
			t.Setenv("REDIS_ADDR", tc.addr)
			client, err := Open(context.Background())
			if err != nil {
				t.Fatal(err)
			}
			defer client.Close()
			if pong, err := client.Ping(context.Background()).Result(); err != nil || pong != "PONG" {
				t.Fatalf("unexpected fixture ping: %q %v", pong, err)
			}
		})
	}
}

func TestIndependentClientsPreserveExplicitDisabledOptions(t *testing.T) {
	t.Setenv("REDIS_URL", "redis://127.0.0.1:1/15?pool_size=1&max_active_conns=1&max_retries=-1&read_timeout=-1&write_timeout=-1&min_retry_backoff=-1&max_retry_backoff=-1")
	for range 2 {
		client, err := NewClientFromEnv()
		if err != nil {
			t.Fatal(err)
		}
		defer client.Close()
		opt := client.Options()
		if opt.DB != 15 || opt.PoolSize != 1 || opt.MaxActiveConns != 1 || opt.MaxRetries != 0 || opt.ReadTimeout != 0 || opt.WriteTimeout != 0 || opt.MinRetryBackoff != 0 || opt.MaxRetryBackoff != 0 {
			t.Fatal("explicit disabled settings must not be reinitialized with defaults")
		}
	}
}
