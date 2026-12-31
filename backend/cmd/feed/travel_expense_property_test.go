package main

import (
	"bytes"
	"encoding/binary"
	"fmt"
	"math/big"
	"reflect"
	"slices"
	"testing"

	traveldomain "chatnet/cmd/feed/internal/travel"
)

func FuzzExpenseSplitConservation(f *testing.F) {
	f.Add(uint64(1), []byte{0, 1, 2}, true)
	f.Add(uint64(traveldomain.MaxExpenseMinor-1), []byte{255, 255, 255, 255, 255, 255, 255, 255}, true)
	f.Add(uint64(100), []byte{0, 0, 0}, false)
	// Keep the maximum member count and both extremes in the normal test corpus.
	f.Add(uint64(0), make([]byte, 408), false)
	f.Add(uint64(traveldomain.MaxExpenseMinor-1), make([]byte, 408), false)
	f.Add(uint64(0), bytes.Repeat([]byte{255}, 408), true)
	f.Add(uint64(traveldomain.MaxExpenseMinor-1), bytes.Repeat([]byte{255}, 408), true)
	f.Fuzz(func(t *testing.T, amountRaw uint64, data []byte, weighted bool) {
		if len(data) > 408 {
			return
		}
		n := min(51, 1+(len(data)+7)/8)
		amount := int64(amountRaw%uint64(traveldomain.MaxExpenseMinor)) + 1
		parts := make([]traveldomain.ExpenseShareInput, n)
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
				remaining := traveldomain.MaxExpenseMinor - total - int64(n-i-1)
				weights[i] = int64(binary.LittleEndian.Uint64(buf[:])%uint64(remaining)) + 1
				parts[i].Parts = &weights[i]
			}
			total += weights[i]
		}
		method := "equal"
		if weighted {
			method = "parts"
		}
		input := traveldomain.ExpenseInput{Name: " fixture ", Currency: " vnd ", Day: "2026-12-25", AmountMinor: amount, PaidBy: 1, SplitMethod: method, Participants: slices.Clone(parts)}
		got, ok := traveldomain.NormalizeExpense(&input)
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
		again, ok := traveldomain.NormalizeExpense(&input)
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
		balances := make([]traveldomain.TripBalance, 0, 2*((len(data)+7)/8))
		for start := 0; start < len(data); start += 8 {
			var buf [8]byte
			copy(buf[:], data[start:min(start+8, len(data))])
			v := int64(binary.LittleEndian.Uint64(buf[:]) % uint64(traveldomain.MaxExpenseMinor+1))
			id := int64(len(balances) + 1)
			balances = append(balances, traveldomain.TripBalance{UserID: id, AmountMinor: -v}, traveldomain.TripBalance{UserID: id + 1, AmountMinor: v})
		}
		got, ok := traveldomain.NetTripBalances(balances)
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
		again, ok := traveldomain.NetTripBalances(reverse)
		if !ok || !reflect.DeepEqual(got, again) {
			t.Fatal("transfer ordering changed")
		}
		if len(balances) > 0 {
			balances[0].AmountMinor++
			if _, ok := traveldomain.NetTripBalances(balances); ok {
				t.Fatal("nonzero sum accepted")
			}
		}
	})
}

func TestExpenseExactAmountBoundaries(t *testing.T) {
	for _, n := range []int{1, 2, 50, 51} {
		t.Run(fmt.Sprint(n, "_participants"), func(t *testing.T) {
			parts := make([]traveldomain.ExpenseShareInput, n)
			want := make([]int64, n)
			want[0] = traveldomain.MaxExpenseMinor - int64(n-1)
			for i := 1; i < n; i++ {
				want[i] = 1
			}
			// An explicit zero is a valid share, unlike an omitted amount.
			if n > 1 {
				want[0]++
				want[n-1] = 0
			}
			for i := range parts {
				parts[n-1-i] = traveldomain.ExpenseShareInput{UserID: int64(i + 1), AmountMinor: &want[i]}
			}
			input := traveldomain.ExpenseInput{Name: " trip ", Currency: " vnd ", Day: "2026-12-25", AmountMinor: traveldomain.MaxExpenseMinor, PaidBy: 1, SplitMethod: "amount", Participants: parts}
			got, ok := traveldomain.NormalizeExpense(&input)
			if !ok || len(got) != n || input.Currency != "VND" || input.Name != "trip" {
				t.Fatal("valid exact split rejected")
			}
			var total int64
			for i, share := range got {
				if share.UserID != int64(i+1) || share.AmountMinor != want[i] || share.Parts != nil {
					t.Fatalf("share %d mismatch: %+v", i, share)
				}
				total += share.AmountMinor
			}
			if total != traveldomain.MaxExpenseMinor {
				t.Fatal("exact split lost money")
			}
			slices.Reverse(input.Participants)
			again, ok := traveldomain.NormalizeExpense(&input)
			if !ok || !reflect.DeepEqual(got, again) {
				t.Fatal("exact split changed when reordered")
			}
		})
	}
}
