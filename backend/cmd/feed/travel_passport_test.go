package main

import (
	"reflect"
	"testing"
	"time"

	traveldomain "chatnet/cmd/feed/internal/travel"
)

func TestTravelCatalogAndBadges(t *testing.T) {
	codes := map[string]bool{}
	for _, p := range travelProvinces {
		if codes[p.Code] || p.Name == "" {
			t.Fatalf("invalid province %+v", p)
		}
		codes[p.Code] = true
	}
	if len(codes) != 34 || !codes["01"] || !codes["79"] {
		t.Fatalf("unexpected catalog: %d", len(codes))
	}
	if got := travelBadges(34, 3, 5); !reflect.DeepEqual(got, []string{"first_checkin", "ten_provinces", "all_vietnam", "three_countries", "five_shared_trips"}) {
		t.Fatal(got)
	}
	if len(travelBadges(0, 0, 0)) != 0 {
		t.Fatal("empty passport earned badges")
	}
}

func TestTravelVisitDedup(t *testing.T) {
	visits := map[string]time.Time{}
	now := time.Now()
	old := now.Add(-time.Hour)
	travelRemember(visits, "VN", now)
	travelRemember(visits, "VN", old)
	travelRemember(visits, "VN", now)
	travelRemember(visits, "", old)
	travelRemember(visits, "JP", now)
	got := travelVisitList(visits)
	if len(got) != 2 || got[0].Code != "VN" || !got[0].FirstVisitedAt.Equal(old) {
		t.Fatal(got)
	}
}
func TestTravelCheckinValidation(t *testing.T) {
	now := time.Now()
	lat, lon, accuracy := 21.0, 105.8, 50.0
	p := &postLocation{Latitude: &lat, Longitude: &lon, Accuracy: &accuracy, CapturedAt: now.Add(-time.Minute)}
	if !validTravelCheckin(p, now) {
		t.Fatal("valid checkin rejected")
	}
	accuracy = 1001
	if validTravelCheckin(p, now) {
		t.Fatal("inaccurate checkin accepted")
	}
	accuracy = 50
	p.CapturedAt = now.Add(-3 * time.Minute)
	if validTravelCheckin(p, now) {
		t.Fatal("stale checkin accepted")
	}
	if validTravelCheckin(nil, now) {
		t.Fatal("missing coordinates accepted")
	}
}
func TestTravelGeometry(t *testing.T) {
	square := func(x1, y1, x2, y2 float64) travelRing {
		return travelRing{{x1, y1}, {x2, y1}, {x2, y2}, {x1, y2}, {x1, y1}}
	}
	country, err := newTravelArea("VN", "", travelPolygon{square(100, 10, 110, 25)})
	if err != nil {
		t.Fatal(err)
	}
	a, err := newTravelArea("VN", "01", travelPolygon{square(104, 20, 106, 22), square(104.5, 20.5, 105, 21)})
	if err != nil {
		t.Fatal(err)
	}
	b, err := newTravelArea("VN", "04", travelPolygon{square(106, 20, 108, 22)})
	if err != nil {
		t.Fatal(err)
	}
	g := travelGeography{Areas: []travelArea{country, a, b}}
	for _, tc := range []struct {
		lat, lon float64
		c, p     string
	}{{21, 105.5, "VN", "01"}, {21, 106, "VN", ""}, {20.7, 104.7, "VN", ""}, {0, 0, "", ""}} {
		c, p := g.resolve(tc.lat, tc.lon)
		if c != tc.c || p != tc.p {
			t.Fatalf("%+v got %s/%s", tc, c, p)
		}
	}
}
func TestTravelTripValidation(t *testing.T) {
	trip := travelTrip{Title: "Trip", Destination: "Hanoi", StartDate: "2026-12-10", EndDate: "2026-12-12"}
	if !validTravelTrip(trip) {
		t.Fatal("valid trip rejected")
	}
	trip.LookingForCompanion = true
	if validTravelTrip(trip) {
		t.Fatal("companion allowed without current trip")
	}
	trip.Current = true
	if !validTravelTrip(trip) {
		t.Fatal("current trip rejected")
	}
	trip.EndDate = "2026-12-09"
	if validTravelTrip(trip) {
		t.Fatal("invalid dates accepted")
	}
}

// A passport rebuilt from the same visits must retain its earliest evidence
// and stable ordering regardless of import order or duplicate deliveries.
func TestTravelVisitReplayOrderIndependence(t *testing.T) {
	first := time.Date(2024, time.February, 29, 23, 59, 59, 999999000, time.UTC)
	next := first.Add(time.Microsecond)
	later := first.Add(24 * time.Hour)
	events := []traveldomain.Visit{
		{Code: "VN", FirstVisitedAt: later},
		{Code: "JP", FirstVisitedAt: next},
		{Code: "KR", FirstVisitedAt: first},
		{Code: "VN", FirstVisitedAt: first},
		{Code: "JP", FirstVisitedAt: later},
		{Code: "", FirstVisitedAt: first.Add(-time.Hour)},
	}
	want := []traveldomain.Visit{{Code: "KR", FirstVisitedAt: first}, {Code: "VN", FirstVisitedAt: first}, {Code: "JP", FirstVisitedAt: next}}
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
			travelRemember(visits, v.Code, v.FirstVisitedAt)
		}
		if got := travelVisitList(visits); !reflect.DeepEqual(got, want) {
			t.Fatalf("order %d: got %+v, want %+v", orders, got, want)
		}
		for j := len(events) - 1; j >= 0; j-- {
			v := events[j]
			travelRemember(visits, v.Code, v.FirstVisitedAt)
		}
		if got := travelVisitList(visits); !reflect.DeepEqual(got, want) {
			t.Fatalf("replay of order %d: got %+v, want %+v", orders, got, want)
		}
	}
	permute(0)
	if orders != 720 {
		t.Fatalf("checked %d orders, want 720", orders)
	}
	if got := travelVisitList(nil); got == nil || len(got) != 0 {
		t.Fatalf("empty passport must have an empty list: %#v", got)
	}
}
