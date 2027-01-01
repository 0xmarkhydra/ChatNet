package travel

import (
	"slices"
	"testing"
)

func TestSettlementDomainContract(t *testing.T) {
	tests := []struct {
		name     string
		balances []TripBalance
		want     []TripTransfer
		ok       bool
	}{
		{"stable ties", []TripBalance{{3, -10}, {4, 10}, {2, 10}, {1, -10}}, []TripTransfer{{1, 2, 10}, {3, 4, 10}}, true},
		{"partial transfers", []TripBalance{{1, -15}, {2, 10}, {3, 5}}, []TripTransfer{{1, 2, 10}, {1, 3, 5}}, true},
		{"exact limit", []TripBalance{{1, -MaxExpenseMinor}, {2, MaxExpenseMinor}}, []TripTransfer{{1, 2, MaxExpenseMinor}}, true},
		{"zero balances", []TripBalance{{1, 0}, {2, 0}}, []TripTransfer{}, true},
		{"unbalanced", []TripBalance{{1, -10}, {2, 9}}, nil, false},
		{"out of range", []TripBalance{{1, -MaxExpenseMinor - 1}, {2, MaxExpenseMinor + 1}}, nil, false},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			input := slices.Clone(tt.balances)
			got, ok := NetTripBalances(input)
			if ok != tt.ok || !slices.Equal(got, tt.want) || (got == nil) != (tt.want == nil) {
				t.Fatalf("got %+v, %v; want %+v, %v", got, ok, tt.want, tt.ok)
			}
			if !slices.Equal(input, tt.balances) {
				t.Fatal("settlement mutated input")
			}
		})
	}
}
