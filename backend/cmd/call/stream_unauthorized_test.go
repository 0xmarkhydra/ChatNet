package main

import (
	"context"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func TestTranslationStreamsRejectInvalidTickets(t *testing.T) {
	s := &server{}
	for _, tc := range []struct {
		path    string
		handler http.HandlerFunc
	}{
		{"/api/calls/1/translation-stream", s.streamCallTranslation},
		{"/api/calls/interpretation/stream", s.streamInterpretation},
	} {
		t.Run(tc.path, func(t *testing.T) {
			server := httptest.NewServer(tc.handler)
			defer server.Close()
			header := http.Header{"Origin": []string{"https://chat.codelocal.cloud"}}
			conn, _, err := websocket.DefaultDialer.Dial("ws"+strings.TrimPrefix(server.URL, "http")+tc.path, header)
			if err != nil {
				t.Fatal(err)
			}
			defer conn.Close()
			_ = conn.SetReadDeadline(time.Now().Add(3 * time.Second))
			if err := conn.WriteJSON(map[string]string{"ticket": "invalid"}); err != nil {
				t.Fatal(err)
			}
			var event map[string]any
			if err := conn.ReadJSON(&event); err == nil && event["type"] != "error" {
				t.Fatalf("invalid ticket produced unexpected event: %v", event)
			} else if err != nil && !websocket.IsCloseError(err, websocket.CloseNormalClosure, websocket.CloseGoingAway, websocket.CloseAbnormalClosure) {
				t.Fatal(err)
			}
		})
	}
}

func TestTranslationStreamCancellationBeforeHandshake(t *testing.T) {
	s := &server{}
	for _, tc := range []struct {
		name    string
		handler http.HandlerFunc
	}{
		{"call-translation", s.streamCallTranslation},
		{"interpretation", s.streamInterpretation},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			done := make(chan struct{})
			local := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
				defer close(done)
				tc.handler(w, r.WithContext(ctx))
			}))
			defer local.Close()
			dialer := websocket.Dialer{HandshakeTimeout: 2 * time.Second}
			conn, resp, err := dialer.Dial("ws"+strings.TrimPrefix(local.URL, "http"), http.Header{"Origin": []string{"http://127.0.0.1:5173"}})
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
			// No ticket or audio is sent; cancellation must unblock the real
			// handshake read without contacting storage or an AI provider.
			cancel()
			if _, _, err := conn.ReadMessage(); err == nil {
				t.Fatal("canceled stream returned a frame")
			} else if timeout, ok := err.(net.Error); ok && timeout.Timeout() {
				t.Fatal("socket was not closed on cancellation")
			}
			select {
			case <-done:
			case <-time.After(2 * time.Second):
				t.Fatal("handshake handler did not exit on cancellation")
			}
		})
	}
}
