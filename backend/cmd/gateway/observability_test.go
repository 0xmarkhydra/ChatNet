package main

import (
	"bytes"
	"context"
	"io"
	"log"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"chatnet/internal/httpx"
	"github.com/gorilla/websocket"
)

func TestProxyRequestIDAndSafeFailure(t *testing.T) {
	const id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Header.Get("X-Request-ID") != id {
			t.Error("request ID was not forwarded")
		}
		w.Header().Set("X-Request-ID", "upstream-id")
		w.WriteHeader(http.StatusNoContent)
	}))
	proxy := httpx.RequestID(cors(mustProxy(upstream.URL)))
	request := httptest.NewRequest(http.MethodGet, "/api/test", nil)
	request.Header.Set("X-Request-ID", id)
	response := httptest.NewRecorder()
	proxy.ServeHTTP(response, request)
	upstream.Close()
	if response.Code != http.StatusNoContent || len(response.Header().Values("X-Request-ID")) != 1 || response.Header().Get("X-Request-ID") != id {
		t.Fatalf("unexpected response: %d %v", response.Code, response.Header())
	}

	var logs bytes.Buffer
	previous := log.Writer()
	log.SetOutput(&logs)
	defer log.SetOutput(previous)
	request = httptest.NewRequest(http.MethodGet, "/api/test?token=secret", nil)
	request.Header.Set("X-Request-ID", id)
	response = httptest.NewRecorder()
	proxy.ServeHTTP(response, request)
	if response.Code != http.StatusBadGateway || !strings.Contains(response.Body.String(), "service unavailable") {
		t.Fatalf("unexpected failure: %d %s", response.Code, response.Body.String())
	}
	if !strings.Contains(logs.String(), id) || strings.Contains(logs.String(), "secret") || strings.Contains(logs.String(), upstream.URL) {
		t.Fatalf("unsafe or missing correlation log: %s", logs.String())
	}
}

func TestProxyLogsUpstreamFailureWithoutRequestData(t *testing.T) {
	var logs bytes.Buffer
	previous := log.Writer()
	log.SetOutput(&logs)
	defer log.SetOutput(previous)
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusInternalServerError)
	}))
	defer upstream.Close()
	const id = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
	request := httptest.NewRequest(http.MethodGet, "/api/test?token=secret", nil)
	request.Header.Set("X-Request-ID", id)
	response := httptest.NewRecorder()
	httpx.RequestID(mustProxy(upstream.URL)).ServeHTTP(response, request)
	if response.Code != http.StatusInternalServerError || !strings.Contains(logs.String(), id) || !strings.Contains(logs.String(), "500") || strings.Contains(logs.String(), "secret") {
		t.Fatalf("unexpected response or log: %d %s", response.Code, logs.String())
	}
}

func TestProxyRealtimeFlushAndCancellation(t *testing.T) {
	const (
		id     = "cccccccccccccccccccccccccccccccc"
		query  = "cursor=a%2Fb&hint=%20z"
		first  = "id: 41\nevent: message.created\ndata: {\"id\":41}\n\n"
		second = "id: 42\nevent: conversation.updated\ndata: {\"id\":42}\n\n"
	)
	release := make(chan struct{})
	disconnected := make(chan struct{})
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != "/api/events" || r.URL.RawQuery != query ||
			r.Header.Get("X-Request-ID") != id || r.Header.Get("Authorization") != "Bearer fixture" ||
			r.Header.Get("Last-Event-ID") != "40" {
			t.Error("event stream request metadata changed")
		}
		w.Header().Set("Content-Type", "text/event-stream")
		w.Header().Set("X-Request-ID", "upstream-id")
		w.Header().Set("Cache-Control", "no-cache")
		if _, err := io.WriteString(w, first); err != nil {
			t.Error(err)
			return
		}
		if err := http.NewResponseController(w).Flush(); err != nil {
			t.Error(err)
			return
		}
		select {
		case <-release:
		case <-r.Context().Done():
			return
		}
		if _, err := io.WriteString(w, second); err != nil {
			t.Error(err)
			return
		}
		if err := http.NewResponseController(w).Flush(); err != nil {
			t.Error(err)
			return
		}
		<-r.Context().Done()
		close(disconnected)
	}))
	defer upstream.Close()
	mux := http.NewServeMux()
	mux.Handle("/api/events", mustProxy(upstream.URL))
	gateway := httptest.NewServer(httpx.RequestID(securityHeaders(cors(mux))))
	defer gateway.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, gateway.URL+"/api/events?"+query, nil)
	if err != nil {
		t.Fatal(err)
	}
	req.Header.Set("Authorization", "Bearer fixture")
	req.Header.Set("X-Request-ID", id)
	req.Header.Set("Last-Event-ID", "40")
	resp, err := gateway.Client().Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer resp.Body.Close()
	if resp.StatusCode != 200 || resp.Header.Get("Content-Type") != "text/event-stream" ||
		resp.Header.Get("Cache-Control") != "no-cache" || len(resp.Header.Values("X-Request-ID")) != 1 ||
		resp.Header.Get("X-Request-ID") != id || resp.Header.Get("X-Content-Type-Options") != "nosniff" {
		t.Fatal("stream response metadata changed")
	}
	read := func(want string) {
		t.Helper()
		got := make([]byte, len(want))
		if _, err := io.ReadFull(resp.Body, got); err != nil || string(got) != want {
			t.Fatalf("stream frame not delivered intact: %v", err)
		}
	}
	// The upstream cannot send the second frame until the first is received.
	read(first)
	close(release)
	read(second)
	cancel()
	select {
	case <-disconnected:
	case <-time.After(3 * time.Second):
		t.Fatal("client cancellation did not reach upstream")
	}
}

