package main

import (
	"encoding/binary"
	"math/big"
	"reflect"
	"slices"
	"testing"
)

func FuzzExpenseSplitConservation(f *testing.F) {
	f.Add(uint64(1), []byte{0, 1, 2}, true)
	f.Add(uint64(maxExpenseMinor-1), []byte{255, 255, 255, 255, 255, 255, 255, 255}, true)
	f.Add(uint64(100), []byte{0, 0, 0}, false)
	f.Fuzz(func(t *testing.T, amountRaw uint64, data []byte, weighted bool) {
		if len(data) > 408 {
			return
		}
		n := min(51, 1+(len(data)+7)/8)
		amount := int64(amountRaw%uint64(maxExpenseMinor)) + 1
		parts := make([]expenseShareInput, n)
		weights := make([]int64, n)
		var total int64
		for i := range parts {
			parts[i].UserID = int64(i + 1)
			weights[i] = 1
			if weighted {
				var buf [8]byte
				start := min(8*i, len(data))
				end := min(start+8, len(data))
				copy(buf[:], data[start:end])
				remaining := maxExpenseMinor - total - int64(n-i-1)
				weights[i] = int64(binary.LittleEndian.Uint64(buf[:])%uint64(remaining)) + 1
				parts[i].Parts = &weights[i]
			}
			total += weights[i]
		}
		method := "equal"
		if weighted {
			method = "parts"
		}
		input := travelExpenseInput{Name: " fixture ", Currency: " vnd ", Day: "2026-12-25", AmountMinor: amount, PaidBy: 1, SplitMethod: method, Participants: slices.Clone(parts)}
		got, ok := normalizeExpense(&input)
		if !ok || len(got) != n {
			t.Fatal("valid split rejected")
		}
		// Independent rational arithmetic and conservation check, including 106-bit products.
		expected := make([]int64, n)
		var sum int64
		for i, w := range weights {
			r := new(big.Rat).SetFrac(big.NewInt(w), big.NewInt(total))
			r.Mul(r, new(big.Rat).SetInt64(amount))
			q := new(big.Int).Quo(r.Num(), r.Denom())
			expected[i] = q.Int64()
			sum += expected[i]
		}
		remainder := amount - sum
		if remainder < 0 || remainder >= int64(n) {
			t.Fatal("invalid oracle remainder")
		}
		sum = 0
		for i, s := range got {
			want := expected[i]
			if int64(i) < remainder {
				want++
			}
			if s.UserID != int64(i+1) || s.AmountMinor != want || s.AmountMinor < 0 {
				t.Fatalf("participant %d got=%d want=%d", i, s.AmountMinor, want)
			}
			sum += s.AmountMinor
		}
		if sum != amount || input.Currency != "VND" || input.Name != "fixture" {
			t.Fatal("conservation or normalization mismatch")
		}
		reversed := slices.Clone(parts)
		slices.Reverse(reversed)
		input.Participants = reversed
		again, ok := normalizeExpense(&input)
		if !ok || !reflect.DeepEqual(got, again) {
			t.Fatal("split changed when input order reversed")
		}
	})
}

func FuzzSettlementExactConservation(f *testing.F) {
	f.Add([]byte{0, 1, 2, 3, 4, 5, 6, 7})
	f.Add([]byte{255, 255, 255, 255, 255, 255, 255, 255, 1})
	f.Add([]byte{})
	f.Fuzz(func(t *testing.T, data []byte) {
		if len(data) > 408 {
			return
		}
		balances := make([]tripBalance, 0, 2*((len(data)+7)/8))
		for start := 0; start < len(data); start += 8 {
			var buf [8]byte
			copy(buf[:], data[start:min(start+8, len(data))])
			v := int64(binary.LittleEndian.Uint64(buf[:]) % uint64(maxExpenseMinor+1))
			id := int64(len(balances) + 1)
			balances = append(balances, tripBalance{id, -v}, tripBalance{id + 1, v})
		}
		got, ok := netTripBalances(balances)
		if !ok {
			t.Fatal("valid zero sum rejected")
		}
		residual := make(map[int64]int64, len(balances))
		for _, b := range balances {
			residual[b.UserID] = b.AmountMinor
		}
		for _, tr := range got {
			if tr.AmountMinor <= 0 || residual[tr.FromUserID] >= 0 || residual[tr.ToUserID] <= 0 || tr.AmountMinor > -residual[tr.FromUserID] || tr.AmountMinor > residual[tr.ToUserID] {
				t.Fatal("invalid transfer direction or amount")
			}
			residual[tr.FromUserID] += tr.AmountMinor
			residual[tr.ToUserID] -= tr.AmountMinor
		}
		for _, v := range residual {
			if v != 0 {
				t.Fatal("nonzero residual")
			}
		}
		if len(got) > max(0, len(balances)-1) {
			t.Fatal("excess transfers")
		}
		reverse := slices.Clone(balances)
		slices.Reverse(reverse)
		again, ok := netTripBalances(reverse)
		if !ok || !reflect.DeepEqual(got, again) {
			t.Fatal("transfer ordering changed")
		}
		if len(balances) > 0 {
			balances[0].AmountMinor++
			if _, ok := netTripBalances(balances); ok {
				t.Fatal("nonzero sum accepted")
			}
		}
	})
}
