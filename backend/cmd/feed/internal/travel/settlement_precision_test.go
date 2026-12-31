package travel

import (
	"fmt"
	"slices"
	"testing"
)

func TestSettlementWideConservation(t *testing.T) {
	const half = 2048
	rows := make([]TripBalance, 2*half)
	for i := 0; i < half; i++ {
		// The running total exceeds int64 in magnitude before the positive balances.
		rows[i] = TripBalance{UserID: int64(half - i), AmountMinor: -MaxExpenseMinor}
		rows[half+i] = TripBalance{UserID: int64(2*half - i), AmountMinor: MaxExpenseMinor}
	}
	before := slices.Clone(rows)
	got, ok := NetTripBalances(rows)
	if !ok || len(got) != half {
		t.Fatal("wide balanced totals rejected")
	}
	for i, x := range got {
		if x.FromUserID != int64(i+1) || x.ToUserID != int64(half+i+1) || x.AmountMinor != MaxExpenseMinor {
			t.Fatalf("transfer %d not exact: %+v", i, x)
		}
	}
	if !slices.Equal(rows, before) {
		t.Fatal("input mutated")
	}
	rows[len(rows)-1].AmountMinor--
	if got, ok := NetTripBalances(rows); ok || got != nil {
		t.Fatal("wide unbalanced totals accepted")
	}
}

func BenchmarkNetTripBalances(b *testing.B) {
	for _, kind := range []string{"tie", "skew"} {
		for _, n := range []int{2, 10, 51, 1000} {
			rows := make([]TripBalance, n)
			for i := range rows {
				rows[i].UserID = int64(n - i)
			}
			if kind == "skew" {
				for i := 0; i < n-1; i++ {
					rows[i].AmountMinor = -1
				}
				rows[n-1].AmountMinor = int64(n - 1)
			} else {
				for i := 0; i < n/2; i++ {
					amount := MaxExpenseMinor - int64(i%7)
					rows[i].AmountMinor = -amount
					rows[n-1-i].AmountMinor = amount
				}
			}
			b.Run(fmt.Sprintf("%s/%d", kind, n), func(b *testing.B) {
				b.ReportAllocs()
				for i := 0; i < b.N; i++ {
					_, ok := NetTripBalances(rows)
					if !ok {
						b.Fatal("valid fixture rejected")
					}
				}
			})
		}
	}
}
