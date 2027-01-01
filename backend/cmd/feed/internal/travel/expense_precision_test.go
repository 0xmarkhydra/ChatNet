package travel

import (
	"fmt"
	"slices"
	"testing"
)

func TestWeightedExpenseExactLargeProduct(t *testing.T) {
	one := int64(1)
	almostMax := MaxExpenseMinor - 1
	max := MaxExpenseMinor
	maxLess50 := MaxExpenseMinor - 50
	many := make([]ExpenseShareInput, 51)
	wantMany := make([]int64, 51)
	many[0] = ExpenseShareInput{UserID: 1, Parts: &maxLess50}
	wantMany[0] = maxLess50
	for i := 1; i < len(many); i++ {
		many[i] = ExpenseShareInput{UserID: int64(i + 1), Parts: &one}
		wantMany[i] = 1
	}
	cases := []struct {
		name         string
		amount       int64
		participants []ExpenseShareInput
		want         []int64
	}{
		{"106 bit exact product", max, []ExpenseShareInput{{UserID: 1, Parts: &max}}, []int64{max}},
		{"large product with deterministic remainder", almostMax, []ExpenseShareInput{{UserID: 1, Parts: &almostMax}, {UserID: 2, Parts: &one}}, []int64{almostMax, 0}},
		{"51 participants exact conservation", max, many, wantMany},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			for _, reverse := range []bool{false, true} {
				participants := slices.Clone(tc.participants)
				if reverse {
					slices.Reverse(participants)
				}
				in := ExpenseInput{Name: "fixture", Currency: "VND", Day: "2028-02-29", PaidBy: 1, AmountMinor: tc.amount, SplitMethod: "parts", Participants: participants}
				shares, ok := NormalizeExpense(&in)
				if !ok || len(shares) != len(tc.want) {
					t.Fatal("valid split rejected")
				}
				var total int64
				for i, share := range shares {
					if share.UserID != int64(i+1) || share.AmountMinor != tc.want[i] {
						t.Fatalf("share %d = %d, want %d", i, share.AmountMinor, tc.want[i])
					}
					total += share.AmountMinor
				}
				if total != tc.amount {
					t.Fatal("amount not conserved")
				}
			}
		})
	}
}

// BenchmarkExpenseAllocation exercises the public expense rule, including
// the input copy needed to repeat a mutating normalization on the same fixture.
func BenchmarkExpenseAllocation(b *testing.B) {
	for _, method := range []string{"equal", "parts"} {
		for _, n := range []int{2, 10, 51} {
			parts := make([]ExpenseShareInput, n)
			for i := range parts {
				parts[i].UserID = int64(n - i)
				if method == "parts" {
					weight := MaxExpenseMinor/int64(n) - int64(i)
					parts[i].Parts = &weight
				}
			}
			fixture := ExpenseInput{Name: " fixture ", Currency: " vnd ", Day: "2028-02-29", PaidBy: 1, AmountMinor: MaxExpenseMinor, SplitMethod: method, Participants: parts}
			b.Run(fmt.Sprintf("%s/%d", method, n), func(b *testing.B) {
				b.ReportAllocs()
				for i := 0; i < b.N; i++ {
					in := fixture
					in.Participants = slices.Clone(fixture.Participants)
					if got, ok := NormalizeExpense(&in); !ok || len(got) != n {
						b.Fatal("valid benchmark split rejected")
					}
				}
			})
		}
	}
}
