package profile

import (
	"strings"
	"testing"
)

func TestNoteValidationContract(t *testing.T) {
	cases := []struct {
		name, content, visibility string
		valid                     bool
	}{
		{"public", "hello", "public", true},
		{"friends", "Đi du lịch", "friends", true},
		{"private", "ghi chú", "private", true},
		{"exact Unicode rune limit", strings.Repeat("🧳", 60), "private", true},
		{"above rune limit", strings.Repeat("🧳", 61), "private", false},
		{"newline allowed", "hello\nworld", "friends", true},
		{"tab rejected", "hello\tworld", "friends", false},
		{"carriage return rejected", "hello\rworld", "friends", false},
		{"empty content", "", "public", false},
		{"missing visibility", "hello", "", false},
		{"unsupported visibility", "hello", "Public", false},
		{"invalid UTF-8", string([]byte{0xff}), "private", false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := ValidNote(tc.content, tc.visibility); got != tc.valid {
				t.Fatalf("valid=%v, want %v", got, tc.valid)
			}
		})
	}
}
