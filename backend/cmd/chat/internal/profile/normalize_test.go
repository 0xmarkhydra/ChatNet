package profile

import (
	"strings"
	"testing"
)

func TestProfileNormalizationContract(t *testing.T) {
	cases := []struct {
		name            string
		normalize       func() (string, error)
		want, wantError string
	}{
		{"username trim and case", func() (string, error) { return NormalizeUsername("  Example-123  ") }, "example-123", ""},
		{"username maximum", func() (string, error) { return NormalizeUsername(strings.Repeat("A", 32)) }, strings.Repeat("a", 32), ""},
		{"username exceeds maximum", func() (string, error) { return NormalizeUsername(strings.Repeat("a", 33)) }, "", "username phải có từ 3 đến 32 ký tự"},
		{"display name rune limit", func() (string, error) { return NormalizeDisplayName(strings.Repeat("ễ", 100)) }, strings.Repeat("ễ", 100), ""},
		{"display name exceeds rune limit", func() (string, error) { return NormalizeDisplayName(strings.Repeat("ễ", 101)) }, "", "tên hiển thị phải có từ 1 đến 100 ký tự"},
		{"optional blank field", func() (string, error) { return NormalizeShortText("  ", 10, "thành phố") }, "", ""},
		{"short field invalid length", func() (string, error) { return NormalizeShortText("Hà Nội", 5, "thành phố") }, "", "thành phố không hợp lệ hoặc quá dài"},
		{"short field control rejected", func() (string, error) { return NormalizeShortText("A\x00B", 10, "tiểu sử") }, "", "tiểu sử chứa ký tự không hợp lệ"},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got, err := tc.normalize()
			if got != tc.want {
				t.Fatalf("got %q, want %q", got, tc.want)
			}
			if tc.wantError == "" && err != nil || tc.wantError != "" && (err == nil || err.Error() != tc.wantError) {
				t.Fatalf("error=%v, want %q", err, tc.wantError)
			}
		})
	}
}
