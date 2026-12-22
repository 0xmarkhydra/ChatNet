package main

import (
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
