package contacts

import (
	"strings"
	"testing"
)

func TestNormalizeMetadataContract(t *testing.T) {
	nickname := strings.Repeat("ễ", 60)
	note := strings.Repeat("🧳", 1500)
	cases := []struct {
		name, nickname, note, wantNickname, wantNote string
		valid                                        bool
	}{
		{"empty", "", "", "", "", true},
		{"trim Unicode", "  Bạn thân  ", "  Đi du lịch 🌿  ", "Bạn thân", "Đi du lịch 🌿", true},
		{"exact rune limits", nickname, note, nickname, note, true},
		{"trim before checking limits", " " + nickname + " ", "\n" + note + "\t", nickname, note, true},
		{"nickname one above", nickname + "ễ", "note", nickname + "ễ", "note", false},
		{"note one above", "nickname", note + "🧳", "nickname", note + "🧳", false},
		{"nickname boundary with combined runes", strings.Repeat("e\u0301", 30), "", strings.Repeat("e\u0301", 30), "", true},
		{"combined runes above", strings.Repeat("e\u0301", 31), "", strings.Repeat("e\u0301", 31), "", false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			nick, note, ok := NormalizeMetadata(tc.nickname, tc.note)
			if nick != tc.wantNickname || note != tc.wantNote || ok != tc.valid {
				t.Fatalf("normalization mismatch: valid=%v, want %v", ok, tc.valid)
			}
		})
	}
}
