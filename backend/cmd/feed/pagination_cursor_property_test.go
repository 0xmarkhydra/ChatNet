package main

import (
	"encoding/base64"
	"fmt"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
)

const cursorFixtureID = "01234567-89ab-cdef-8123-456789abcdef"

var cursorFixtureNow = time.Date(2026, 12, 25, 12, 0, 0, 0, time.UTC)

func cursorRaw(date, id, owner string) string {
	return base64.RawURLEncoding.EncodeToString([]byte(date + "|" + id + "|" + owner))
}

// Independent Gregorian date oracle, not the production time.Parse/Format check.
func cursorCalendarDate(s string) bool {
	if s == "-infinity" {
		return true
	}
	if len(s) != 10 || s[4] != '-' || s[7] != '-' {
		return false
	}
	for i := range s {
		if i != 4 && i != 7 && (s[i] < '0' || s[i] > '9') {
			return false
		}
	}
	y, _ := strconv.Atoi(s[:4])
	m, _ := strconv.Atoi(s[5:7])
	d, _ := strconv.Atoi(s[8:])
	if y < 1 || m < 1 || m > 12 || d < 1 {
		return false
	}
	days := [12]int{31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31}
	if y%4 == 0 && (y%100 != 0 || y%400 == 0) {
		days[1] = 29
	}
	return d <= days[m-1]
}
func referenceTripCursor(raw string) (myTripCursor, bool) {
	data, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil {
		return myTripCursor{}, false
	}
	fields := strings.Split(string(data), "|")
	if len(fields) != 3 || !cursorCalendarDate(fields[0]) {
		return myTripCursor{}, false
	}
	id, err := uuid.Parse(fields[1])
	owner, e := strconv.ParseInt(fields[2], 10, 64)
	if err != nil || id == uuid.Nil || e != nil || owner < 1 {
		return myTripCursor{}, false
	}
	return myTripCursor{fields[0], id.String(), owner}, true
}
func referenceRankedCursor(raw string) (rankedFeedCursor, string) {
	if raw == "" {
		return rankedFeedCursor{at: cursorFixtureNow}, ""
	}
	fields := strings.Split(raw, ":")
	if len(fields) != 3 {
		return rankedFeedCursor{}, "invalid ranked feed cursor"
	}
	ms, e := strconv.ParseInt(fields[0], 10, 64)
	priority, e2 := strconv.ParseInt(fields[1], 10, 64)
	id, e3 := strconv.ParseInt(fields[2], 10, 64)
	if e != nil || e2 != nil || e3 != nil || priority < 0 || priority > 1 || id < 1 || ms < cursorFixtureNow.UnixMilli()-7*24*60*60*1000 || ms > cursorFixtureNow.UnixMilli() {
		return rankedFeedCursor{}, "invalid or expired ranked feed cursor"
	}
	return rankedFeedCursor{at: time.UnixMilli(ms).UTC(), priority: int(priority), id: id}, ""
}

func assertTripCursorParity(t testing.TB, raw string) {
	t.Helper()
	got, ok := parseMyTripCursor(raw)
	want, wantOK := referenceTripCursor(raw)
	if ok != wantOK || got != want {
		t.Fatalf("trip cursor mismatch got=%+v/%t want=%+v/%t", got, ok, want, wantOK)
	}
	if ok {
		round, valid := parseMyTripCursor(got.encode())
		if !valid || round != got {
			t.Fatal("trip cursor round-trip mismatch")
		}
	}
}
func assertRankedCursorParity(t testing.TB, raw string) {
	t.Helper()
	got, err := parseRankedFeedCursor(raw, cursorFixtureNow)
	want, wantErr := referenceRankedCursor(raw)
	message := ""
	if err != nil {
		message = err.Error()
	}
	if message != wantErr || got != want {
		t.Fatalf("ranked cursor mismatch got=%+v/%q want=%+v/%q", got, message, want, wantErr)
	}
	if err == nil && raw != "" {
		round, e := parseRankedFeedCursor(got.encode(), cursorFixtureNow)
		if e != nil || round != got {
			t.Fatal("ranked cursor round-trip mismatch")
		}
	}
}

