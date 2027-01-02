package travel

import (
	"fmt"
	"math/rand"
	"strings"
	"testing"
	"unicode"
	"unicode/utf8"
)

func travelTextOracle(s string, limit int, note bool) bool {
	n, nonSpace := 0, false
	for len(s) > 0 {
		r, size := utf8.DecodeRuneInString(s)
		if r == utf8.RuneError && size == 1 {
			return false
		}
		s = s[size:]
		n++
		if n > limit {
			return false
		}
		// Unicode general category Cc consists of C0, DEL and C1.
		if (r < 32 || r >= 127 && r <= 159) && !(note && (r == '\n' || r == '\r' || r == '\t')) {
			return false
		}
		if !unicode.IsSpace(r) {
			nonSpace = true
		}
	}
	return n > 0 && (!note || nonSpace)
}

func TestValidTextRangeMatchesPreviousRules(t *testing.T) {
	rng := rand.New(rand.NewSource(781))
	samples := []string{"", " ", "abc", "\u0111a", "\u0301", "\uFFFD", "\xff", "a\tb", "\n", "\u00a0", "\u0085", "\u200b", "\U0001F600"}
	limits := [][2]int{{0, 120}, {1, 120}, {1, 180}, {0, 0}, {-1, 1}, {3, 2}}
	for i := 0; i < 1600; i++ {
		parts := make([]string, rng.Intn(200))
		for j := range parts {
			parts[j] = samples[rng.Intn(len(samples))]
		}
		value := strings.Join(parts, "")
		for _, limit := range limits {
			min, max := limit[0], limit[1]
			want := utf8.ValidString(value) && utf8.RuneCountInString(value) >= min && utf8.RuneCountInString(value) <= max && strings.IndexFunc(value, unicode.IsControl) < 0
			if got := ValidTextRange(value, min, max); got != want {
				t.Fatalf("fixture %d, limit %v: got %v want %v", i, limit, got, want)
			}
			if got, want := ValidText(value, max), travelTextOracle(value, max, false); got != want {
				t.Fatalf("fixture %d, text max %d: got %v want %v", i, max, got, want)
			}
		}
	}
}

func TestValidNoteMixedUnicodeParity(t *testing.T) {
	rng := rand.New(rand.NewSource(6527))
	samples := []string{"", " ", "abc", "\u0111a", "\u0301", "\uFFFD", "\xff", "a\tb", "\n\r\t", "\u00a0", "\u0085", "\u200b", "\U0001F600"}
	for i := 0; i < 4000; i++ {
		parts := make([]string, rng.Intn(100))
		for j := range parts {
			parts[j] = samples[rng.Intn(len(samples))]
		}
		value := strings.Join(parts, "")
		if got, want := ValidNote(value), travelTextOracle(value, 2000, true); got != want {
			t.Fatalf("fixture %d: valid=%v want %v", i, got, want)
		}
	}
	for _, n := range []int{1999, 2000, 2001} {
		for _, value := range []string{strings.Repeat("a", n), strings.Repeat("\u1ec5", n), strings.Repeat(" ", n), strings.Repeat("\U0001F600", n)} {
			if got, want := ValidNote(value), travelTextOracle(value, 2000, true); got != want {
				t.Fatalf("boundary %d: valid=%v want %v", n, got, want)
			}
		}
	}
}

func FuzzTravelTextAndNoteValidation(f *testing.F) {
	for _, v := range []string{"", " ", "Đà Lạt", "a\u0301", "🌏", "\uFFFD", "\xff", "a\x00b", "a\x7fb", "a\u0085b", "\n\r\t", "line\nline", "\u200b", strings.Repeat("🌏", 2000), strings.Repeat("🌏", 2001)} {
		f.Add(v, uint16(120))
	}
	for _, n := range []int{119, 120, 121, 159, 160, 161, 1999, 2000, 2001} {
		f.Add(strings.Repeat("ắ", n), uint16(n))
	}
	f.Fuzz(func(t *testing.T, s string, max uint16) {
		if len(s) > 16384 {
			return
		}
		limit := int(max % 2002)
		if got, want := ValidText(s, limit), travelTextOracle(s, limit, false); got != want {
			t.Fatalf("text validation=%v want %v (limit %d)", got, want, limit)
		}
		if got, want := ValidNote(s), travelTextOracle(s, 2000, true); got != want {
			t.Fatalf("note validation=%v want %v", got, want)
		}
	})
}