func TestProxyWebSocketUpgradeAndFrames(t *testing.T) {
	const id = "dddddddddddddddddddddddddddddddd"
	const path = "/api/calls/17/stream"
	const query = "cursor=a%2Fb&hint=%20z"
	closed := make(chan struct{})
	upstream := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path != path || r.URL.RawQuery != query ||
			r.Header.Get("Authorization") != "Bearer fixture" || r.Header.Get("X-Request-ID") != id {
			t.Error("websocket upgrade request metadata changed")
		}
		upgrader := websocket.Upgrader{Subprotocols: []string{"fixture.v1"}}
		conn, err := upgrader.Upgrade(w, r, http.Header{"X-Request-ID": {"upstream-id"}})
		if err != nil {
			t.Error(err)
			return
		}
		defer conn.Close()
		_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
		_ = conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
		for range 2 {
			kind, frame, err := conn.ReadMessage()
			if err != nil {
				t.Error(err)
				return
			}
			if err = conn.WriteMessage(kind, frame); err != nil {
				t.Error(err)
				return
			}
		}
		_, _, err = conn.ReadMessage()
		if !websocket.IsCloseError(err, websocket.CloseNormalClosure) {
			t.Errorf("upstream did not observe normal websocket close: %v", err)
			return
		}
		close(closed)
	}))
	defer upstream.Close()
	mux := http.NewServeMux()
	mux.Handle("/api/calls/", mustProxy(upstream.URL))
	gateway := httptest.NewServer(httpx.RequestID(securityHeaders(cors(mux))))
	defer gateway.Close()
	dialer := websocket.Dialer{HandshakeTimeout: 5 * time.Second, Subprotocols: []string{"fixture.v1"}}
	conn, response, err := dialer.Dial("ws"+strings.TrimPrefix(gateway.URL, "http")+path+"?"+query,
		http.Header{"Authorization": {"Bearer fixture"}, "X-Request-ID": {id}})
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if response.StatusCode != 101 || conn.Subprotocol() != "fixture.v1" ||
		len(response.Header.Values("X-Request-ID")) != 1 || response.Header.Get("X-Request-ID") != id ||
		response.Header.Get("X-Content-Type-Options") != "nosniff" {
		t.Fatal("websocket upgrade metadata changed")
	}
	_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
	_ = conn.SetWriteDeadline(time.Now().Add(5 * time.Second))
	for _, frame := range []struct {
		kind int
		data []byte
	}{
		{websocket.TextMessage, []byte("Đồng bộ 旅行")},
		{websocket.BinaryMessage, []byte{0, 1, 2, 128, 255}},
	} {
		if err := conn.WriteMessage(frame.kind, frame.data); err != nil {
			t.Fatal(err)
		}
		kind, got, err := conn.ReadMessage()
		if err != nil || kind != frame.kind || !bytes.Equal(got, frame.data) {
			t.Fatalf("websocket frame changed: %v", err)
		}
	}
	if err := conn.WriteControl(websocket.CloseMessage, websocket.FormatCloseMessage(websocket.CloseNormalClosure, ""), time.Now().Add(time.Second)); err != nil {
		t.Fatal(err)
	}
	if _, _, err := conn.ReadMessage(); !websocket.IsCloseError(err, websocket.CloseNormalClosure) {
		t.Fatalf("normal close was not forwarded: %v", err)
	}
	select {
	case <-closed:
	case <-time.After(3 * time.Second):
		t.Fatal("upstream did not finish")
	}
}