func TestPaginationCursorGrammar(t *testing.T) {
	for _, date := range []string{"-infinity", "0000-01-01", "0000-02-29", "0001-01-01", "1900-02-29", "2000-02-29", "2024-02-29", "2025-02-29", "2026-12-25", "9999-12-31", "10000-01-01", "2026-00-01", "2026-01-00", "2026-04-31", "2026-1-01", "2026-01-1", "2026-01-01\x00", " 2026-01-01", "2026-01-01\n", "infinity"} {
		for _, id := range []string{cursorFixtureID, strings.ToUpper(cursorFixtureID), strings.ReplaceAll(cursorFixtureID, "-", ""), "{" + cursorFixtureID + "}", "urn:uuid:" + cursorFixtureID, uuid.Nil.String(), "bad", ""} {
			for _, owner := range []string{"1", "+1", "0001", "9223372036854775807", "9223372036854775808", "0", "-1", "", " 1", "1\n", "1|2"} {
				assertTripCursorParity(t, cursorRaw(date, id, owner))
			}
		}
	}
	for _, raw := range []string{"", "?", "%%%%", "====", cursorRaw("2026-12-25", cursorFixtureID, "1") + "\r\n", cursorRaw("2026-12-25", cursorFixtureID, "1") + "=", base64.RawURLEncoding.EncodeToString([]byte(strings.Repeat("|", 100000)))} {
		assertTripCursorParity(t, raw)
	}
	for _, ms := range []int64{cursorFixtureNow.UnixMilli() - 7*24*60*60*1000 - 1, cursorFixtureNow.UnixMilli() - 7*24*60*60*1000, cursorFixtureNow.UnixMilli() - 1, cursorFixtureNow.UnixMilli(), cursorFixtureNow.UnixMilli() + 1, -1, 0, 9223372036854775807, -9223372036854775808} {
		for _, priority := range []string{"0", "1", "+1", "01", "-0", "2", "-1", "", " 0", "9223372036854775808"} {
			for _, id := range []string{"1", "+1", "01", "9223372036854775807", "9223372036854775808", "0", "-1", "", "1:2"} {
				assertRankedCursorParity(t, fmt.Sprintf("%d:%s:%s", ms, priority, id))
			}
		}
	}
	for _, raw := range []string{"", "bad", ":", strings.Repeat(":", 100000), "9223372036854775808:0:1", "-9223372036854775809:0:1"} {
		assertRankedCursorParity(t, raw)
	}
}

func FuzzTripCursorRawParity(f *testing.F) {
	for _, s := range []string{"", "???", cursorRaw("2026-12-25", cursorFixtureID, "1"), cursorRaw("-infinity", cursorFixtureID, "9223372036854775807"), cursorRaw("0000-01-01", cursorFixtureID, "1"), cursorRaw("2024-02-29", strings.ReplaceAll(cursorFixtureID, "-", ""), "+01"), base64.RawURLEncoding.EncodeToString([]byte("|||"))} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, raw string) { assertTripCursorParity(t, raw) })
}
func FuzzTripCursorFieldsParity(f *testing.F) {
	for _, date := range []string{"2024-02-29", "2000-02-29", "1900-02-29", "0000-01-01", "-infinity", "9999-12-31", "2026-12-25", "bad"} {
		f.Add(date, cursorFixtureID, "1")
	}
	f.Add("2026-12-25", "urn:uuid:"+cursorFixtureID, "+01")
	f.Fuzz(func(t *testing.T, date, id, owner string) { assertTripCursorParity(t, cursorRaw(date, id, owner)) })
}
func FuzzRankedCursorParity(f *testing.F) {
	for _, s := range []string{"", "bad", ":::", "9223372036854775807:0:1", fmt.Sprintf("%d:0:1", cursorFixtureNow.UnixMilli()), fmt.Sprintf("%d:+1:0001", cursorFixtureNow.UnixMilli()-7*24*60*60*1000)} {
		f.Add(s)
	}
	f.Fuzz(func(t *testing.T, raw string) { assertRankedCursorParity(t, raw) })
}

var tripCursorBenchResult myTripCursor
var rankedCursorBenchResult rankedFeedCursor

func BenchmarkPaginationCursorTrip(b *testing.B) {
	for _, tc := range []struct{ name, raw string }{
		{"valid", cursorRaw("2026-12-25", cursorFixtureID, "1")},
		{"invalid_small", cursorRaw("2026-12-25", cursorFixtureID, "0|")},
		{"delimiters100k", base64.RawURLEncoding.EncodeToString([]byte(strings.Repeat("|", 100000)))},
	} {
		b.Run(tc.name, func(b *testing.B) {
			b.ReportAllocs()
			for range b.N {
				tripCursorBenchResult, _ = parseMyTripCursor(tc.raw)
			}
		})
	}
}
func BenchmarkPaginationCursorRanked(b *testing.B) {
	for _, tc := range []struct{ name, raw string }{
		{"valid", fmt.Sprintf("%d:1:123", cursorFixtureNow.UnixMilli())},
		{"invalid_small", "1:2:3:"},
		{"delimiters100k", strings.Repeat(":", 100000)},
	} {
		b.Run(tc.name, func(b *testing.B) {
			b.ReportAllocs()
			for range b.N {
				rankedCursorBenchResult, _ = parseRankedFeedCursor(tc.raw, cursorFixtureNow)
			}
		})
	}
}
func TestTripCursorDatabaseDateIntegration(t *testing.T) {
	f := newMyTripVolumeFixture(t, 4, 0)
	for _, date := range []string{"0000-01-01", "0000-02-29"} {
		raw := cursorRaw(date, cursorFixtureID, "1")
		if w := f.request("?after=" + raw); w.Code != 400 {
			t.Errorf("database-invalid year-zero cursor: %s status=%d want 400", date, w.Code)
		}
	}
	for _, date := range []string{"0001-01-01", "9999-12-31", "-infinity"} {
		if w := f.request("?after=" + cursorRaw(date, cursorFixtureID, "1")); w.Code != 200 {
			t.Errorf("valid database date %s status=%d", date, w.Code)
		}
	}
}
