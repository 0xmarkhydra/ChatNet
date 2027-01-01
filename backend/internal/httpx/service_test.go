package httpx

import (
	"bufio"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

func TestGracefulDrainKeepsRequestsAndStopsStream(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	started, release, streamDone, workerDone := make(chan struct{}), make(chan struct{}), make(chan struct{}), make(chan struct{})
	mux := http.NewServeMux()
	mux.HandleFunc("GET /slow", func(w http.ResponseWriter, r *http.Request) {
		close(started)
		select {
		case <-r.Context().Done():
			return
		case <-release:
		}
		w.Write([]byte("finished"))
	})
	mux.HandleFunc("GET /api/events", func(w http.ResponseWriter, r *http.Request) {
		defer close(streamDone)
		w.Header().Set("Content-Type", "text/event-stream")
		w.Write([]byte(": connected\n\n"))
		w.(http.Flusher).Flush()
		<-r.Context().Done()
	})
	done := make(chan error, 1)
	go func() {
		done <- serve(ctx, &http.Server{Handler: mux}, listener, func(ctx context.Context) { <-ctx.Done(); close(workerDone) })
	}()
	client := http.Client{Timeout: 5 * time.Second}
	base := "http://" + listener.Addr().String()
	result := make(chan string, 1)
	go func() {
		res, e := client.Get(base + "/slow")
		if e != nil {
			result <- e.Error()
			return
		}
		defer res.Body.Close()
		b, e := io.ReadAll(res.Body)
		if e != nil {
			result <- e.Error()
			return
		}
		result <- string(b)
	}()
	select {
	case <-started:
	case <-time.After(2 * time.Second):
		t.Fatal("request did not start")
	}
	stream, e := client.Get(base + "/api/events")
	if e != nil {
		t.Fatal(e)
	}
	defer stream.Body.Close()
	if line, e := bufio.NewReader(stream.Body).ReadString('\n'); e != nil || line != ": connected\n" {
		t.Fatalf("SSE start: %q %v", line, e)
	}
	cancel()
	select {
	case <-streamDone:
	case <-time.After(2 * time.Second):
		t.Fatal("stream did not close on shutdown")
	}
	select {
	case <-workerDone:
		t.Fatal("worker stopped before request drain")
	default:
	}
	close(release)
	select {
	case got := <-result:
		if got != "finished" {
			t.Fatalf("request interrupted: %s", got)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("request did not finish")
	}
	select {
	case e := <-done:
		if e != nil {
			t.Fatal(e)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("service did not finish shutdown")
	}
	select {
	case <-workerDone:
	default:
		t.Fatal("worker still running")
	}
}

func TestReadyMissingDependencies(t *testing.T) {
	w := httptest.NewRecorder()
	Ready(nil, nil).ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/ready", nil))
	if w.Code != 503 || w.Body.String() != "{\"status\":\"unavailable\"}\n" {
		t.Fatalf("unexpected readiness: %d %s", w.Code, w.Body.String())
	}
}

func TestReadyIntegration(t *testing.T) {
	dsn, redisURL := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_URL")
	if dsn == "" || redisURL == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	db, e := pgxpool.New(ctx, dsn)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = db.Ping(ctx); e != nil {
		t.Fatal(e)
	}
	opts, e := redis.ParseURL(redisURL)
	if e != nil {
		t.Fatal(e)
	}
	cache := redis.NewClient(opts)
	defer cache.Close()
	req := httptest.NewRequest(http.MethodGet, "/ready", nil)
	w := httptest.NewRecorder()
	Ready(db, cache).ServeHTTP(w, req)
	if w.Code != 200 {
		t.Fatalf("dependencies available: %d %s", w.Code, w.Body)
	}
	if e = cache.Close(); e != nil {
		t.Fatal(e)
	}
	w = httptest.NewRecorder()
	Ready(db, cache).ServeHTTP(w, req)
	if w.Code != 503 || w.Body.String() != "{\"status\":\"unavailable\"}\n" {
		t.Fatalf("closed Redis: %d %s", w.Code, w.Body)
	}

	// A listening but unresponsive socket must not extend readiness to the
	// normal Redis command timeout. No shared Redis instance is restarted.
	stalled, e := net.Listen("tcp", "127.0.0.1:0")
	if e != nil {
		t.Fatal(e)
	}
	defer stalled.Close()
	unresponsive := redis.NewClient(&redis.Options{Addr: stalled.Addr().String(), ReadTimeout: 5 * time.Second, WriteTimeout: 5 * time.Second, MaxRetries: -1})
	defer unresponsive.Close()
	w = httptest.NewRecorder()
	start := time.Now()
	Ready(db, unresponsive).ServeHTTP(w, req)
	if w.Code != 503 || time.Since(start) > 2*time.Second {
		t.Fatalf("unresponsive Redis: %d after %v", w.Code, time.Since(start))
	}
}

func TestReadyCanceledProbeDoesNotOverlapIntegration(t *testing.T) {
	dsn := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if dsn == "" {
		t.Skip("isolated PostgreSQL required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, dsn)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err := db.Ping(ctx); err != nil {
		t.Fatal(err)
	}

	// A test-only dialer models a dependency call that cannot honor cancellation.
	entered, release := make(chan struct{}), make(chan struct{})
	var calls atomic.Int32
	var openOnce, releaseOnce sync.Once
	unblock := func() { releaseOnce.Do(func() { close(release) }) }
	cache := redis.NewClient(&redis.Options{
		Addr:       "127.0.0.1:0",
		MaxRetries: -1,
		Dialer: func(context.Context, string, string) (net.Conn, error) {
			calls.Add(1)
			openOnce.Do(func() { close(entered) })
			<-release
			return nil, errors.New("synthetic unavailable dependency")
		},
	})
	defer cache.Close()
	defer unblock()
	ready := Ready(db, cache)
	probe := func(ctx context.Context) int {
		w := httptest.NewRecorder()
		ready.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/ready", nil).WithContext(ctx))
		if w.Header().Get("Cache-Control") != "no-store" ||
			w.Body.String() != "{\"status\":\"unavailable\"}\n" {
			t.Error("unexpected readiness response")
		}
		return w.Code
	}

	firstCtx, stopFirst := context.WithCancel(ctx)
	defer stopFirst()
	first := make(chan int, 1)
	go func() { first <- probe(firstCtx) }()
	select {
	case <-entered:
	case <-ctx.Done():
		t.Fatal("dependency probe did not start")
	}
	stopFirst()
	select {
	case code := <-first:
		if code != http.StatusServiceUnavailable {
			t.Fatalf("canceled probe returned %d", code)
		}
	case <-ctx.Done():
		t.Fatal("canceled request waited for dependency")
	}
	var wg sync.WaitGroup
	for range 8 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			if code := probe(ctx); code != http.StatusServiceUnavailable {
				t.Errorf("overlapping probe returned %d", code)
			}
		}()
	}
	wg.Wait()
	if calls.Load() != 1 {
		t.Fatalf("stalled dependency received %d overlapping attempts", calls.Load())
	}
	unblock()

	// The next probe must be admitted after the stalled dialer exits.
	for calls.Load() < 2 && ctx.Err() == nil {
		if code := probe(ctx); code != http.StatusServiceUnavailable {
			t.Fatalf("second probe returned %d", code)
		}
		time.Sleep(10 * time.Millisecond)
	}
	if calls.Load() != 2 {
		t.Fatalf("expected slot reuse once, got %d attempts", calls.Load())
	}
}
