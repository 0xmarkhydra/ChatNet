package marketplace

import (
	"strings"
	"testing"
)

func TestProductCategory(t *testing.T) {
	for _, value := range []string{"electronics", "esim_tickets", "home", "fashion", "sports", "other"} {
		if !ValidCategory(value) {
			t.Errorf("category %q rejected", value)
		}
	}
	for _, value := range []string{"", "Electronics", " electronics", "cars"} {
		if ValidCategory(value) {
			t.Errorf("category %q accepted", value)
		}
	}
}

func TestProductCondition(t *testing.T) {
	for _, value := range []string{"unspecified", "new", "like_new", "used"} {
		if !ValidCondition(value) {
			t.Errorf("condition %q rejected", value)
		}
	}
	for _, value := range []string{"", "NEW", "used ", "excellent"} {
		if ValidCondition(value) {
			t.Errorf("condition %q accepted", value)
		}
	}
}

func TestProductArea(t *testing.T) {
	cases := []struct {
		name, value string
		valid       bool
	}{
		{"omitted", "", true},
		{"Vietnamese", "Đà Nẵng", true},
		{"Asian scripts", "東京 서울", true},
		{"ordinary punctuation", "St. John's 2", true},
		{"typographic apostrophe", "O’Connell", true},
		{"hyphen", "Thành-phố 2", true},
		{"exact rune limit", strings.Repeat("京", 80), true},
		{"above rune limit", strings.Repeat("京", 81), false},
		{"digits only", "123", false},
		{"whitespace only", " ", false},
		{"invalid UTF-8", string([]byte{0xff}), false},
		{"emoji", "Tokyo 🧳", false},
		{"newline", "Tokyo\nSeoul", false},
		{"slash", "Tokyo/Seoul", false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := ValidArea(tc.value); got != tc.valid {
				t.Fatalf("ValidArea(%q) = %v; want %v", tc.value, got, tc.valid)
			}
		})
	}
}
