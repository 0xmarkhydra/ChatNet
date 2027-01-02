package httpx

import (
	"context"
	"errors"
	"net"
	"net/http"
	"sync/atomic"
	"testing"
	"time"

	"chatnet/internal/database"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// Real observers must finish before the server returns and must not open
// dependency connections merely to report a process-local snapshot.
func TestPoolObserversGracefulShutdownWithoutDial(t *testing.T) {
	var attempts atomic.Int32
	dial := func(context.Context, string, string) (net.Conn, error) {
		attempts.Add(1)
		return nil, errors.New("unexpected dependency dial")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	cfg, err := pgxpool.ParseConfig("postgres://fixture@127.0.0.1:1/test_observer?sslmode=disable")
	if err != nil {
		t.Fatal(err)
	}
	cfg.MinConns = 0
	cfg.MaxConns = 1
	cfg.ConnConfig.DialFunc = dial
	pool, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatal(err)
	}
	defer pool.Close()
	cache := redis.NewClient(&redis.Options{Addr: "127.0.0.1:1", Dialer: dial, MinIdleConns: 0})
	defer cache.Close()
	stream := redis.NewClient(&redis.Options{Addr: "127.0.0.1:1", Dialer: dial, MinIdleConns: 0})
	defer stream.Close()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	runCtx, stop := context.WithCancel(ctx)
	defer stop()
	workers := []func(context.Context){database.ObservePool("fixture", pool), redisx.ObservePool("fixture", "regular", cache), redisx.ObservePool("fixture", "stream", stream), redisx.ObservePool("fixture", "optional", nil)}
	var returned atomic.Int32
	for i, worker := range workers {
		workers[i] = func(ctx context.Context) { defer returned.Add(1); worker(ctx) }
	}
	done := make(chan error, 1)
	go func() {
		done <- serve(runCtx, &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { w.WriteHeader(http.StatusNoContent) })}, listener, workers...)
	}()
	transport := &http.Transport{}
	defer transport.CloseIdleConnections()
	client := &http.Client{Timeout: time.Second, Transport: transport}
	res, err := client.Get("http://" + listener.Addr().String())
	if err != nil {
		t.Fatal(err)
	}
	res.Body.Close()
	if res.StatusCode != http.StatusNoContent {
		t.Fatalf("status %d", res.StatusCode)
	}
	stop()
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-ctx.Done():
		t.Fatal("observer workers did not drain")
	}
	if got := returned.Load(); got != int32(len(workers)) {
		t.Fatalf("returned workers %d", got)
	}
	if got := attempts.Load(); got != 0 {
		t.Fatalf("observer unexpectedly dialed %d times", got)
	}
}
