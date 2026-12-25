package main

import (
	"strings"
	"testing"
	"time"
)

func TestGroupActivityUntitledDefaults(t *testing.T) {
	now := func() time.Time { return time.Unix(1700000000, 0) }
	future := now().Add(time.Hour)
	cases := []struct {
		kind  string
		title string
		value newGroupActivity
	}{
		{"poll", "Bình chọn", newGroupActivity{Kind: "poll", Options: []string{"Có", "Không"}, Pin: true}},
		{"note", "Ghi chú", newGroupActivity{Kind: "note", Body: "Nội dung ghi chú", Pin: true}},
		{"reminder", "Nhắc hẹn", newGroupActivity{Kind: "reminder", ScheduledAt: &future, Pin: true}},
	}
	for _, tc := range cases {
		t.Run(tc.kind, func(t *testing.T) {
			if !validGroupActivity(&tc.value, now) {
				t.Fatal("untitled activity should be valid")
			}
			if tc.value.Title != tc.title || !tc.value.Pin {
				t.Fatalf("title=%q, pin=%v; want title=%q, pin=true", tc.value.Title, tc.value.Pin, tc.title)
			}
		})
	}
}

func TestGroupActivityValidation(t *testing.T) {
	now := func() time.Time { return time.Unix(1700000000, 0) }
	future := now().Add(2 * time.Hour)
	past := now().Add(-2 * time.Hour)
	cases := []struct {
		name  string
		value newGroupActivity
		valid bool
	}{
		{"poll", newGroupActivity{Kind: "poll", Title: "Đi đâu?", Options: []string{" Hà Nội ", "Sài Gòn"}}, true},
		{"duplicate option", newGroupActivity{Kind: "poll", Title: "Chọn", Options: []string{"A", " a "}}, false},
		{"one option", newGroupActivity{Kind: "poll", Title: "Chọn", Options: []string{"A"}}, false},
		{"eleven options", newGroupActivity{Kind: "poll", Title: "Chọn", Options: []string{"1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11"}}, false},
		{"note", newGroupActivity{Kind: "note", Title: "Nội quy", Body: "Đọc trước khi tham gia"}, true},
		{"note cannot have options", newGroupActivity{Kind: "note", Title: "Ghi chú", Body: "Nội dung", Options: []string{"X"}}, false},
		{"reminder", newGroupActivity{Kind: "reminder", Title: "Họp nhóm", ScheduledAt: &future}, true},
		{"past reminder", newGroupActivity{Kind: "reminder", Title: "Họp nhóm", ScheduledAt: &past}, false},
		{"no reminder time", newGroupActivity{Kind: "reminder", Title: "Họp nhóm"}, false},
		{"missing title uses kind label", newGroupActivity{Kind: "note", Body: "Nội dung"}, true},
		{"empty note", newGroupActivity{Kind: "note"}, false},
		{"untitled poll", newGroupActivity{Kind: "poll", Options: []string{"Có", "Không"}}, true},
		{"untitled reminder", newGroupActivity{Kind: "reminder", ScheduledAt: &future}, true},
		{"oversized text", newGroupActivity{Kind: "note", Title: "Ghi chú", Body: strings.Repeat("x", 5001)}, false},
		{"wrong kind", newGroupActivity{Kind: "delete", Title: "Không hợp lệ"}, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			actual := validGroupActivity(&tc.value, now)
			if actual != tc.valid {
				t.Fatalf("valid=%v, want %v", actual, tc.valid)
			}
			if actual && tc.value.Kind == "poll" && tc.value.Options[0] != "Hà Nội" && tc.name == "poll" {
				t.Fatal("poll options were not trimmed")
			}
		})
	}
}

func TestGroupActivityReminderBoundary(t *testing.T) {
	stamp := time.Unix(1700000000, 123456789)
	past, future := stamp.Add(-time.Nanosecond), stamp.Add(time.Nanosecond)
	for _, tt := range []struct {
		name      string
		input     newGroupActivity
		want      bool
		wantReads int
	}{
		{"before", newGroupActivity{Kind: "reminder", ScheduledAt: &past}, false, 1},
		{"equal", newGroupActivity{Kind: "reminder", ScheduledAt: &stamp}, false, 1},
		{"after", newGroupActivity{Kind: "reminder", ScheduledAt: &future}, true, 1},
		{"missing schedule", newGroupActivity{Kind: "reminder"}, false, 0},
		{"reminder with options", newGroupActivity{Kind: "reminder", Options: []string{"A"}, ScheduledAt: &future}, false, 0},
		{"reminder with long title", newGroupActivity{Kind: "reminder", Title: strings.Repeat("x", 201), ScheduledAt: &future}, false, 0},
		{"note", newGroupActivity{Kind: "note", Body: "text"}, true, 0},
		{"poll", newGroupActivity{Kind: "poll", Options: []string{"A", "B"}}, true, 0},
	} {
		t.Run(tt.name, func(t *testing.T) {
			reads := 0
			now := func() time.Time {
				reads++
				return stamp
			}
			if got := validGroupActivity(&tt.input, now); got != tt.want || reads != tt.wantReads {
				t.Fatalf("valid=%t, clock reads=%d; want %t, %d", got, reads, tt.want, tt.wantReads)
			}
		})
	}
}
