package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"sync/atomic"
	"testing"
	"time"
)

type readinessTransport func(*http.Request) (*http.Response, error)

func (f readinessTransport) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

type observedBody struct {
	io.Reader
	closed *int
}

func (b observedBody) Close() error { *b.closed++; return nil }

func TestGatewayReadinessContracts(t *testing.T) {
	for _, tc := range []struct {
		name                  string
		codes                 []int
		badURL                bool
		networkError          bool
		cancel                bool
		wantStatus, wantCalls int
	}{
		{name: "all ready", codes: []int{200, 200, 200, 200, 200}, wantStatus: 200, wantCalls: 5},
		{name: "second unhealthy", codes: []int{200, 503, 200}, wantStatus: 503, wantCalls: 2},
		{name: "redirect not ready", codes: []int{302}, wantStatus: 503, wantCalls: 1},
		{name: "invalid upstream", badURL: true, wantStatus: 503, wantCalls: 0},
		{name: "network failure", networkError: true, wantStatus: 503, wantCalls: 1},
		{name: "cancelled request", cancel: true, wantStatus: 503, wantCalls: 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			calls, closed := 0, 0
			var firstDeadline time.Time
			client := &http.Client{Transport: readinessTransport(func(r *http.Request) (*http.Response, error) {
				calls++
				if r.Method != http.MethodGet || r.URL.Path != "/ready" {
					t.Fatal("wrong readiness request")
				}
				deadline, ok := r.Context().Deadline()
				if !ok || time.Until(deadline) > time.Second {
					t.Fatal("missing bounded readiness deadline")
				}
				if firstDeadline.IsZero() {
					firstDeadline = deadline
				} else if !deadline.Equal(firstDeadline) {
					t.Fatal("upstream checks did not share a deadline")
				}
				if tc.networkError {
					return nil, errors.New("fixture internal secret")
				}
				if tc.cancel {
					return nil, r.Context().Err()
				}
				return &http.Response{StatusCode: tc.codes[calls-1], Body: observedBody{strings.NewReader("fixture private response"), &closed}, Header: make(http.Header)}, nil
			})}
			upstreams := []string{}
			for range max(1, len(tc.codes)) {
				upstreams = append(upstreams, "http://fixture.invalid/")
			}
			if tc.badURL {
				upstreams = []string{":// invalid"}
			}
			req := httptest.NewRequest(http.MethodGet, "/ready", nil)
			if tc.cancel {
				ctx, cancel := context.WithCancel(req.Context())
				cancel()
				req = req.WithContext(ctx)
			}
			rec := httptest.NewRecorder()
			upstreamReadiness(client, upstreams).ServeHTTP(rec, req)
			wantBody := "unavailable"
			if tc.wantStatus == 200 {
				wantBody = "ready"
			}
			var got map[string]string
			if rec.Code != tc.wantStatus || json.Unmarshal(rec.Body.Bytes(), &got) != nil || !reflect.DeepEqual(got, map[string]string{"status": wantBody}) || rec.Header().Get("Cache-Control") != "no-store" || calls != tc.wantCalls {
				t.Fatalf("status=%d calls=%d body=%s", rec.Code, calls, rec.Body.String())
			}
			if !tc.networkError && !tc.cancel && closed != calls {
				t.Fatalf("closed=%d calls=%d", closed, calls)
			}
		})
	}
}

func TestGatewayHealthyContract(t *testing.T) {
	for _, code := range []int{199, 200, 204, 299, 300, 404, 503} {
		t.Run(http.StatusText(code), func(t *testing.T) {
			closed := 0
			c := &http.Client{Transport: readinessTransport(func(*http.Request) (*http.Response, error) {
				return &http.Response{StatusCode: code, Header: make(http.Header), Body: observedBody{strings.NewReader("ok"), &closed}}, nil
			})}
			if got := healthy(context.Background(), c, "http://fixture.invalid/health"); got != (code >= 200 && code < 300) || closed != 1 {
				t.Fatalf("code=%d healthy=%v closed=%d", code, got, closed)
			}
		})
	}
	c := &http.Client{Transport: readinessTransport(func(*http.Request) (*http.Response, error) { return nil, errors.New("fixture transport failure") })}
	if healthy(context.Background(), c, "http://fixture.invalid/health") {
		t.Fatal("network failure marked healthy")
	}
}

func TestGatewaySPAFallback(t *testing.T) {
	root := t.TempDir()
	for name, body := range map[string]string{"index.html": "<html>fixture SPA</html>", "app.js": "fixture JavaScript"} {
		if err := os.WriteFile(filepath.Join(root, name), []byte(body), 0600); err != nil {
			t.Fatal(err)
		}
	}
	for _, tc := range []struct{ path, want string }{{"/", "fixture SPA"}, {"/friends/42", "fixture SPA"}, {"/app.js", "fixture JavaScript"}} {
		r := httptest.NewRequest(http.MethodGet, tc.path, nil)
		w := httptest.NewRecorder()
		spaHandler(root).ServeHTTP(w, r)
		if w.Code != 200 || !strings.Contains(w.Body.String(), tc.want) {
			t.Fatalf("path=%s status=%d body=%s", tc.path, w.Code, w.Body.String())
		}
	}
}

func TestGatewayProbeDoesNotFollowRedirect(t *testing.T) {
	var followed atomic.Int32
	destination := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		followed.Add(1)
		w.WriteHeader(http.StatusOK)
	}))
	defer destination.Close()
	origin := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		http.Redirect(w, r, destination.URL, http.StatusFound)
	}))
	defer origin.Close()
	client := healthProbeClient()
	for _, handler := range []http.Handler{
		upstreamReadiness(client, []string{origin.URL}),
		upstreamHealth(client, map[string]string{"fixture": origin.URL + "/health"}),
	} {
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, httptest.NewRequest(http.MethodGet, "/", nil))
		if w.Code != http.StatusServiceUnavailable {
			t.Errorf("redirected dependency marked available: %d", w.Code)
		}
	}
	if n := followed.Load(); n != 0 {
		t.Errorf("probe contacted redirected fixture: %d", n)
	}
}
