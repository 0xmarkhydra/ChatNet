package marketplace

import (
	"math"
	"slices"
	"testing"
)

func TestQuoteContract(t *testing.T) {
	for _, tc := range []struct {
		name                string
		lines               []QuoteLine
		wantTotal           int64
		wantUnit, wantError string
	}{
		{"exact amount", []QuoteLine{{ID: 1, Title: "one", Price: math.MaxInt64, Unit: "VND", Stock: 1, Quantity: 1}}, math.MaxInt64, "VND", ""},
		{"late invalid line", []QuoteLine{{ID: 1, Price: 10, Unit: "VND", Stock: 2, Quantity: 2}, {ID: 2, Price: 5, Unit: "VND", Stock: 0, Quantity: 1}}, 0, "", "unavailable items"},
		{"late overflow", []QuoteLine{{Price: math.MaxInt64 - 1, Unit: "VND", Stock: 1, Quantity: 1}, {Price: 2, Unit: "VND", Stock: 1, Quantity: 1}}, 0, "", "overflow"},
		{"empty cart", nil, 0, "", "empty cart"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			before := slices.Clone(tc.lines)
			total, unit, err := Quote(tc.lines)
			if total != tc.wantTotal || unit != tc.wantUnit {
				t.Fatalf("quote = (%d, %q), want (%d, %q)", total, unit, tc.wantTotal, tc.wantUnit)
			}
			if tc.wantError == "" && err != nil || tc.wantError != "" && (err == nil || err.Error() != tc.wantError) {
				t.Fatalf("error = %v, want %q", err, tc.wantError)
			}
			if !slices.Equal(tc.lines, before) {
				t.Fatal("Quote mutated input")
			}
		})
	}
}
