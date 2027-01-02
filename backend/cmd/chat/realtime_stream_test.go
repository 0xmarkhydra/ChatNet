package main

import (
	"bytes"
	"context"
	"errors"
	"net"
	"os"
	"strconv"
	"testing"
	"time"

	"chatnet/internal/redisx"
	"github.com/redis/go-redis/v9"
)

func TestResumeCursorPrecedence(t *testing.T) {
	for _, tc := range []struct {
		query   string
		present bool
		header  string
		want    string
		resume  bool
	}{
		{"2-0", true, "1-0", "2-0", true},
		{"", true, "1-0", "", true},
		{"", false, "1-0", "1-0", true},
		{"", false, "", "", false},
	} {
		id, resume := resumeCursor(tc.query, tc.present, tc.header)
		if id != tc.want || resume != tc.resume {
			t.Fatalf("got %q %t, want %q %t", id, resume, tc.want, tc.resume)
		}
	}
	for _, id := range []string{"", "1", "01-0", "-1-0", "1-0\n", "18446744073709551616-0"} {
		if _, ok := parseStreamID(id); ok {
			t.Fatalf("accepted invalid ID %q", id)
		}
	}
}

func TestRealtimeStreamIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("disposable Redis required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	client := redis.NewClient(&redis.Options{Addr: addr, DB: 15})
	defer client.Close()
	user := time.Now().UnixNano()
	key := realtimeStreamKey(user)
	defer client.Del(context.Background(), key)
	s := &server{redis: client}
	if err := redisx.PublishRealtime(ctx, client, user, `{"type":"friend.updated"}`); err != nil {
		t.Fatal(err)
	}
	first, err := s.latestStreamID(ctx, key)
	if err != nil || first == "0-0" {
		t.Fatalf("first ID %q: %v", first, err)
	}
	if id, reset, err := s.streamCursor(ctx, key, "", false); err != nil || reset || id != first {
		t.Fatalf("fresh cursor: %q %t %v", id, reset, err)
	}
	if id, reset, err := s.streamCursor(ctx, key, first, true); err != nil || reset || id != first {
		t.Fatalf("valid cursor: %q %t %v", id, reset, err)
	}
	for _, bad := range []string{"bad", "0-0", "1-0"} {
		if id, reset, err := s.streamCursor(ctx, key, bad, true); err != nil || !reset || id != first {
			t.Fatalf("invalid cursor: %q %t %v", id, reset, err)
		}
	}
	if got := s.sseResync.snapshot(); got.initialResumeReset != 3 || got.connectedTrim != 0 {
		t.Fatalf("unexpected initial resync counters: %+v", got)
	}
	if err := redisx.PublishRealtime(ctx, client, user, `{"type":"privacy.updated"}`); err != nil {
		t.Fatal(err)
	}
	frames := s.readRealtimeStream(ctx, key, first)
	select {
	case frame := <-frames:
		if frame.resync || frame.id == first || frame.payload != `{"type":"privacy.updated"}` {
			t.Fatalf("unexpected replay: %+v", frame)
		}
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
	if err := client.XDel(ctx, key, first).Err(); err != nil {
		t.Fatal(err)
	}
	trimmed := s.readRealtimeStream(ctx, key, first)
	select {
	case frame := <-trimmed:
		if !frame.resync {
			t.Fatalf("expected resync, got %+v", frame)
		}
		if got := s.sseResync.snapshot(); got.initialResumeReset != 3 || got.connectedTrim != 1 {
			t.Fatalf("unexpected trim counters: %+v", got)
		}
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
}

func TestRealtimeCursorWindowBoundaries(t *testing.T) {
	now := time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC).UnixMilli()
	idAt := func(ms int64) string { return strconv.FormatInt(ms, 10) + "-7" }
	window := int64((24 * time.Hour) / time.Millisecond)
	for _, tc := range []struct {
		name string
		id   string
		now  int64
		want bool
	}{
		{"now", idAt(now), now, true},
		{"inside by one millisecond", idAt(now - window + 1), now, true},
		{"exact boundary", idAt(now - window), now, false},
		{"older", idAt(now - window - 1), now, false},
		{"future", idAt(now + 1), now, false},
		{"zero", "0-0", now, false},
		{"initial epoch sequence", "0-1", 0, true},
		{"negative clock", "0-1", -1, false},
		{"invalid", "bad", now, false},
		{"maximum timestamp", "18446744073709551615-0", now, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := realtimeCursorInWindow(tc.id, tc.now); got != tc.want {
				t.Fatalf("eligible=%t, want %t", got, tc.want)
			}
		})
	}
}

