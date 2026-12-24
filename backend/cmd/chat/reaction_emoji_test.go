package main

import (
	"strings"
	"testing"
)

func TestValidChatReactionEmoji(t *testing.T) {
	tests := []struct {
		emoji string
		valid bool
	}{
		{"👍", true},
		{"❤️", true},
		{"🩷", true},
		{"🦄", true},
		{"✌️", true},
		{"👩🏽‍💻", true},
		{"🇻🇳", true},
		{"", false},
		{"hello", false},
		{"👍\xff", false},
		{"👍\xf0\x9f", false},
		{"👍\uFFFD", false},
		{"👍" + strings.Repeat("\ufe0f", 11), true},
		{"👍" + strings.Repeat("\ufe0f", 12), false},
		{strings.Repeat("👍", 16), false},
		{strings.Repeat("👍", 16) + "x", false},
		{"👍👍", false},
		{"👍\n", false},
		{"\u200d👍", false},
	}
	for _, test := range tests {
		if got := validChatReactionEmoji(test.emoji); got != test.valid {
			t.Errorf("validChatReactionEmoji(%q) = %v, want %v", test.emoji, got, test.valid)
		}
	}
}
