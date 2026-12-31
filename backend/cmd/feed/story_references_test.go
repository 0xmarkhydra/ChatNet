package main

import (
	"reflect"
	"strconv"
	"strings"
	"testing"
)

func TestParseStoryReferenceIDs(t *testing.T) {
	ids, ok := parseStoryReferenceIDs("101,29,101,2")
	if !ok || !reflect.DeepEqual(ids, []int64{101, 29, 2}) {
		t.Fatalf("unexpected IDs: %v (%v)", ids, ok)
	}
	for _, input := range []string{"", "0", "-1", "01", "+1", " 1", "1,", "1,,2", "9223372036854775808", strings.Repeat("1,", 50) + "1"} {
		if _, valid := parseStoryReferenceIDs(input); valid {
			t.Errorf("accepted invalid input %q", input)
		}
	}
	if _, valid := parseStoryReferenceIDs(strings.Repeat("1,", 49) + "1"); !valid {
		t.Fatal("rejected valid 50-ID batch")
	}
}

// parseStoryReferenceIDsLegacy is the pre-refactor parser for parity.
func parseStoryReferenceIDsLegacy(raw string) ([]int64, bool) {
	parts := strings.Split(raw, ",")
	if len(parts) > maxStoryReferenceIDs {
		return nil, false
	}
	ids := make([]int64, 0, len(parts))
	seen := make(map[int64]bool, len(parts))
	for _, part := range parts {
		id, err := strconv.ParseInt(part, 10, 64)
		if err != nil || id <= 0 || strconv.FormatInt(id, 10) != part {
			return nil, false
		}
		if !seen[id] {
			ids = append(ids, id)
			seen[id] = true
		}
	}
	return ids, true
}

func TestStoryReferenceIDParserParity(t *testing.T) {
	parts := []string{"", "0", "-1", "1", "01", "+1", " 1", "1 ", "2", "101", "9223372036854775807", "9223372036854775808", "１"}
	check := func(raw string) {
		t.Helper()
		want, wantOK := parseStoryReferenceIDsLegacy(raw)
		got, gotOK := parseStoryReferenceIDs(raw)
		if wantOK != gotOK || !reflect.DeepEqual(got, want) {
			t.Fatalf("parse %q = %v, %t; legacy = %v, %t", raw, got, gotOK, want, wantOK)
		}
	}
	for _, a := range parts {
		check(a)
		for _, b := range parts {
			check(a + "," + b + ",2," + a)
		}
	}
	for n := 49; n <= 51; n++ {
		check(strings.Repeat("1,", n-1) + "2")
		check(strings.Repeat("1,", n-1) + "01")
	}
	for i := 0; i < 256; i++ {
		b := string([]byte{byte(i)})
		check(b + "1")
		check("1" + b)
		check("1" + b + "2")
	}
}

func FuzzStoryReferenceIDParity(f *testing.F) {
	for _, raw := range []string{"", "1", "1,2,1", "9223372036854775807", "9223372036854775808", "01", "+1", "1\x00", "1\xff", "１", strings.Repeat("1,", 49) + "1", strings.Repeat("1,", 50) + "1"} {
		f.Add(raw)
	}
	f.Fuzz(func(t *testing.T, raw string) {
		want, wantOK := parseStoryReferenceIDsLegacy(raw)
		got, gotOK := parseStoryReferenceIDs(raw)
		if wantOK != gotOK || !reflect.DeepEqual(got, want) {
			t.Fatalf("parse %q = %v, %t; legacy = %v, %t", raw, got, gotOK, want, wantOK)
		}
	})
}

func BenchmarkParseStoryReferenceIDs(b *testing.B) {
	for _, size := range []int{1, 50, 51} {
		b.Run(strconv.Itoa(size), func(b *testing.B) {
			parts := make([]string, size)
			for i := range parts {
				parts[i] = strconv.Itoa(101 + i)
			}
			raw := strings.Join(parts, ",")
			b.ReportAllocs()
			b.ResetTimer()
			for i := 0; i < b.N; i++ {
				parseStoryReferenceIDs(raw)
			}
		})
	}
}
