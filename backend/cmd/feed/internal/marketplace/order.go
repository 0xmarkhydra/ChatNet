package marketplace

import (
	"strings"
	"unicode"
	"unicode/utf8"
)

const (
	OrderPending   = "pending_confirmation"
	OrderConfirmed = "confirmed"
	OrderShipping  = "shipping"
	OrderReceived  = "received"
	OrderCancelled = "cancelled"
)

// ValidOrderAction excludes the initial state and non-marketplace actions.
func ValidOrderAction(status string) bool {
	switch status {
	case OrderConfirmed, OrderShipping, OrderReceived, OrderCancelled:
		return true
	}
	return false
}

// NormalizeOrderAction validates the existing wire status and tracking-code
// rules. The caller retains authorization, replay and transaction handling.
func NormalizeOrderAction(status, rawTracking string) (string, bool) {
	tracking := strings.TrimSpace(rawTracking)
	return tracking, ValidOrderAction(status) &&
		utf8.RuneCountInString(tracking) <= 120 &&
		strings.IndexFunc(tracking, unicode.IsControl) < 0 &&
		(status == OrderShipping) == (tracking != "")
}

// ValidOrderTransition covers new transitions only, not idempotent replays.
func ValidOrderTransition(from, to string) bool {
	return (from == OrderPending && (to == OrderConfirmed || to == OrderCancelled)) ||
		(from == OrderConfirmed && (to == OrderShipping || to == OrderCancelled)) ||
		(from == OrderShipping && to == OrderReceived)
}
