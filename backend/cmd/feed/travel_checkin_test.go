package main

import (
	"testing"
	"time"
)

func TestTravelManualCheckinWireFormat(t *testing.T) {
	for _, tc := range []struct {
		line string
		want travelPoint
		ok   bool
	}{
		{"📍 Hà Nội [map:21.028500,105.854200]", travelPoint{105.8542, 21.0285}, true},
		{"📍 Sydney [map:-33.868800,151.209300]\r", travelPoint{151.2093, -33.8688}, true},
		{"📍 Hà Nội", travelPoint{}, false},
		{"Caption [map:21.0,105.0]", travelPoint{}, false},
		{"📍 Out of range [map:91.0,105.0]", travelPoint{}, false},
		{"📍 Invalid longitude [map:21.0,181.0]", travelPoint{}, false},
		{"📍 NaN [map:NaN,105]", travelPoint{}, false},
		{"📍 Hanoi [map:21,105] extra", travelPoint{}, false},
	} {
		got, ok := manualTravelPoint(tc.line)
		if ok != tc.ok || got != tc.want {
			t.Fatalf("%q: got %v %v", tc.line, got, ok)
		}
	}
	now := time.Now().UTC()
	lat, lon, accuracy := 35.6762, 139.6503, 10.0
	gps := &postLocation{Latitude: &lat, Longitude: &lon, Accuracy: &accuracy, CapturedAt: now.Add(-time.Second)}
	point, when, ok := travelCheckinPoint("📍 Hà Nội [map:21.0285,105.8542]", gps, now)
	if !ok || point != (travelPoint{105.8542, 21.0285}) || !when.Equal(now) {
		t.Fatal("manual destination did not take precedence")
	}
	point, when, ok = travelCheckinPoint("📍 Hà Nội", gps, now)
	if !ok || point != (travelPoint{lon, lat}) || !when.Equal(gps.CapturedAt) {
		t.Fatal("text label must not replace GPS evidence")
	}
	if _, _, ok = travelCheckinPoint("📍 Hà Nội", nil, now); ok {
		t.Fatal("text-only location counted")
	}
}

func TestTravelCheckinPrecisionAndTimeBoundaries(t *testing.T) {
	now := time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)
	for _, tc := range []struct {
		name string
		line string
		want travelPoint
		ok   bool
	}{
		{"north_east", "📍 North [map:90,180]", travelPoint{180, 90}, true},
		{"south_west", "📍 South [map:-90,-180]", travelPoint{-180, -90}, true},
		{"equator_prime_meridian", "📍 Gulf of Guinea [map:0,0]", travelPoint{0, 0}, true},
		{"longitude_outside", "📍 Pacific [map:0,-180.000001]", travelPoint{}, false},
		{"latitude_outside", "📍 Pole [map:-90.000001,0]", travelPoint{}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, at, ok := travelCheckinPoint(tc.line, nil, now)
			if ok != tc.ok || got != tc.want || (ok && !at.Equal(now)) || (!ok && !at.IsZero()) {
				t.Fatalf("point=%v at=%v valid=%v", got, at, ok)
			}
		})
	}
	for _, tc := range []struct {
		name     string
		accuracy float64
		offset   time.Duration
		ok       bool
	}{
		{"oldest_valid", 10, -2 * time.Minute, true},
		{"one_ns_too_old", 10, -2*time.Minute - time.Nanosecond, false},
		{"latest_valid", 10, 15 * time.Second, true},
		{"one_ns_too_new", 10, 15*time.Second + time.Nanosecond, false},
		{"maximum_passport_accuracy", 1000, 0, true},
		{"outside_passport_accuracy", 1000.0001, 0, false},
		{"positive_submeter_accuracy", 0.1, 0, true},
		{"zero_accuracy", 0, 0, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			lat, lon := -33.8688, 151.2093
			loc := &postLocation{Latitude: &lat, Longitude: &lon, Accuracy: &tc.accuracy, CapturedAt: now.Add(tc.offset)}
			got, at, ok := travelCheckinPoint("Sydney trip", loc, now)
			if ok != tc.ok || (ok && (got != (travelPoint{lon, lat}) || !at.Equal(loc.CapturedAt))) ||
				(!ok && (got != (travelPoint{}) || !at.IsZero())) {
				t.Fatalf("point=%v at=%v valid=%v", got, at, ok)
			}
		})
	}
}
