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
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"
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

func TestGracefulDrainWaitsForHijackedWebSocket(t *testing.T) {
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer listener.Close()
	fixture, stopFixture := context.WithTimeout(context.Background(), 5*time.Second)
	defer stopFixture()
	ctx, cancel := context.WithCancel(fixture)
	defer cancel()
	requestStarted := make(chan struct{})
	requestRelease := make(chan struct{})
	requestDone := make(chan struct{})
	streamRelease := make(chan struct{})
	streamDone := make(chan struct{})
	workerResult := make(chan bool, 1)
	mux := http.NewServeMux()
	mux.HandleFunc("GET /slow", func(w http.ResponseWriter, r *http.Request) {
		defer close(requestDone)
		close(requestStarted)
		select {
		case <-r.Context().Done():
			return
		case <-requestRelease:
		}
		_, _ = io.WriteString(w, "finished")
	})
	mux.HandleFunc("GET /socket", func(w http.ResponseWriter, r *http.Request) {
		defer close(streamDone)
		upgrader := websocket.Upgrader{}
		conn, err := upgrader.Upgrade(w, r, nil)
		if err != nil {
			return
		}
		defer conn.Close()
		if err := conn.WriteMessage(websocket.TextMessage, []byte("connected")); err != nil {
			return
		}
		select {
		case <-r.Context().Done():
		case <-fixture.Done():
			return
		}
		_ = conn.WriteControl(websocket.CloseMessage, websocket.FormatCloseMessage(websocket.CloseGoingAway, ""), time.Now().Add(time.Second))
		// A hijacked connection is not tracked by http.Server.Shutdown; hold
		// the handler after the close frame to verify the stream drain barrier.
		select {
		case <-streamRelease:
		case <-fixture.Done():
		}
	})
	done := make(chan error, 1)
	go func() {
		done <- serve(ctx, &http.Server{Handler: mux}, listener, func(ctx context.Context) {
			<-ctx.Done()
			select {
			case <-requestDone:
			default:
				workerResult <- false
				return
			}
			select {
			case <-streamDone:
				workerResult <- true
			default:
				workerResult <- false
			}
		})
	}()
	transport := &http.Transport{}
	defer transport.CloseIdleConnections()
	client := &http.Client{Transport: transport, Timeout: 4 * time.Second}
	result := make(chan string, 1)
	go func() {
		req, err := http.NewRequestWithContext(fixture, http.MethodGet, "http://"+listener.Addr().String()+"/slow", nil)
		if err != nil {
			result <- err.Error()
			return
		}
		resp, err := client.Do(req)
		if err != nil {
			result <- err.Error()
			return
		}
		defer resp.Body.Close()
		payload, err := io.ReadAll(resp.Body)
		if err != nil {
			result <- err.Error()
			return
		}
		result <- string(payload)
	}()
	select {
	case <-requestStarted:
	case <-fixture.Done():
		t.Fatal("ordinary request did not start")
	}
	dialer := websocket.Dialer{HandshakeTimeout: 2 * time.Second}
	conn, resp, err := dialer.DialContext(fixture, "ws://"+listener.Addr().String()+"/socket", nil)
	if err != nil {
		if resp != nil {
			resp.Body.Close()
		}
		t.Fatal(err)
	}
	defer conn.Close()
	if err := conn.SetReadDeadline(time.Now().Add(2 * time.Second)); err != nil {
		t.Fatal(err)
	}
	if kind, msg, err := conn.ReadMessage(); err != nil || kind != websocket.TextMessage || string(msg) != "connected" {
		t.Fatal("WebSocket handshake/initial frame failed", err)
	}
	cancel()
	if _, _, err = conn.ReadMessage(); !websocket.IsCloseError(err, websocket.CloseGoingAway) {
		t.Fatal("WebSocket did not receive shutdown close", err)
	}
	close(requestRelease)
	select {
	case got := <-result:
		if got != "finished" {
			t.Fatal("ordinary request did not complete", got)
		}
	case <-fixture.Done():
		t.Fatal("ordinary request did not finish")
	}
	select {
	case <-done:
		t.Fatal("server returned before hijacked handler completed")
	case <-workerResult:
		t.Fatal("worker stopped before hijacked handler completed")
	case <-time.After(100 * time.Millisecond):
		// Give ordinary HTTP shutdown time to finish while the upgraded handler
		// is deliberately held. Removing the stream barrier must fail this test.
	}
	close(streamRelease)
	select {
	case err := <-done:
		if err != nil {
			t.Fatal(err)
		}
	case <-fixture.Done():
		t.Fatal("service failed to stop")
	}
	select {
	case ordered := <-workerResult:
		if !ordered {
			t.Fatal("worker stopped before both handlers completed")
		}
	default:
		t.Fatal("worker did not finish")
	}
}

