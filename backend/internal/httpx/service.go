package httpx

import (
	"context"
	"errors"
	"net"
	"net/http"
	"os"
	"os/signal"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/redis/go-redis/v9"
)

// Ready verifies dependencies without exposing connection details.
func Ready(db *pgxpool.Pool, cache *redis.Client) http.HandlerFunc {
	// A Redis socket may not honor context deadlines. Bound the HTTP response
	// without allowing overlapping probes to accumulate on an outage.
	inFlight := make(chan struct{}, 1)
	return func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Cache-Control", "no-store")
		unavailable := func() { JSON(w, http.StatusServiceUnavailable, map[string]string{"status": "unavailable"}) }
		ctx, cancel := context.WithTimeout(r.Context(), time.Second)
		defer cancel()
		if db == nil || cache == nil || db.Ping(ctx) != nil {
			unavailable()
			return
		}
		select {
		case inFlight <- struct{}{}:
		default:
			unavailable()
			return
		}
		result := make(chan error, 1)
		go func() {
			defer func() { <-inFlight }()
			result <- cache.WithTimeout(500 * time.Millisecond).Ping(ctx).Err()
		}()
		select {
		case err := <-result:
			if err == nil && ctx.Err() == nil {
				JSON(w, http.StatusOK, map[string]string{"status": "ready"})
				return
			}
		case <-ctx.Done():
		}
		unavailable()
	}
}

// RunServer handles termination while ordinary request contexts remain valid
// during the drain; the caller can close its dependencies after it returns.
func RunServer(server *http.Server, workers ...func(context.Context)) error {
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	listener, err := net.Listen("tcp", server.Addr)
	if err != nil {
		return err
	}
	return serve(ctx, server, listener, workers...)
}

func longRequest(r *http.Request) bool {
	return r.URL.Path == "/api/events" || strings.EqualFold(r.Header.Get("Upgrade"), "websocket")
}

func serve(ctx context.Context, server *http.Server, listener net.Listener, workers ...func(context.Context)) error {
	defer listener.Close()
	workerCtx, stopWorkers := context.WithCancel(context.Background())
	defer stopWorkers()
	var workerWG sync.WaitGroup
	for _, worker := range workers {
		workerWG.Add(1)
		go func(f func(context.Context)) { defer workerWG.Done(); f(workerCtx) }(worker)
	}
	streamCtx, stopStreams := context.WithCancel(context.Background())
	defer stopStreams()
	var streamWG sync.WaitGroup
	var mu sync.Mutex
	closing := false
	handler := server.Handler
	if handler == nil {
		handler = http.DefaultServeMux
	}
	server.Handler = http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if !longRequest(r) {
			handler.ServeHTTP(w, r)
			return
		}
		mu.Lock()
		if closing {
			mu.Unlock()
			Error(w, http.StatusServiceUnavailable, "service stopping")
			return
		}
		streamWG.Add(1)
		mu.Unlock()
		defer streamWG.Done()
		requestCtx, cancel := context.WithCancel(r.Context())
		defer cancel()
		stop := context.AfterFunc(streamCtx, cancel)
		defer stop()
		handler.ServeHTTP(w, r.WithContext(requestCtx))
	})
	serveErr := make(chan error, 1)
	go func() { serveErr <- server.Serve(listener) }()
	var err error
	select {
	case <-ctx.Done():
	case err = <-serveErr:
		if errors.Is(err, http.ErrServerClosed) {
			err = nil
		}
	}
	mu.Lock()
	closing = true
	mu.Unlock()
	stopStreams()
	drainCtx, cancel := context.WithTimeout(context.Background(), 15*time.Second)
	defer cancel()
	if shutdownErr := server.Shutdown(drainCtx); shutdownErr != nil {
		_ = server.Close()
		if err == nil {
			err = shutdownErr
		}
	}
	streamsDone := make(chan struct{})
	go func() { streamWG.Wait(); close(streamsDone) }()
	select {
	case <-streamsDone:
	case <-drainCtx.Done():
		if err == nil {
			err = drainCtx.Err()
		}
	}
	stopWorkers()
	workerWG.Wait()
	return err
}
