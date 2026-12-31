package main

import (
	"fmt"
	"reflect"
	"testing"
	"time"
)

func paginationFixture(count int, tied bool) contactPage {
	page := contactPage{
		ids:        []int64{},
		users:      map[int64]entityUser{},
		contacts:   map[int64]entityContact{},
		showOnline: map[int64]bool{},
	}
	base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	for i := 0; i < count; i++ {
		id := int64(100000 - i)
		created := base
		if !tied {
			created = base.Add(-time.Duration(i) * time.Microsecond)
		}
		page.ids = append(page.ids, id)
		page.recordSortTime(created)
		page.users[id] = entityUser{ID: id, Version: 1}
		page.contacts[id] = entityContact{ID: id, Version: 1}
		page.showOnline[id] = i%2 == 0
	}
	return page
}

func TestContactPageTrimLookahead(t *testing.T) {
	// Every valid limit, empty/short/exact/one-extra pages, with and without
	// identical sort timestamps (the cursor's secondary ID breaks ties).
	for limit := 1; limit <= 100; limit++ {
		for _, count := range []int{0, limit - 1, limit, limit + 1} {
			for _, tied := range []bool{false, true} {
				page := paginationFixture(count, tied)
				retained := count
				if retained > limit {
					retained = limit
				}
				want := paginationFixture(retained, tied)
				more := page.trimLookahead(limit)
				if more != (count > limit) || !reflect.DeepEqual(page.ids, want.ids) ||
					!reflect.DeepEqual(page.users, want.users) || !reflect.DeepEqual(page.contacts, want.contacts) ||
					!reflect.DeepEqual(page.showOnline, want.showOnline) || !page.lastTime.Equal(want.lastTime) {
					t.Fatalf("trim changed retained rows or cursor at limit=%d count=%d tied=%t", limit, count, tied)
				}
				if page.trimLookahead(limit) {
					t.Fatalf("second trim removed another row at limit=%d count=%d tied=%t", limit, count, tied)
				}
			}
		}
	}
}

func TestContactPageRecordSortTime(t *testing.T) {
	var page contactPage
	if !page.lastTime.IsZero() || !page.previousTime.IsZero() {
		t.Fatal("empty page has unexpected cursor timestamps")
	}
	first := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	page.recordSortTime(first)
	if !page.lastTime.Equal(first) || !page.previousTime.IsZero() {
		t.Fatal("single row timestamps differ")
	}
	for i := 1; i <= 10000; i++ {
		page.recordSortTime(first.Add(-time.Duration(i) * time.Microsecond))
	}
	if !page.lastTime.Equal(first.Add(-10000*time.Microsecond)) ||
		!page.previousTime.Equal(first.Add(-9999*time.Microsecond)) {
		t.Fatal("large page cursor timestamps differ")
	}
}

var contactSortTimeSink [2]time.Time

func BenchmarkContactPageSortTime(b *testing.B) {
	for _, n := range []int{1, 100, 1000, 10000} {
		times := make([]time.Time, n)
		base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
		for i := range times {
			times[i] = base.Add(-time.Duration(i) * time.Microsecond)
		}
		b.Run(fmt.Sprintf("legacy/%d", n), func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				var history []time.Time
				var last, previous time.Time
				for _, created := range times {
					history = append(history, created)
					last = created
				}
				if len(history) > 1 {
					previous = history[len(history)-2]
				}
				contactSortTimeSink = [2]time.Time{last, previous}
			}
		})
		b.Run(fmt.Sprintf("bounded/%d", n), func(b *testing.B) {
			b.ReportAllocs()
			for i := 0; i < b.N; i++ {
				var page contactPage
				for _, created := range times {
					page.recordSortTime(created)
				}
				contactSortTimeSink = [2]time.Time{page.lastTime, page.previousTime}
			}
		})
	}
}
