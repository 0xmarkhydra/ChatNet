package travel

import (
	"math/rand"
	"strings"
	"testing"
	"time"
	"unicode/utf8"
)

func TestNormalizeHubDraftRules(t *testing.T) {
	// 00:30 on January 2 locally is still January 1 in UTC.
	now := time.Date(2027, 1, 2, 0, 30, 0, 0, time.FixedZone("ICT", 7*3600))
	base := HubDraft{Kind: "event", Title: "  Title  ", Body: "  Body  ", PlaceID: "vn-01", TopicKey: "travel", Start: "2027-01-01", End: "2027-01-01", Capacity: 1}
	for _, tc := range []struct {
		name string
		edit func(*HubDraft)
		ok   bool
	}{
		{"UTC today", func(d *HubDraft) {}, true},
		{"UTC yesterday", func(d *HubDraft) { d.Start, d.End = "2026-12-31", "2026-12-31" }, false},
		{"capacity upper boundary", func(d *HubDraft) { d.Capacity = 30 }, true},
		{"capacity zero", func(d *HubDraft) { d.Capacity = 0 }, false},
		{"capacity too large", func(d *HubDraft) { d.Capacity = 31 }, false},
		{"end before start", func(d *HubDraft) { d.Start = "2027-01-02" }, false},
		{"maximum duration", func(d *HubDraft) { d.End = "2028-01-02" }, true},
		{"over duration", func(d *HubDraft) { d.End = "2028-01-03" }, false},
		{"invalid date", func(d *HubDraft) { d.End = "2027-02-30" }, false},
		{"question", func(d *HubDraft) { d.Kind, d.Start, d.End, d.Capacity = "question", "", "", 0 }, true},
		{"question has range", func(d *HubDraft) { d.Kind = "question" }, false},
		{"event cannot reference trip", func(d *HubDraft) { d.HasTrip, d.TripIDValid = true, true }, false},
		{"companion valid trip", func(d *HubDraft) { d.Kind, d.HasTrip, d.TripIDValid = "companion", true, true }, true},
		{"companion invalid trip", func(d *HubDraft) { d.Kind, d.HasTrip = "companion", true }, false},
		{"companion no trip", func(d *HubDraft) { d.Kind = "companion" }, true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			d := base
			tc.edit(&d)
			before := d
			out, ok := NormalizeHubDraft(d, now)
			if ok != tc.ok || out.Title != strings.TrimSpace(before.Title) || out.Body != strings.TrimSpace(before.Body) || d != before {
				t.Fatalf("ok=%v want %v; out=%+v", ok, tc.ok, out)
			}
			out.Title, out.Body = before.Title, before.Body
			if out != before {
				t.Fatal("normalization changed other fields")
			}
		})
	}
}

func TestHubDraftMatchesPreviousValidation(t *testing.T) {
	now := time.Date(2027, 1, 1, 15, 30, 0, 0, time.UTC)
	rng := rand.New(rand.NewSource(8172))
	for i := 0; i < 1800; i++ {
		d := HubDraft{
			Kind:  []string{"question", "event", "companion", "other"}[rng.Intn(4)],
			Title: []string{" Title ", " ", strings.Repeat("a", 121)}[rng.Intn(3)],
			Body:  " Body ", PlaceID: []string{"vn-01", ""}[rng.Intn(2)],
			TopicKey: []string{"travel", "", strings.Repeat("a", 101)}[rng.Intn(3)],
			Start:    []string{"", "2026-12-31", "2027-01-01", "2027-02-30"}[rng.Intn(4)],
			End:      []string{"", "2026-12-31", "2027-01-01", "2028-01-03"}[rng.Intn(4)],
			Capacity: rng.Intn(33), HasTrip: rng.Intn(2) == 0, TripIDValid: rng.Intn(2) == 0,
		}
		if i%4 == 0 {
			d = HubDraft{Kind: "question", Title: " Ask ", Body: " Question ", PlaceID: "vn-01", TopicKey: "travel"}
		} else if i%5 == 0 {
			d = HubDraft{Kind: "companion", Title: " Title ", Body: " Body ", PlaceID: "vn-01", TopicKey: "travel", Start: "2027-01-01", End: "2027-01-02", Capacity: 30, HasTrip: true, TripIDValid: true}
		}
		want := d
		want.Title, want.Body = strings.TrimSpace(want.Title), strings.TrimSpace(want.Body)
		valid := want.Title != "" && want.Body != "" && ValidText(want.Title, 120) && ValidText(want.Body, 2000) && len(want.PlaceID) >= 1 && len(want.PlaceID) <= 48 && want.TopicKey != "" && utf8.RuneCountInString(want.TopicKey) <= 100
		if valid {
			switch want.Kind {
			case "question":
				valid = want.Start == "" && want.End == "" && want.Capacity == 0 && !want.HasTrip
			case "event", "companion":
				if want.HasTrip && (want.Kind != "companion" || !want.TripIDValid) {
					valid = false
				} else {
					start, e1 := time.Parse("2006-01-02", want.Start)
					end, e2 := time.Parse("2006-01-02", want.End)
					today := now.UTC().Truncate(24 * time.Hour)
					valid = e1 == nil && e2 == nil && !end.Before(start) && !end.Before(today) && end.Sub(start) <= 366*24*time.Hour && want.Capacity >= 1 && want.Capacity <= 30
				}
			default:
				valid = false
			}
		}
		got, ok := NormalizeHubDraft(d, now)
		if got != want || ok != valid {
			t.Fatalf("fixture %d: got %+v %v, want %+v %v", i, got, ok, want, valid)
		}
	}
}
