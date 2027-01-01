package travel

import (
	"strings"
	"testing"
	"time"
	"unicode/utf8"
)

func TestStageValidationBoundary(t *testing.T) {
	place, invalidPlace, emptyPlace, spacedPlace := "vn-01", "a\x00b", "", " "
	post, invalidPost := int64(1), int64(0)
	low, high, before, after := 0, 1000000, -1, 1000001
	base := StageDraft{Day: "2027-01-01", Note: "note"}
	cases := []struct {
		name string
		edit func(*StageDraft)
		want bool
	}{
		{"first year", func(s *StageDraft) { s.Day = "1900-01-01" }, true},
		{"last year", func(s *StageDraft) { s.Day = "2100-12-31" }, true},
		{"before range", func(s *StageDraft) { s.Day = "1899-12-31" }, false},
		{"after range", func(s *StageDraft) { s.Day = "2101-01-01" }, false},
		{"invalid calendar", func(s *StageDraft) { s.Day = "2100-02-29" }, false},
		{"unicode at limit", func(s *StageDraft) { s.Note = strings.Repeat("\u754c", 2000) }, true},
		{"unicode over limit", func(s *StageDraft) { s.Note = strings.Repeat("\u754c", 2001) }, false},
		{"invalid UTF-8", func(s *StageDraft) { s.Note = "\xff" }, false},
		{"NUL rejected", func(s *StageDraft) { s.Note = "a\x00b" }, false},
		{"multiline legacy note", func(s *StageDraft) { s.Note = "a\n\tb" }, true},
		{"empty stage", func(s *StageDraft) { s.Note = " \t" }, false},
		{"place only", func(s *StageDraft) { s.Note = ""; s.PlaceID = &place }, true},
		{"post only", func(s *StageDraft) { s.Note = ""; s.PostID = &post }, true},
		{"name only", func(s *StageDraft) { s.Note = ""; s.HasName = true }, true},
		{"photo only", func(s *StageDraft) { s.Note = ""; s.Photos = 1 }, true},
		{"four photos", func(s *StageDraft) { s.Photos = 4 }, true},
		{"five photos", func(s *StageDraft) { s.Photos = 5 }, false},
		{"negative photo count", func(s *StageDraft) { s.Photos = -1 }, false},
		{"invalid place", func(s *StageDraft) { s.PlaceID = &invalidPlace }, false},
		{"empty place", func(s *StageDraft) { s.PlaceID = &emptyPlace }, false},
		{"legacy space place", func(s *StageDraft) { s.Note = ""; s.PlaceID = &spacedPlace }, true},
		{"invalid post", func(s *StageDraft) { s.PostID = &invalidPost }, false},
		{"negative version", func(s *StageDraft) { s.Version = -1 }, false},
		{"position zero", func(s *StageDraft) { s.Position = &low }, true},
		{"position max", func(s *StageDraft) { s.Position = &high }, true},
		{"position negative", func(s *StageDraft) { s.Position = &before }, false},
		{"position over max", func(s *StageDraft) { s.Position = &after }, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			d := base
			tc.edit(&d)
			if got := ValidStage(d); got != tc.want {
				t.Fatalf("valid stage: got %v want %v", got, tc.want)
			}
		})
	}
}

func TestStageValidationMatchesLegacy(t *testing.T) {
	place, badPlace := "vn-01", "bad\x00"
	post, badPost := int64(7), int64(0)
	pos, badPos := 1000000, 1000001
	days := []string{"1900-01-01", "2027-01-01", "2100-12-31", "1899-12-31", "2101-01-01", "2027-02-30"}
	notes := []string{"", " ", "note", "a\n", "x\x00", "\xff", strings.Repeat("\u754c", 2000), strings.Repeat("\u754c", 2001)}
	for _, day := range days {
		for _, note := range notes {
			for _, p := range []*string{nil, &place, &badPlace} {
				for _, q := range []*int64{nil, &post, &badPost} {
					for _, photoCount := range []int{0, 1, 4, 5} {
						for _, named := range []bool{false, true} {
							for _, version := range []int64{-1, 0, 2} {
								for _, position := range []*int{nil, &pos, &badPos} {
									d := StageDraft{Day: day, Note: note, PlaceID: p, PostID: q, Photos: photoCount, HasName: named, Version: version, Position: position}
									date, err := time.Parse("2006-01-02", day)
									// Exact former handler predicate; photoCount originates from len.
									want := err == nil && date.Year() >= 1900 && date.Year() <= 2100 &&
										utf8.ValidString(note) && utf8.RuneCountInString(note) <= 2000 && strings.IndexByte(note, 0) < 0 &&
										(p == nil || ValidText(*p, 120)) && (q == nil || *q > 0) &&
										(strings.TrimSpace(note) != "" || p != nil || q != nil || photoCount > 0 || named) &&
										photoCount <= 4 && version >= 0 && (position == nil || (*position >= 0 && *position <= 1000000))
									if got := ValidStage(d); got != want {
										t.Fatalf("legacy stage validation differs: day=%s note bytes=%d photos=%d version=%d got=%v want=%v", day, len(note), photoCount, version, got, want)
									}
								}
							}
						}
					}
				}
			}
		}
	}
}
