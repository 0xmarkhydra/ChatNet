// Package travel contains pure business rules for Feed's travel domain.
package travel

import (
	"math/bits"
	"sort"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// MaxExpenseMinor is the existing exact integer amount limit shared with clients.
const MaxExpenseMinor int64 = 9007199254740991

// ExpenseShareInput is a participant's requested amount or weight.
type ExpenseShareInput struct {
	UserID      int64  `json:"userId"`
	AmountMinor *int64 `json:"amountMinor,omitempty"`
	Parts       *int64 `json:"parts,omitempty"`
}

// ExpenseInput is the input snapshot for expense validation and allocation.
type ExpenseInput struct {
	ID           string              `json:"id,omitempty"`
	Name         string              `json:"name"`
	AmountMinor  int64               `json:"amountMinor"`
	Currency     string              `json:"currency"`
	PaidBy       int64               `json:"paidBy"`
	Day          string              `json:"day"`
	SplitMethod  string              `json:"splitMethod"`
	Participants []ExpenseShareInput `json:"participants"`
	Version      int64               `json:"version,omitempty"`
}

// ExpenseShare is a participant's calculated allocation.
type ExpenseShare struct {
	UserID      int64  `json:"userId"`
	AmountMinor int64  `json:"amountMinor"`
	Parts       *int64 `json:"parts,omitempty"`
}

// NormalizeExpenseCurrency canonicalizes a three-letter currency code.
func NormalizeExpenseCurrency(raw string) (string, bool) {
	v := strings.ToUpper(strings.TrimSpace(raw))
	if len(v) != 3 {
		return "", false
	}
	for _, r := range v {
		if r < 'A' || r > 'Z' {
			return "", false
		}
	}
	return v, true
}

// NormalizeExpense validates and normalizes input in place, sorting participants by ID.
// On success, allocations conserve the original amount exactly.
func NormalizeExpense(input *ExpenseInput) ([]ExpenseShare, bool) {
	input.Name = strings.TrimSpace(input.Name)
	var currencyOK bool
	input.Currency, currencyOK = NormalizeExpenseCurrency(input.Currency)
	day, err := time.Parse("2006-01-02", input.Day)
	if err != nil || day.Year() < 1900 || day.Year() > 2100 || !currencyOK || input.PaidBy <= 0 || input.AmountMinor <= 0 || input.AmountMinor > MaxExpenseMinor ||
		!utf8.ValidString(input.Name) || utf8.RuneCountInString(input.Name) < 1 || utf8.RuneCountInString(input.Name) > 120 || strings.IndexFunc(input.Name, unicode.IsControl) >= 0 ||
		len(input.Participants) < 1 || len(input.Participants) > 51 {
		return nil, false
	}
	sort.Slice(input.Participants, func(i, j int) bool { return input.Participants[i].UserID < input.Participants[j].UserID })
	shares := make([]ExpenseShare, len(input.Participants))
	var total int64
	for i, p := range input.Participants {
		if p.UserID <= 0 || i > 0 && p.UserID == input.Participants[i-1].UserID {
			return nil, false
		}
		shares[i].UserID = p.UserID
		switch input.SplitMethod {
		case "equal":
			if p.AmountMinor != nil || p.Parts != nil {
				return nil, false
			}
			total++
		case "amount":
			if p.AmountMinor == nil || p.Parts != nil || *p.AmountMinor < 0 || *p.AmountMinor > input.AmountMinor-total {
				return nil, false
			}
			shares[i].AmountMinor = *p.AmountMinor
			total += *p.AmountMinor
		case "parts":
			if p.Parts == nil || p.AmountMinor != nil || *p.Parts <= 0 || *p.Parts > MaxExpenseMinor-total {
				return nil, false
			}
			total += *p.Parts
			shares[i].Parts = p.Parts
		default:
			return nil, false
		}
	}
	if input.SplitMethod == "amount" {
		return shares, total == input.AmountMinor
	}
	var assigned int64
	for i := range shares {
		weight := int64(1)
		if shares[i].Parts != nil {
			weight = *shares[i].Parts
		}
		// The validated amount and weight are positive, and weight <= total.
		// The exact quotient is <= AmountMinor, so Div64 cannot overflow.
		hi, lo := bits.Mul64(uint64(input.AmountMinor), uint64(weight))
		quotient, _ := bits.Div64(hi, lo, uint64(total))
		shares[i].AmountMinor = int64(quotient)
		assigned += shares[i].AmountMinor
	}
	for i := int64(0); i < input.AmountMinor-assigned; i++ {
		shares[i].AmountMinor++
	}
	return shares, true
}
