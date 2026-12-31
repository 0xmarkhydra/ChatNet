package travel

import (
	"reflect"
	"testing"
	"time"
)

func TestTravelVisitDedup(t *testing.T) {
	visits := map[string]time.Time{}
	now := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	old := now.Add(-time.Hour)
	RememberVisit(visits, "VN", now)
	RememberVisit(visits, "VN", old)
	RememberVisit(visits, "VN", now)
	RememberVisit(visits, "", old)
	RememberVisit(visits, "JP", now)
	got := VisitList(visits)
	if len(got) != 2 || got[0].Code != "VN" || !got[0].FirstVisitedAt.Equal(old) {
		t.Fatal(got)
	}
}
func TestTravelVisitReplayOrderIndependence(t *testing.T) {
	first := time.Date(2024, time.February, 29, 23, 59, 59, 999999000, time.UTC)
	next := first.Add(time.Microsecond)
	later := first.Add(24 * time.Hour)
	events := []Visit{
		{Code: "VN", FirstVisitedAt: later},
		{Code: "JP", FirstVisitedAt: next},
		{Code: "KR", FirstVisitedAt: first},
		{Code: "VN", FirstVisitedAt: first},
		{Code: "JP", FirstVisitedAt: later},
		{Code: "", FirstVisitedAt: first.Add(-time.Hour)},
	}
	want := []Visit{{Code: "KR", FirstVisitedAt: first}, {Code: "VN", FirstVisitedAt: first}, {Code: "JP", FirstVisitedAt: next}}
	orders := 0
	var permute func(int)
	permute = func(i int) {
		if i < len(events) {
			for j := i; j < len(events); j++ {
				events[i], events[j] = events[j], events[i]
				permute(i + 1)
				events[i], events[j] = events[j], events[i]
			}
			return
		}
		orders++
		visits := map[string]time.Time{}
		for _, v := range events {
			RememberVisit(visits, v.Code, v.FirstVisitedAt)
		}
		if got := VisitList(visits); !reflect.DeepEqual(got, want) {
			t.Fatalf("order %d: got %+v, want %+v", orders, got, want)
		}
		for j := len(events) - 1; j >= 0; j-- {
			v := events[j]
			RememberVisit(visits, v.Code, v.FirstVisitedAt)
		}
		if got := VisitList(visits); !reflect.DeepEqual(got, want) {
			t.Fatalf("replay of order %d: got %+v, want %+v", orders, got, want)
		}
	}
	permute(0)
	if orders != 720 {
		t.Fatalf("checked %d orders, want 720", orders)
	}
	if got := VisitList(nil); got == nil || len(got) != 0 {
		t.Fatalf("empty passport must have an empty list: %#v", got)
	}
}
