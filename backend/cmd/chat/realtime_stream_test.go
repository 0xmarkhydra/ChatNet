package main

import (
	"context"
	"os"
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
		if validStreamID(id) {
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
	if id, reset, err := s.streamCursor(ctx, key, first, true); err != nil || reset || id != first {
		t.Fatalf("valid cursor: %q %t %v", id, reset, err)
	}
	for _, bad := range []string{"bad", "0-0", "1-0"} {
		if id, reset, err := s.streamCursor(ctx, key, bad, true); err != nil || !reset || id != first {
			t.Fatalf("invalid cursor: %q %t %v", id, reset, err)
		}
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
	case <-ctx.Done():
		t.Fatal(ctx.Err())
	}
}
