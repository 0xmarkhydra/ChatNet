package marketplace

import (
	"fmt"
	"math"
	"slices"
	"testing"
)

// The pure quote rule must retain exact integer arithmetic for large input
// lists, independently of any HTTP page size or checkout storage limits.
func TestQuoteLargeSyntheticBasketBoundaries(t *testing.T) {
	for _, n := range []int{201, 1000} {
		t.Run(fmt.Sprint(n), func(t *testing.T) {
			lines := make([]QuoteLine, n)
			for i := range lines {
				lines[i] = QuoteLine{ID: int64(i + 1), Price: 1, Unit: "VND", Stock: 99, Quantity: 99}
			}
			lines[n-1].Price = math.MaxInt64 - int64((n-1)*99)
			lines[n-1].Quantity = 1
			cases := []struct {
				name      string
				change    func([]QuoteLine)
				want      int64
				wantError string
			}{
				{"exact max", func([]QuoteLine) {}, math.MaxInt64, ""},
				{"reversed exact max", func(v []QuoteLine) { slices.Reverse(v) }, math.MaxInt64, ""},
				{"last line sum overflow", func(v []QuoteLine) { v[n-1].Price++ }, 0, "overflow"},
				{"last line product overflow", func(v []QuoteLine) { v[n-1].Price = math.MaxInt64; v[n-1].Quantity = 2 }, 0, "overflow"},
				{"late currency mismatch", func(v []QuoteLine) { v[n-1].Unit = "USD" }, 0, "unavailable items"},
				{"late stock shortage", func(v []QuoteLine) { v[n-1].Stock = 0 }, 0, "unavailable items"},
			}
			for _, tc := range cases {
				t.Run(tc.name, func(t *testing.T) {
					input := slices.Clone(lines)
					tc.change(input)
					before := slices.Clone(input)
					got, unit, err := Quote(input)
					if tc.wantError != "" {
						if err == nil || err.Error() != tc.wantError || got != 0 || unit != "" {
							t.Fatal("invalid quote result")
						}
					} else if got != tc.want || unit != "VND" || err != nil {
						t.Fatal("exact quote result changed")
					}
					if !slices.Equal(input, before) {
						t.Fatal("basket mutated")
					}
				})
			}
		})
	}
}

func BenchmarkQuoteBasket(b *testing.B) {
	for _, kind := range []string{"normal", "limit"} {
		for _, n := range []int{1, 10, 200, 1000} {
			lines := make([]QuoteLine, n)
			for i := range lines {
				price := int64(1000 + i)
				if kind == "limit" {
					price = math.MaxInt64 / int64(n*99)
				}
				lines[i] = QuoteLine{ID: int64(i + 1), Price: price, Unit: "VND", Stock: 99, Quantity: 99}
			}
			b.Run(fmt.Sprintf("%s/%d", kind, n), func(b *testing.B) {
				b.ReportAllocs()
				for i := 0; i < b.N; i++ {
					if total, unit, err := Quote(lines); err != nil || total <= 0 || unit != "VND" {
						b.Fatal("valid fixture rejected")
					}
				}
			})
		}
	}
}
