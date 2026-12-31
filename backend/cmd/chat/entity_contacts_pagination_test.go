package main

import (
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
		page.times = append(page.times, created)
		page.users[id] = entityUser{ID: id, Version: 1}
		page.contacts[id] = entityContact{ID: id, Version: 1}
		page.showOnline[id] = i%2 == 0
		page.lastTime = created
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
