package main

import (
	"context"
	"testing"

	"github.com/gorilla/websocket"
)

// INC-P0-01: once consent is withdrawn, the very next frame must not reach the
// provider, even though the periodic watcher has not run yet.
func TestTranslationAudioStopsAtTheFrameAfterWithdrawal(t *testing.T) {
	frame := make([]byte, 640)
	reads, written := 0, 0
	granted := true
	var notices []any
	forwardTranslationAudio(context.Background(), make(chan struct{}),
		func() (int, []byte, error) {
			reads++
			if reads == 4 {
				granted = false // the withdrawal API answers between frames 3 and 4
			}
			if reads > 10 {
				t.Fatal("relay kept reading after consent was withdrawn")
			}
			return websocket.BinaryMessage, frame, nil
		},
		func(context.Context) (bool, error) { return granted, nil },
		func([]byte) error { written++; return nil },
		func(v any) error { notices = append(notices, v); return nil },
	)
	if written != 3 {
		t.Fatalf("frames sent to the provider = %d, want 3", written)
	}
	if len(notices) != 1 {
		t.Fatalf("listener notices = %v, want one withdrawal notice", notices)
	}
}
