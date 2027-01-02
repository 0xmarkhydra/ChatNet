package marketplace

import (
	"math/rand"
	"strings"
	"testing"
	"unicode/utf8"
)

func TestNormalizeProductFiltersContract(t *testing.T) {
	base := ProductFilters{Category: "  electronics ", Query: "  V\u00e9 t\u00e0u  ", City: " \u0110\u00e0 N\u1eb5ng ", District: " District 1 ", Condition: " new "}
	want := ProductFilters{Category: "electronics", Query: "V\u00e9 t\u00e0u", City: "\u0110\u00e0 N\u1eb5ng", District: "District 1", Condition: "new"}
	if got, ok := NormalizeProductFilters(base); !ok || got != want {
		t.Fatalf("got %+v %v, want %+v true", got, ok, want)
	}
	for _, tc := range []struct {
		name string
		f    ProductFilters
		ok   bool
	}{
		{"all optional", ProductFilters{}, true},
		{"max query runes", ProductFilters{Query: strings.Repeat("\u1ec5", 120)}, true},
		{"over query runes", ProductFilters{Query: strings.Repeat("\u1ec5", 121)}, false},
		{"unknown category", ProductFilters{Category: "cars"}, false},
		{"unknown condition", ProductFilters{Condition: "excellent"}, false},
		{"numeric city", ProductFilters{City: "123"}, false},
		{"area boundary", ProductFilters{District: strings.Repeat("\u1ec5", 80)}, true},
		{"area over boundary", ProductFilters{District: strings.Repeat("\u1ec5", 81)}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, ok := NormalizeProductFilters(tc.f); ok != tc.ok {
				t.Fatalf("valid=%v want %v", ok, tc.ok)
			}
		})
	}
}

func TestNormalizeProductFiltersMatchesPreviousRules(t *testing.T) {
	rng := rand.New(rand.NewSource(1809))
	for i := 0; i < 2000; i++ {
		f := ProductFilters{
			Category:  []string{"", " electronics ", "other", "cars"}[rng.Intn(4)],
			Query:     []string{"", "  \u0110a  ", strings.Repeat("a", 121), "a\x00b", "\xff"}[rng.Intn(5)],
			City:      []string{"", " \u0110\u00e0 N\u1eb5ng ", "123", "A-B"}[rng.Intn(4)],
			District:  []string{"", " District 1 ", strings.Repeat("a", 81)}[rng.Intn(3)],
			Condition: []string{"", " new ", "used", "excellent"}[rng.Intn(4)],
		}
		want := ProductFilters{Category: strings.TrimSpace(f.Category), Query: strings.TrimSpace(f.Query), City: strings.TrimSpace(f.City), District: strings.TrimSpace(f.District), Condition: strings.TrimSpace(f.Condition)}
		valid := !(want.Category != "" && !ValidCategory(want.Category) || utf8.RuneCountInString(want.Query) > 120 || strings.ContainsRune(want.Query, 0) ||
			!ValidArea(want.City) || !ValidArea(want.District) || want.Condition != "" && !ValidCondition(want.Condition))
		if got, ok := NormalizeProductFilters(f); got != want || ok != valid {
			t.Fatalf("fixture %d: got %+v %v, want %+v %v", i, got, ok, want, valid)
		}
	}
}
