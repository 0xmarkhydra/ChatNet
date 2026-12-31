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

func TestCursorExactBoundaries(t *testing.T) {
	now := time.Date(2026, time.December, 31, 3, 15, 0, 123456789, time.UTC)
	const maxSafeID = int64(1<<53 - 1)
	base := Cursor{
		Scope: "contacts:fixture", SortTime: now.Add(-time.Hour), ID: maxSafeID,
		IssuedAt: now.Add(-cursorLifetime),
	}
	got, err := ParseCursor(base.Encode(), base.Scope, now)
	if err != nil || got.ID != base.ID || got.Scope != base.Scope ||
		!got.SortTime.Equal(base.SortTime) || !got.IssuedAt.Equal(base.IssuedAt) {
		t.Fatalf("exact boundary round trip: %+v %v", got, err)
	}
	for _, tc := range []struct {
		name string
		edit func(*Cursor)
		want error
	}{
		{"one nanosecond expired", func(c *Cursor) { c.IssuedAt = c.IssuedAt.Add(-time.Nanosecond) }, ErrExpiredCursor},
		{"future issue time", func(c *Cursor) { c.IssuedAt = now.Add(time.Nanosecond) }, ErrInvalidCursor},
		{"zero ID", func(c *Cursor) { c.ID = 0 }, ErrInvalidCursor},
		{"ID above exact client range", func(c *Cursor) { c.ID = maxSafeID + 1 }, ErrInvalidCursor},
		{"absent sort time", func(c *Cursor) { c.SortTime = time.Time{} }, ErrInvalidCursor},
		{"absent issue time", func(c *Cursor) { c.IssuedAt = time.Time{} }, ErrInvalidCursor},
	} {
		t.Run(tc.name, func(t *testing.T) {
			item := base
			tc.edit(&item)
			if _, err := ParseCursor(item.Encode(), item.Scope, now); !errors.Is(err, tc.want) {
				t.Fatalf("got %v want %v", err, tc.want)
			}
		})
	}
}

func BenchmarkParseCursor(b *testing.B) {
	now := time.Date(2026, time.December, 31, 3, 15, 0, 123456789, time.UTC)
	const scope = "contacts:fixture"
	raws := []string{
		(Cursor{Scope: scope, SortTime: now.Add(-time.Second), IssuedAt: now, ID: 1}).Encode(),
		(Cursor{Scope: scope, SortTime: now.Add(-time.Hour), IssuedAt: now.Add(-time.Minute), ID: 1<<53 - 1}).Encode(),
		(Cursor{Scope: scope, SortTime: now.Add(-24 * time.Hour), IssuedAt: now.Add(-time.Hour), ID: 50000}).Encode(),
	}
	b.ReportAllocs()
	b.ResetTimer()
	for i := 0; i < b.N; i++ {
		if _, err := ParseCursor(raws[i%len(raws)], scope, now); err != nil {
			b.Fatal(err)
		}
	}
}
