package travel

import (
	"encoding/json"
	"fmt"
	"maps"
	"reflect"
	"sort"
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

func TestVisitListSortParity(t *testing.T) {
	base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	zones := []*time.Location{time.UTC, time.FixedZone("UTC+7", 7*3600), time.FixedZone("UTC-5", -5*3600)}
	for _, n := range []int{0, 1, 34, 200} {
		t.Run(fmt.Sprint(n), func(t *testing.T) {
			for rotation := 0; rotation < 12; rotation++ {
				input := make(map[string]time.Time, n)
				for i := 0; i < n; i++ {
					input[fmt.Sprintf("synthetic-%03d", i)] = base.Add(time.Duration((i+rotation)%max(1, n/4)) * time.Hour).In(zones[(i+rotation)%len(zones)])
				}
				before := maps.Clone(input)
				// Independent previous comparator, including equal instants with different offsets.
				want := make([]Visit, 0, len(input))
				for code, at := range input {
					want = append(want, Visit{Code: code, FirstVisitedAt: at})
				}
				sort.Slice(want, func(i, j int) bool {
					if want[i].FirstVisitedAt.Equal(want[j].FirstVisitedAt) {
						return want[i].Code < want[j].Code
					}
					return want[i].FirstVisitedAt.Before(want[j].FirstVisitedAt)
				})
				got := VisitList(input)
				gotJSON, gotErr := json.Marshal(got)
				wantJSON, wantErr := json.Marshal(want)
				if gotErr != nil || wantErr != nil || string(gotJSON) != string(wantJSON) {
					t.Fatalf("rotation %d: got %s (%v), want %s (%v)", rotation, gotJSON, gotErr, wantJSON, wantErr)
				}
				if !reflect.DeepEqual(input, before) {
					t.Fatal("visit list changed the input map")
				}
			}
		})
	}
}
