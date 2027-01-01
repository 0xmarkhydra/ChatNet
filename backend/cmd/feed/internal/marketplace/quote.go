// Package marketplace contains pure business rules for Feed's marketplace.
package marketplace

import (
	"errors"
	"math"
)

// QuoteLine holds a cart line's current product snapshot and quantity.
type QuoteLine struct {
	ID       int64
	Title    string
	Price    int64
	Unit     string
	Stock    int
	Quantity int
}

// Quote calculates an exact integer total without mutating its input.
func Quote(lines []QuoteLine) (int64, string, error) {
	if len(lines) == 0 {
		return 0, "", errors.New("empty cart")
	}
	var total int64
	unit := lines[0].Unit
	for _, l := range lines {
		if l.Price <= 0 || l.Quantity < 1 || l.Quantity > 99 || l.Quantity > l.Stock || l.Unit != unit {
			return 0, "", errors.New("unavailable items")
		}
		if l.Price > math.MaxInt64/int64(l.Quantity) {
			return 0, "", errors.New("overflow")
		}
		lineTotal := l.Price * int64(l.Quantity)
		if total > math.MaxInt64-lineTotal {
			return 0, "", errors.New("overflow")
		}
		total += lineTotal
	}
	return total, unit, nil
}