// Calendar oracle uses Gregorian month lengths, not time.Parse.
func travelDateOracle(y, m, d int) bool {
	if y < 1900 || y > 2100 || m < 1 || m > 12 || d < 1 {
		return false
	}
	days := [12]int{31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
	if y%4 == 0 && (y%100 != 0 || y%400 == 0) {
		days[1] = 29
	}
	return d <= days[m-1]
}

func FuzzTravelTripCalendar(f *testing.F) {
	for _, v := range [][6]int{{1900, 2, 29, 1900, 3, 1}, {2000, 2, 29, 2000, 3, 1}, {2100, 2, 29, 2100, 3, 1}, {1899, 12, 31, 1900, 1, 1}, {2100, 12, 31, 2101, 1, 1}, {2026, 12, 31, 2026, 12, 30}, {2026, 1, 1, 2026, 1, 1}, {2026, 4, 31, 2026, 5, 1}, {2026, 0, 1, 2026, 1, 1}} {
		for _, flags := range []uint8{0, 1, 2, 3} {
			f.Add(uint16(v[0]), uint8(v[1]), uint8(v[2]), uint16(v[3]), uint8(v[4]), uint8(v[5]), flags)
		}
	}
	f.Fuzz(func(t *testing.T, ya uint16, ma, da uint8, yb uint16, mb, db, flags uint8) {
		// Most generated years live near the supported interval.
		a, b := int(ya%240)+1880, int(yb%240)+1880
		if flags&4 == 0 {
			a, b = int(ya), int(yb)
		}
		m, d, n, e := int(ma%15), int(da%34), int(mb%15), int(db%34)
		current, companion := flags&1 != 0, flags&2 != 0
		start, end := fmt.Sprintf("%04d-%02d-%02d", a, m, d), fmt.Sprintf("%04d-%02d-%02d", b, n, e)
		want := travelDateOracle(a, m, d) && travelDateOracle(b, n, e) && (a*10000+m*100+d <= b*10000+n*100+e) && (!companion || current)
		if got := ValidTrip("Trip", "Đà Lạt", start, end, current, companion); got != want {
			t.Fatalf("trip %s to %s current=%v companion=%v valid=%v want=%v", start, end, current, companion, got, want)
		}
		start += "x"
		if ValidTrip("Trip", "Đà Lạt", start, end, current, companion) {
			t.Fatal("accepted trailing date suffix")
		}
	})
}

func TestTravelValidationBoundaryContract(t *testing.T) {
	for _, tc := range []struct {
		name, value string
		max         int
		text, note  bool
	}{
		{"blank", "", 120, false, false},
		{"spaces", " ", 120, true, false},
		{"tab only", "\t", 120, false, false},
		{"multiline note", "a\r\nb\t", 120, false, true},
		{"literal replacement rune", "\uFFFD", 1, true, true},
		{"invalid UTF-8", "\xff", 120, false, false},
		{"C1 control", "a\u0085", 120, false, false},
		{"combining rune at limit", "a\u0301", 2, true, true},
		{"combining rune over limit", "a\u0301", 1, false, true},
		{"note 2000", strings.Repeat("旅", 2000), 2000, true, true},
		{"note 2001", strings.Repeat("旅", 2001), 2001, true, false},
		{"nonpositive limit", "a", -1, false, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := ValidText(tc.value, tc.max); got != tc.text {
				t.Errorf("text got %v, want %v", got, tc.text)
			}
			if got := ValidNote(tc.value); got != tc.note {
				t.Errorf("note got %v, want %v", got, tc.note)
			}
		})
	}
	for _, tc := range []struct {
		title, destination, start, end string
		current, companion, want       bool
	}{
		{strings.Repeat("旅", 120), strings.Repeat("旅", 160), "1900-01-01", "2100-12-31", true, true, true},
		{strings.Repeat("旅", 121), "place", "2027-01-01", "2027-01-01", true, true, false},
		{"trip", strings.Repeat("旅", 161), "2027-01-01", "2027-01-01", true, true, false},
		{"trip", "place", "2027-01-02", "2027-01-01", false, false, false},
		{"trip", "place", "2027-01-01", "2027-01-01", false, true, false},
	} {
		if got := ValidTrip(tc.title, tc.destination, tc.start, tc.end, tc.current, tc.companion); got != tc.want {
			t.Fatalf("trip validity got %v want %v", got, tc.want)
		}
	}
}
