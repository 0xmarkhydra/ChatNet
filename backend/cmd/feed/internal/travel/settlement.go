package travel

import (
	"cmp"
	"math/big"
	"slices"
)

// TripBalance represents one participant's net balance in minor units.
type TripBalance struct {
	UserID      int64 `json:"userId"`
	AmountMinor int64 `json:"amountMinor"`
}

// TripTransfer is a proposed settlement between participants.
type TripTransfer struct {
	FromUserID  int64 `json:"fromUserId"`
	ToUserID    int64 `json:"toUserId"`
	AmountMinor int64 `json:"amountMinor"`
}

// NetTripBalances derives deterministic settlement transfers without mutating input.
func NetTripBalances(balances []TripBalance) ([]TripTransfer, bool) {
	var total, amount big.Int
	debtorsCount, creditorsCount := 0, 0
	for _, b := range balances {
		if b.AmountMinor < -MaxExpenseMinor || b.AmountMinor > MaxExpenseMinor {
			return nil, false
		}
		amount.SetInt64(b.AmountMinor)
		total.Add(&total, &amount)
		if b.AmountMinor < 0 {
			debtorsCount++
		} else if b.AmountMinor > 0 {
			creditorsCount++
		}
	}
	if total.Sign() != 0 {
		return nil, false
	}
	if debtorsCount == 0 {
		return []TripTransfer{}, true
	}
	// Allocate only after conservation is verified; the counts avoid slice growth.
	debtors := make([]TripBalance, 0, debtorsCount)
	creditors := make([]TripBalance, 0, creditorsCount)
	for _, b := range balances {
		if b.AmountMinor < 0 {
			b.AmountMinor = -b.AmountMinor
			debtors = append(debtors, b)
		} else if b.AmountMinor > 0 {
			creditors = append(creditors, b)
		}
	}
	// Largest amounts first; a user ID breaks ties deterministically.
	sortBalances := func(items []TripBalance) {
		slices.SortFunc(items, func(a, b TripBalance) int {
			if a.AmountMinor == b.AmountMinor {
				return cmp.Compare(a.UserID, b.UserID)
			}
			return cmp.Compare(b.AmountMinor, a.AmountMinor)
		})
	}
	sortBalances(debtors)
	sortBalances(creditors)
	transfers := make([]TripTransfer, 0, debtorsCount+creditorsCount-1)
	for i, j := 0, 0; i < len(debtors) && j < len(creditors); {
		amount := min(debtors[i].AmountMinor, creditors[j].AmountMinor)
		transfers = append(transfers, TripTransfer{debtors[i].UserID, creditors[j].UserID, amount})
		debtors[i].AmountMinor -= amount
		creditors[j].AmountMinor -= amount
		if debtors[i].AmountMinor == 0 {
			i++
		}
		if creditors[j].AmountMinor == 0 {
			j++
		}
	}
	return transfers, true
}
