package main

import (
	"encoding/json"
	"fmt"
	"strings"
	"testing"
	"time"
)

func TestValidRSVPStatus(t *testing.T) {
	for _, st := range []string{"going", "interested", "declined"} {
		if !validRSVPStatus(st) {
			t.Errorf("expected status %q to be valid", st)
		}
	}
	for _, st := range []string{"", "maybe", "yes"} {
		if validRSVPStatus(st) {
			t.Errorf("expected status %q to be invalid", st)
		}
	}
}

func TestSocialEventEditBoundaries(t *testing.T) {
	start := time.Date(2027, 1, 1, 8, 0, 0, 0, time.UTC)
	end := start.Add(time.Hour)
	const title = "Original journey"
	for _, tc := range []struct {
		name, body, wantTitle, wantCity string
		wantEnd, wantGroup              bool
		ok                              bool
	}{
		{"omitted fields preserved", `{}`, title, "Hà Nội", true, true, true},
		{"trim multilingual fields", `{"title":"  京都   ","city":"  서울  "}`, "京都", "서울", true, true, true},
		{"clear end", `{"endsAt":null}`, title, "Hà Nội", false, true, true},
		{"clear group", `{"conversationId":null}`, title, "Hà Nội", true, false, true},
		{"clear both", `{"endsAt":null,"conversationId":null}`, title, "Hà Nội", false, false, true},
		{"maximum title runes", fmt.Sprintf(`{"title":%q}`, strings.Repeat("旅", 160)), strings.Repeat("旅", 160), "Hà Nội", true, true, true},
		{"title above limit", fmt.Sprintf(`{"title":%q}`, strings.Repeat("旅", 161)), "", "", false, false, false},
		{"blank title", `{"title":"  "}`, "", "", false, false, false},
		{"maximum city runes", fmt.Sprintf(`{"city":%q}`, strings.Repeat("市", 120)), title, strings.Repeat("市", 120), true, true, true},
		{"city above limit", fmt.Sprintf(`{"city":%q}`, strings.Repeat("市", 121)), "", "", false, false, false},
		{"end equals start", `{"endsAt":"2027-01-01T08:00:00Z"}`, "", "", false, false, false},
		{"new start after old end", `{"startsAt":"2027-01-01T10:00:00Z"}`, "", "", false, false, false},
		{"end wrong type", `{"endsAt":12}`, "", "", false, false, false},
		{"group wrong type", `{"conversationId":"12"}`, "", "", false, false, false},
		{"group zero", `{"conversationId":0}`, "", "", false, false, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			group := int64(42)
			ev := socialEvent{Title: title, City: "Hà Nội", Description: "Original note", Location: "Station", StartsAt: start, EndsAt: &end, ConversationID: &group}
			var in socialEventInput
			if err := json.Unmarshal([]byte(tc.body), &in); err != nil {
				t.Fatal(err)
			}
			if got := in.apply(&ev); got != tc.ok {
				t.Fatalf("valid=%t want=%t", got, tc.ok)
			}
			if tc.ok && (ev.Title != tc.wantTitle || ev.City != tc.wantCity || ev.Description != "Original note" || ev.Location != "Station" || !ev.StartsAt.Equal(start) ||
				(ev.EndsAt != nil) != tc.wantEnd || (ev.ConversationID != nil) != tc.wantGroup ||
				ev.EndsAt != nil && !ev.EndsAt.Equal(end) || ev.ConversationID != nil && *ev.ConversationID != group) {
				t.Fatal("patch changed unrelated fields or optional values")
			}
		})
	}
}
