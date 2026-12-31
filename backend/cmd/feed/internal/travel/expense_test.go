package travel

import (
	"reflect"
	"testing"
)

func TestExpenseAllocationContract(t *testing.T) {
	amount := func(v int64) *int64 { return &v }
	for _, tc := range []struct {
		name, method string
		total        int64
		participants []ExpenseShareInput
		want         []ExpenseShare
	}{
		{"equal remainder follows sorted IDs", "equal", 10, []ExpenseShareInput{{UserID: 3}, {UserID: 1}, {UserID: 2}}, []ExpenseShare{{UserID: 1, AmountMinor: 4}, {UserID: 2, AmountMinor: 3}, {UserID: 3, AmountMinor: 3}}},
		{"weighted remainder", "parts", 5, []ExpenseShareInput{{UserID: 2, Parts: amount(2)}, {UserID: 1, Parts: amount(1)}}, []ExpenseShare{{UserID: 1, AmountMinor: 2, Parts: amount(1)}, {UserID: 2, AmountMinor: 3, Parts: amount(2)}}},
		{"explicit zero share", "amount", 10, []ExpenseShareInput{{UserID: 2, AmountMinor: amount(10)}, {UserID: 1, AmountMinor: amount(0)}}, []ExpenseShare{{UserID: 1, AmountMinor: 0}, {UserID: 2, AmountMinor: 10}}},
		{"maximum exact amount", "equal", MaxExpenseMinor, []ExpenseShareInput{{UserID: 1}}, []ExpenseShare{{UserID: 1, AmountMinor: MaxExpenseMinor}}},
		{"duplicate participant rejected", "equal", 10, []ExpenseShareInput{{UserID: 1}, {UserID: 1}}, nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			in := ExpenseInput{Name: "  Vé tàu  ", Currency: " vnd ", Day: "2028-02-29", PaidBy: 1, AmountMinor: tc.total, SplitMethod: tc.method, Participants: tc.participants}
			shares, ok := NormalizeExpense(&in)
			if ok != (tc.want != nil) {
				t.Fatalf("ok=%v; want %v", ok, tc.want != nil)
			}
			if !ok {
				return
			}
			if !reflect.DeepEqual(shares, tc.want) {
				t.Fatalf("shares = %+v, want %+v", shares, tc.want)
			}
			if in.Name != "Vé tàu" || in.Currency != "VND" || in.AmountMinor != tc.total {
				t.Fatal("normalization changed the expense contract")
			}
			var total int64
			for i, share := range shares {
				total += share.AmountMinor
				if in.Participants[i].UserID != share.UserID {
					t.Fatal("participant order does not match allocated shares")
				}
			}
			if total != tc.total {
				t.Fatalf("allocated %d, want %d", total, tc.total)
			}
		})
	}
}