func TestReadyMissingDependencies(t *testing.T) {
	w := httptest.NewRecorder()
	Ready(nil, nil).ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/ready", nil))
	if w.Code != 503 || w.Body.String() != "{\"status\":\"unavailable\"}\n" {
		t.Fatalf("unexpected readiness: %d %s", w.Code, w.Body.String())
	}
}

func readinessLoopback(host string) bool {
	ip := net.ParseIP(host)
	return ip != nil && ip.IsLoopback()
}

func readinessPGConfig(dsn string) (*pgxpool.Config, error) {
	cfg, err := pgxpool.ParseConfig(dsn)
	if err != nil {
		return nil, errors.New("invalid readiness PostgreSQL fixture")
	}
	conn := cfg.ConnConfig
	if !readinessLoopback(conn.Host) || (conn.Database != "chatnet_it" && (!strings.HasPrefix(conn.Database, "test_") || len(conn.Database) == len("test_"))) {
		return nil, errors.New("readiness requires loopback disposable PostgreSQL")
	}
	for _, fallback := range conn.Fallbacks {
		if !readinessLoopback(fallback.Host) {
			return nil, errors.New("readiness fixture fallback must remain loopback")
		}
	}
	return cfg, nil
}

func readinessRedisOptions(raw string) (*redis.Options, error) {
	opts, err := redis.ParseURL(raw)
	if err != nil {
		return nil, errors.New("invalid readiness Redis fixture")
	}
	host, _, err := net.SplitHostPort(opts.Addr)
	if err != nil || opts.Network != "tcp" || !readinessLoopback(host) {
		return nil, errors.New("readiness requires loopback Redis")
	}
	return opts, nil
}

func TestReadinessFixtureConfiguration(t *testing.T) {
	for _, tc := range []struct {
		name, dsn string
		valid     bool
	}{
		{"ci", "postgres://u@127.0.0.1/test_d?sslmode=disable", true},
		{"local", "postgres://u@[::1]/test_ready?sslmode=disable", true},
		{"legacy", "postgres://u@127.0.0.1/chatnet_it?sslmode=disable", true},
		{"non-test", "postgres://u@127.0.0.1/chatnet?sslmode=disable", false},
		{"empty-name", "postgres://u@127.0.0.1/test_?sslmode=disable", false},
		{"nonlocal", "postgres://u@192.0.2.10/test_d?sslmode=disable", false},
		{"fallback", "postgres://u@127.0.0.1,192.0.2.10/test_d?sslmode=disable", false},
		{"invalid", "not a connection string", false},
	} {
		t.Run("pg/"+tc.name, func(t *testing.T) {
			_, err := readinessPGConfig(tc.dsn)
			if (err == nil) != tc.valid {
				t.Fatal("unexpected fixture validation")
			}
		})
	}
	for _, tc := range []struct {
		name, raw string
		valid     bool
	}{
		{"ci", "redis://127.0.0.1:6380/0", true},
		{"local", "redis://[::1]:6379/15", true},
		{"nonlocal", "redis://192.0.2.10:6379/0", false},
		{"hostname", "redis://localhost:6379/0", false},
		{"socket", "unix:///tmp/redis.sock", false},
		{"invalid", "not a URL", false},
	} {
		t.Run("redis/"+tc.name, func(t *testing.T) {
			_, err := readinessRedisOptions(tc.raw)
			if (err == nil) != tc.valid {
				t.Fatal("unexpected fixture validation")
			}
		})
	}
}
func TestReadyIntegration(t *testing.T) {
	dsn, redisURL := os.Getenv("CHATNET_TEST_DATABASE_URL"), os.Getenv("CHATNET_TEST_REDIS_URL")
	if dsn == "" || redisURL == "" {
		t.Skip("isolated PostgreSQL and Redis required")
	}
	cfg, e := readinessPGConfig(dsn)
	if e != nil {
		t.Fatal(e)
	}
	opts, e := readinessRedisOptions(redisURL)
	if e != nil {
		t.Fatal(e)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	db, e := pgxpool.NewWithConfig(ctx, cfg)
	if e != nil {
		t.Fatal(e)
	}
	defer db.Close()
	if e = db.Ping(ctx); e != nil {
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
	cfg, err := readinessPGConfig(dsn)
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	db, err := pgxpool.NewWithConfig(ctx, cfg)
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
