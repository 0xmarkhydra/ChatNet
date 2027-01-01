package marketplace

import (
	"strings"
	"testing"
)

func TestOrderTransitionMatrix(t *testing.T) {
	states := []string{OrderPending, OrderConfirmed, OrderShipping, OrderReceived, OrderCancelled, "unknown"}
	allowed := map[[2]string]bool{
		{OrderPending, OrderConfirmed}:   true,
		{OrderPending, OrderCancelled}:   true,
		{OrderConfirmed, OrderShipping}:  true,
		{OrderConfirmed, OrderCancelled}: true,
		{OrderShipping, OrderReceived}:   true,
	}
	for _, from := range states {
		for _, to := range states {
			if got := ValidOrderTransition(from, to); got != allowed[[2]string{from, to}] {
				t.Errorf("%s -> %s: got %v", from, to, got)
			}
		}
	}
}

func TestNormalizeOrderAction(t *testing.T) {
	for _, tc := range []struct {
		name, status, raw, want string
		valid                   bool
	}{
		{"pending", OrderPending, "", "", false},
		{"unknown", "paid", "", "", false},
		{"confirm", OrderConfirmed, "", "", true},
		{"cancel spaces", OrderCancelled, " \t ", "", true},
		{"receive no tracking", OrderReceived, "", "", true},
		{"nonshipping tracking", OrderConfirmed, "track", "track", false},
		{"shipping empty", OrderShipping, " ", "", false},
		{"shipping trims", OrderShipping, "  track-01 ", "track-01", true},
		{"shipping control", OrderShipping, "track\t01", "track\t01", false},
		{"shipping newline", OrderShipping, "track\n01", "track\n01", false},
		{"unicode 120", OrderShipping, strings.Repeat("đ", 120), strings.Repeat("đ", 120), true},
		{"unicode 121", OrderShipping, strings.Repeat("đ", 121), strings.Repeat("đ", 121), false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, ok := NormalizeOrderAction(tc.status, tc.raw)
			if got != tc.want || ok != tc.valid {
				t.Fatalf("got (%q,%v), want (%q,%v)", got, ok, tc.want, tc.valid)
			}
		})
	}
}
