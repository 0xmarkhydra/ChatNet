package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

func mockHealthEndpoints() map[string]string {
	return map[string]string{
		"auth": "http://fixture.invalid/auth/health", "chat": "http://fixture.invalid/chat/health",
		"feed": "http://fixture.invalid/feed/health", "translate": "http://fixture.invalid/translate/health",
		"call": "http://fixture.invalid/call/health",
	}
}

type healthBody struct {
	io.Reader
	closed *atomic.Int32
}

func (b healthBody) Close() error {
	b.closed.Add(1)
	return nil
}

func awaitHealthProbes(t *testing.T, ctx context.Context, started <-chan string, count int) {
	t.Helper()
	seen := make(map[string]bool, count)
	for range count {
		select {
		case path := <-started:
			if seen[path] {
				t.Fatalf("duplicate health probe: %s", path)
			}
			seen[path] = true
		case <-ctx.Done():
			t.Fatal("not all independent probes started")
		}
	}
}

func TestUpstreamHealthConcurrentCompleteResults(t *testing.T) {
	endpoints := mockHealthEndpoints()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	started := make(chan string, len(endpoints))
	release := make(chan struct{})
	var closed atomic.Int32
	client := &http.Client{Transport: readinessTransport(func(r *http.Request) (*http.Response, error) {
		started <- r.URL.Path
		select {
		case <-release:
		case <-r.Context().Done():
			return nil, r.Context().Err()
		}
		if r.URL.Path == "/translate/health" {
			return nil, errors.New("fixture unavailable")
		}
		code := http.StatusOK
		if r.URL.Path == "/feed/health" {
			code = http.StatusServiceUnavailable
		}
		return &http.Response{StatusCode: code, Header: make(http.Header), Body: healthBody{strings.NewReader("fixture"), &closed}}, nil
	})}
	rec := httptest.NewRecorder()
	done := make(chan struct{})
	go func() {
		upstreamHealth(client, endpoints).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/health", nil).WithContext(ctx))
		close(done)
	}()

	// A sequential implementation cannot reach all five blocked probes.
	awaitHealthProbes(t, ctx, started, len(endpoints))
	close(release)
	select {
	case <-done:
	case <-ctx.Done():
		t.Fatal("health handler did not finish")
	}
	var got struct {
		Status, Service string
		Components      map[string]bool
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	want := map[string]bool{"auth": true, "chat": true, "feed": false, "translate": false, "call": true}
	if rec.Code != 503 || got.Status != "degraded" || got.Service != "backend" || !reflect.DeepEqual(got.Components, want) || closed.Load() != 4 {
		t.Fatalf("health status=%d response=%+v bodies closed=%d", rec.Code, got, closed.Load())
	}
}

func TestUpstreamHealthCancelStopsAllProbes(t *testing.T) {
	endpoints := mockHealthEndpoints()
	testCtx, stop := context.WithTimeout(context.Background(), 5*time.Second)
	defer stop()
	ctx, cancel := context.WithCancel(testCtx)
	defer cancel()
	started := make(chan string, len(endpoints))
	var cancelled atomic.Int32
	client := &http.Client{Transport: readinessTransport(func(r *http.Request) (*http.Response, error) {
		started <- r.URL.Path
		<-r.Context().Done()
		cancelled.Add(1)
		return nil, r.Context().Err()
	})}
	rec := httptest.NewRecorder()
	done := make(chan struct{})
	go func() {
		upstreamHealth(client, endpoints).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/health", nil).WithContext(ctx))
		close(done)
	}()
	awaitHealthProbes(t, testCtx, started, len(endpoints))
	cancel()
	select {
	case <-done:
	case <-testCtx.Done():
		t.Fatal("cancelled health request left active probes")
	}
	var got struct {
		Status, Service string
		Components      map[string]bool
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	if rec.Code != 503 || got.Status != "degraded" || len(got.Components) != len(endpoints) || cancelled.Load() != int32(len(endpoints)) {
		t.Fatalf("health status=%d response=%+v cancelled=%d", rec.Code, got, cancelled.Load())
	}
	for name, healthy := range got.Components {
		if healthy {
			t.Fatalf("cancelled component %s marked healthy", name)
		}
	}
}

func TestUpstreamHealthAllReady(t *testing.T) {
	var closed atomic.Int32
	client := &http.Client{Transport: readinessTransport(func(*http.Request) (*http.Response, error) {
		return &http.Response{StatusCode: http.StatusNoContent, Header: make(http.Header), Body: healthBody{strings.NewReader(""), &closed}}, nil
	})}
	rec := httptest.NewRecorder()
	upstreamHealth(client, mockHealthEndpoints()).ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/health", nil))
	var got struct {
		Status, Service string
		Components      map[string]bool
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &got); err != nil {
		t.Fatal(err)
	}
	want := map[string]bool{"auth": true, "chat": true, "feed": true, "translate": true, "call": true}
	if rec.Code != 200 || got.Status != "ok" || got.Service != "backend" || !reflect.DeepEqual(got.Components, want) || closed.Load() != 5 {
		t.Fatalf("health status=%d response=%+v bodies closed=%d", rec.Code, got, closed.Load())
	}
}

// BenchmarkUpstreamHealthProbeFanout measures a fixed synthetic upstream
// latency, not live network/server latency or gateway throughput.
func BenchmarkUpstreamHealthProbeFanout(b *testing.B) {
	endpoints := mockHealthEndpoints()
	client := &http.Client{Transport: readinessTransport(func(r *http.Request) (*http.Response, error) {
		timer := time.NewTimer(20 * time.Millisecond)
		defer timer.Stop()
		select {
		case <-timer.C:
			return &http.Response{StatusCode: 200, Header: make(http.Header), Body: io.NopCloser(strings.NewReader(""))}, nil
		case <-r.Context().Done():
			return nil, r.Context().Err()
		}
	})}
	b.Run("serial_probes", func(b *testing.B) {
		for range b.N {
			for _, endpoint := range endpoints {
				if !healthy(context.Background(), client, endpoint) {
					b.Fatal("mock unhealthy")
				}
			}
		}
	})
	b.Run("parallel_handler", func(b *testing.B) {
		handler := upstreamHealth(client, endpoints)
		for range b.N {
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/health", nil))
			if rec.Code != 200 {
				b.Fatal("mock unhealthy")
			}
		}
	})
}
