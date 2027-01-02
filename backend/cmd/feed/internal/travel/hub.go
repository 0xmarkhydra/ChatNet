package travel

import (
	"strings"
	"time"
	"unicode/utf8"
)

// HubDraft carries the business values for community entries. The adapter
// provides whether an optional trip reference is present and syntactically valid.
type HubDraft struct {
	Kind, Title, Body, PlaceID, TopicKey string
	Start, End                           string
	Capacity                             int
	HasTrip, TripIDValid                 bool
}

// NormalizeHubDraft trims the existing text fields and validates the rules
// against the supplied UTC day. It does not perform lookups or writes.
func NormalizeHubDraft(d HubDraft, now time.Time) (HubDraft, bool) {
	d.Title = strings.TrimSpace(d.Title)
	d.Body = strings.TrimSpace(d.Body)
	if !ValidText(d.Title, 120) || !ValidText(d.Body, 2000) || len(d.PlaceID) < 1 || len(d.PlaceID) > 48 || d.TopicKey == "" || utf8.RuneCountInString(d.TopicKey) > 100 {
		return d, false
	}
	if d.Kind == "question" {
		return d, d.Start == "" && d.End == "" && d.Capacity == 0 && !d.HasTrip
	}
	if d.Kind != "event" && d.Kind != "companion" {
		return d, false
	}
	if d.HasTrip && (d.Kind != "companion" || !d.TripIDValid) {
		return d, false
	}
	start, e1 := time.Parse(time.DateOnly, d.Start)
	end, e2 := time.Parse(time.DateOnly, d.End)
	today := now.UTC().Truncate(24 * time.Hour)
	return d, e1 == nil && e2 == nil && !end.Before(start) && !end.Before(today) && end.Sub(start) <= 366*24*time.Hour && d.Capacity >= 1 && d.Capacity <= 30
}
