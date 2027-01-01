package main

import (
	"strings"
	"testing"

	traveldomain "chatnet/cmd/feed/internal/travel"
)

func TestTravelBadgeProvinceCatalog(t *testing.T) {
	provinces := map[string]bool{}
	for _, p := range travelProvinces {
		provinces[p.Code] = true
	}
	for _, code := range strings.Fields("01 37 38 40 42 44 46 48 51 52 66 56 68 75 79 22 31 33 82 86 91 92 96") {
		if !provinces[code] {
			t.Errorf("unknown province %s", code)
		}
	}
	tally := traveldomain.BadgeTally{}
	for _, p := range travelProvinces {
		tally.Add(traveldomain.BadgeCheckin{Province: p.Code})
	}
	for _, badge := range tally.Levels(0, true) {
		if badge.Code == "train" {
			if badge.Level != 5 || badge.Value < 15 {
				t.Fatalf("current province catalog cannot reach maximum train badge: %+v", badge)
			}
			return
		}
	}
	t.Fatal("missing train badge")
}
