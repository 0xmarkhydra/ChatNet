package main

import "testing"

func TestValidPlaceCategory(t *testing.T) {
	for _, cat := range []string{"food", "cafe", "hotel", "attraction", "shop", "other"} {
		if !validPlaceCategory(cat) {
			t.Errorf("expected category %q to be valid", cat)
		}
	}
	for _, cat := range []string{"", "invalid", "restaurant"} {
		if validPlaceCategory(cat) {
			t.Errorf("expected category %q to be invalid", cat)
		}
	}
}
