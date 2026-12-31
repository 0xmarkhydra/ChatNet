package searchx

import "testing"

func TestVietnameseFoldMappingAlignment(t *testing.T) {
	from, to := []rune(From), []rune(To)
	if len(from) != len(to) {
		t.Fatalf("mismatched accent map length: %d != %d", len(from), len(to))
	}
	m := make(map[rune]rune, len(from))
	for i, r := range from {
		if _, exists := m[r]; exists {
			t.Fatalf("duplicate accent mapping for %q", r)
		}
		m[r] = to[i]
	}
	for ascii, variants := range map[rune]string{
		'a': "àáảãạăằắẳẵặâầấẩẫậÀÁẢÃẠĂẰẮẲẴẶÂẦẤẨẪẬ",
		'e': "èéẻẽẹêềếểễệÈÉẺẼẸÊỀẾỂỄỆ",
		'i': "ìíỉĩịÌÍỈĨỊ",
		'o': "òóỏõọôồốổỗộơờớởỡợÒÓỎÕỌÔỒỐỔỖỘƠỜỚỞỠỢ",
		'u': "ùúủũụưừứửữựÙÚỦŨỤƯỪỨỬỮỰ",
		'y': "ỳýỷỹỵỲÝỶỸỴ",
		'd': "đĐ",
	} {
		for _, r := range variants {
			if got := m[r]; got != ascii {
				t.Errorf("accent %q folds to %q, want %q", r, got, ascii)
			}
		}
	}
	if got := FoldSQL("u.display_name"); got != "translate(lower(u.display_name), '"+From+"', '"+To+"')" {
		t.Fatal("unexpected SQL expression")
	}
}
