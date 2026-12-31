package travel

import (
	"math/big"
	"sort"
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
	total := new(big.Int)
	debtors, creditors := []TripBalance{}, []TripBalance{}
	for _, b := range balances {
		if b.AmountMinor < -MaxExpenseMinor || b.AmountMinor > MaxExpenseMinor {
			return nil, false
		}
		total.Add(total, big.NewInt(b.AmountMinor))
		if b.AmountMinor < 0 {
			b.AmountMinor = -b.AmountMinor
			debtors = append(debtors, b)
		} else if b.AmountMinor > 0 {
			creditors = append(creditors, b)
		}
	}
	if total.Sign() != 0 {
		return nil, false
	}
	// Largest amounts first; a user ID breaks ties deterministically.
	sortBalances := func(items []TripBalance) {
		sort.Slice(items, func(i, j int) bool {
			if items[i].AmountMinor == items[j].AmountMinor {
				return items[i].UserID < items[j].UserID
			}
			return items[i].AmountMinor > items[j].AmountMinor
		})
	}
	sortBalances(debtors)
	sortBalances(creditors)
	transfers := []TripTransfer{}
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