func TestWriteReplayFrameAcknowledgesOnlyRenderedEvents(t *testing.T) {
	unavailable := errors.New("fixture projection unavailable")
	for _, tc := range []struct {
		name    string
		frame   realtimeFrame
		payload string
		visible bool
		err     error
		want    string
	}{
		{"visible", realtimeFrame{id: "1-0", payload: "marker"}, `{"type":"fixture"}`, true, nil, "id: 1-0\nevent: update\ndata: {\"type\":\"fixture\"}\n\n"},
		{"filtered", realtimeFrame{id: "2-0", payload: "marker"}, "", false, nil, ""},
		{"unavailable", realtimeFrame{id: "3-0", payload: "marker"}, "", false, unavailable, ""},
		{"resync", realtimeFrame{id: "4-0", resync: true}, "", false, nil, "id: 4-0\nevent: resync\ndata: {\"scope\":\"all\"}\n\n"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var w bytes.Buffer
			calls := 0
			err := writeReplayFrame(&w, tc.frame, func(marker string) (string, bool, error) {
				calls++
				if marker != "marker" {
					t.Fatal("unexpected marker")
				}
				return tc.payload, tc.visible, tc.err
			})
			wantCalls := 1
			if tc.frame.resync {
				wantCalls = 0
			}
			if !errors.Is(err, tc.err) || w.String() != tc.want || calls != wantCalls {
				t.Fatalf("err=%v, frame=%q, calls=%d", err, w.String(), calls)
			}
		})
	}
}

func TestRealtimeBlockingReaderIsolationIntegration(t *testing.T) {
	addr := os.Getenv("CHATNET_TEST_REDIS_ADDR")
	if addr == "" {
		t.Skip("isolated Redis required")
	}
	host, _, err := net.SplitHostPort(addr)
	if err != nil || (host != "localhost" && !net.ParseIP(host).IsLoopback()) {
		t.Fatal("requires loopback disposable Redis")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	t.Setenv("REDIS_URL", "redis://"+addr+"/15?pool_size=1&max_active_conns=1")
	regular, err := redisx.Open(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer regular.Close()
	reader, err := redisx.NewClientFromEnv()
	if err != nil {
		t.Fatal(err)
	}
	defer reader.Close()
	if reader == regular || reader.Options().DB != regular.Options().DB || reader.Options().PoolSize != regular.Options().PoolSize || reader.Options().MaxActiveConns != regular.Options().MaxActiveConns {
		t.Fatal("blocking reader must use an independent pool with the same connection settings")
	}
	user := time.Now().UnixNano()
	key := realtimeStreamKey(user)
	if n, err := regular.Exists(ctx, key).Result(); err != nil || n != 0 {
		t.Fatalf("fixture key must be absent: n=%d err=%v", n, err)
	}
	defer func() {
		cleanup, stop := context.WithTimeout(context.Background(), 3*time.Second)
		defer stop()
		if err := regular.Del(cleanup, key).Err(); err != nil {
			t.Errorf("cleanup own stream: %v", err)
		}
	}()
	s := &server{redis: regular, streamReader: reader}
	if err := redisx.PublishRealtime(ctx, regular, user, "first"); err != nil {
		t.Fatal(err)
	}
	first, err := s.latestStreamID(ctx, key)
	if err != nil || first == "0-0" {
		t.Fatalf("first cursor: %v", err)
	}
	waitForBlockingRead := func() {
		t.Helper()
		deadline := time.Now().Add(time.Second)
		for {
			stats := reader.PoolStats()
			if stats.TotalConns > stats.IdleConns {
				return
			}
			if time.Now().After(deadline) {
				t.Fatal("blocking read did not use the dedicated pool")
			}
			time.Sleep(5 * time.Millisecond)
		}
	}
	waitForClosedReader := func(frames <-chan realtimeFrame) {
		t.Helper()
		select {
		case _, open := <-frames:
			if open {
				t.Fatal("unexpected frame after cancellation")
			}
		case <-time.After(4 * time.Second):
			t.Fatal("canceled reader did not close within its blocking read window")
		}
		stats := reader.PoolStats()
		if stats.TotalConns != stats.IdleConns {
			t.Fatal("reader pool still busy after cancellation")
		}
	}
	// Idle disconnects must release the only reader connection before reuse.
	for i := 0; i < 3; i++ {
		streamCtx, stopStream := context.WithCancel(ctx)
		frames := s.readRealtimeStream(streamCtx, key, first)
		waitForBlockingRead()
		stopStream()
		waitForClosedReader(frames)
	}

	streamCtx, stopStream := context.WithCancel(ctx)
	defer stopStream()
	frames := s.readRealtimeStream(streamCtx, key, first)
	waitForBlockingRead()
	if err := regular.Ping(ctx).Err(); err != nil {
		t.Fatalf("ordinary Redis operation unavailable: %v", err)
	}
	if err := redisx.PublishRealtime(ctx, regular, user, "second"); err != nil {
		t.Fatal(err)
	}
	select {
	case frame, ok := <-frames:
		if !ok || frame.resync || frame.id == first || frame.payload != "second" {
			t.Fatal("dedicated reader did not preserve replay behavior")
		}
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
	stopStream()
	waitForClosedReader(frames)
}

// A failed Redis lookup is not a completed resync decision.
func TestSSEResyncFailedLookupNotCounted(t *testing.T) {
	client := redis.NewClient(&redis.Options{Addr: "127.0.0.1:1"})
	if err := client.Close(); err != nil {
		t.Fatal(err)
	}
	s := &server{redis: client}
	_, _, err := s.streamCursor(context.Background(), "fixture:unused", "invalid", true)
	if err == nil {
		t.Fatal("closed client unexpectedly succeeded")
	}
	if got := s.sseResync.snapshot(); got != (sseResyncSnapshot{}) {
		t.Fatalf("failed lookup counted: %+v", got)
	}
}
