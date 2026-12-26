package main

import (
	"fmt"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode"
	"unicode/utf8"

	"github.com/google/uuid"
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
		if got, want := validTravelText(s, limit), travelTextOracle(s, limit, false); got != want {
			t.Fatalf("text validation=%v want %v (limit %d)", got, want, limit)
		}
		if got, want := validTravelNote(s), travelTextOracle(s, 2000, true); got != want {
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
		trip := travelTrip{Title: "Trip", Destination: "Đà Lạt", StartDate: fmt.Sprintf("%04d-%02d-%02d", a, m, d), EndDate: fmt.Sprintf("%04d-%02d-%02d", b, n, e), Current: current, LookingForCompanion: companion}
		want := travelDateOracle(a, m, d) && travelDateOracle(b, n, e) && (a*10000+m*100+d <= b*10000+n*100+e) && (!companion || current)
		if got := validTravelTrip(trip); got != want {
			t.Fatalf("trip %+v valid=%v want=%v", trip, got, want)
		}
		trip.StartDate += "x"
		if validTravelTrip(trip) {
			t.Fatal("accepted trailing date suffix")
		}
	})
}

func travelLimitOracle(raw string) (int, bool) {
	if raw == "" {
		return 20, true
	}
	if strings.HasPrefix(raw, "+") {
		raw = raw[1:]
	}
	if raw == "" {
		return 0, false
	}
	n := 0
	for _, r := range raw {
		if r < '0' || r > '9' {
			return 0, false
		}
		n = n*10 + int(r-'0')
		if n > 100 {
			return 0, false
		}
	}
	return n, n >= 1
}

func FuzzTravelNotePageAndResource(f *testing.F) {
	const id = "aabbccdd-1234-4567-89ab-0123456789ab"
	for _, limit := range []string{"", "0", "1", "100", "101", "+01", "-1", " 1", "01", "999999999999999999999", "０", "1e2"} {
		for _, mode := range []uint8{0, 1, 2, 3, 4, 5, 6, 7} {
			f.Add(limit, id, int64(1700000000), uint32(123456789), int8(7), mode)
		}
	}
	f.Fuzz(func(t *testing.T, limit, rawID string, seconds int64, nanos uint32, zone int8, mode uint8) {
		if len(limit) > 512 || len(rawID) > 128 {
			return
		}
		key, err := uuid.Parse(rawID)
		if err != nil {
			key = uuid.MustParse(id)
		}
		instant := time.Unix(seconds%4000000000, int64(nanos%1000000000)).UTC().In(time.FixedZone("", int(zone%15)*3600))
		idText := key.String()
		switch mode % 8 {
		case 1:
			idText = strings.ToUpper(idText)
		case 2:
			idText = strings.ReplaceAll(idText, "-", "")
		case 3:
			idText = "urn:uuid:" + idText
		case 4:
			idText = "{" + idText + "}"
		case 5:
			idText += "x"
		case 6:
			idText = uuid.Nil.String()
		case 7:
			idText = ""
		}
		wantID := mode%8 < 5 && key != uuid.Nil
		w := httptest.NewRecorder()
		value, ok := travelResourceID(w, idText)
		if ok != wantID || (ok && value != key.String()) || (!ok && (w.Code != 400 || value != "")) {
			t.Fatalf("resource parser %q: %q %v HTTP%d", idText, value, ok, w.Code)
		}
		after := instant.Format(time.RFC3339Nano) + "/" + idText
		if mode&16 != 0 {
			after = ""
		}
		if mode&32 != 0 {
			after = "invalid/" + idText
		}
		parsed, gotID, cursorOK := travelNoteCursor(after)
		wantCursor := wantID && mode&16 == 0 && mode&32 == 0
		if cursorOK != wantCursor || (cursorOK && (!parsed.Equal(instant) || gotID != key)) {
			t.Fatalf("cursor %q got valid %v want %v", after, cursorOK, wantCursor)
		}
		query := url.Values{"limit": {limit}, "after": {after}}
		r := httptest.NewRequest("GET", "/?"+query.Encode(), nil)
		w = httptest.NewRecorder()
		n, at, cursor, ok := travelPageParams(w, r)
		wantLimit, validLimit := travelLimitOracle(limit)
		// Atoi rejects pathological overflow even with leading zeroes only
		// if their numeric value overflows; compare the independent bounded oracle.
		wantOK := validLimit && (after == "" || wantCursor)
		if ok != wantOK || !ok && (w.Code != 400 || n != 0 || at != nil || cursor != nil) {
			t.Fatalf("page limit=%s cursor=%q valid=%v want=%v", strconv.Quote(limit), after, ok, wantOK)
		}
		if ok {
			if n != wantLimit {
				t.Fatalf("limit=%d want=%d", n, wantLimit)
			}
			if after == "" {
				if at != nil || cursor != nil {
					t.Fatal("unexpected cursor")
				}
			} else if at == nil || cursor == nil || !at.Equal(instant) || *cursor != key.String() {
				t.Fatal("cursor roundtrip failed")
			}
		}
	})
}
