package httpx

import (
	"errors"
	"testing"
	"time"
)

func TestCursorScopeAndExpiry(t *testing.T) {
	now := time.Now().UTC()
	item := Cursor{Scope: "contacts:1", SortTime: now.Add(-time.Hour), ID: 5, IssuedAt: now}
	raw := item.Encode()
	got, err := ParseCursor(raw, item.Scope, now)
	if err != nil || got.ID != item.ID || !got.SortTime.Equal(item.SortTime) {
		t.Fatalf("round trip: %+v %v", got, err)
	}
	for _, tc := range []struct {
		raw, scope string
		now        time.Time
		want       error
	}{
		{"bad", item.Scope, now, ErrInvalidCursor},
		{raw, "contacts:2", now, ErrInvalidCursor},
		{raw, item.Scope, now.Add(cursorLifetime + time.Second), ErrExpiredCursor},
	} {
		if _, err := ParseCursor(tc.raw, tc.scope, tc.now); !errors.Is(err, tc.want) {
			t.Fatalf("got %v want %v", err, tc.want)
		}
	}
}
