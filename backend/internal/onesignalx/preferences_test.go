package onesignalx

import (
	"reflect"
	"testing"
	"time"
)

func TestNotificationPreferencesCategoryAndQuietHours(t *testing.T) {
	now := time.Date(2026, 12, 23, 16, 0, 0, 0, time.UTC) // 23:00 in Ho Chi Minh City
	categories := []Category{DirectMessages, GroupMessages, Calls, FriendRequests, PostActivity}
	p := DefaultPreferences()
	if !p.Valid() {
		t.Fatal("invalid defaults")
	}
	for _, c := range categories {
		if !p.allows(c, now) {
			t.Fatalf("default disables %s", c)
		}
	}
	for i, c := range categories {
		p = DefaultPreferences()
		flag := []*bool{&p.DirectMessages, &p.GroupMessages, &p.Calls, &p.FriendRequests, &p.PostActivity}[i]
		*flag = false
		for _, other := range categories {
			if p.allows(other, now) != (c != other) {
				t.Fatalf("toggle %s affected %s", c, other)
			}
		}
	}
	p = DefaultPreferences()
	p.QuietHours.Enabled = true
	for _, c := range categories {
		if p.allows(c, now) != (c == Calls) {
			t.Fatalf("quiet hours wrong for %s", c)
		}
	}
	for _, tc := range []struct {
		hour int
		want bool
	}{{14, true}, {15, false}, {16, false}, {23, false}, {0, true}, {1, true}} {
		at := time.Date(2026, 12, 23, tc.hour, 0, 0, 0, time.UTC)
		if got := p.allows(DirectMessages, at); got != tc.want {
			t.Errorf("UTC hour %d: got %v", tc.hour, got)
		}
	}
	p.Calls = false
	if p.allows(Calls, now) {
		t.Fatal("disabled call bypassed filter")
	}
	p.QuietHours.Start = "08:00"
	p.QuietHours.End = "17:00"
	if p.allows(GroupMessages, time.Date(2026, 12, 23, 5, 0, 0, 0, time.UTC)) || !p.allows(GroupMessages, now) {
		t.Fatal("same-day quiet hours")
	}
	p.QuietHours.TimeZone = "America/New_York"
	p.QuietHours.Start = "22:00"
	p.QuietHours.End = "07:00"
	if p.allows(PostActivity, time.Date(2026, 7, 1, 3, 0, 0, 0, time.UTC)) {
		t.Fatal("DST-aware zone incorrect")
	}
	for _, q := range []QuietHours{{true, "7:00", "09:00", "UTC"}, {true, "24:00", "09:00", "UTC"}, {false, "12:00", "09:60", "UTC"}, {true, "12:00", "09:00", "Invalid/Zone"}, {true, "12:00", "09:00", "Local"}} {
		p.QuietHours = q
		if p.Valid() {
			t.Fatalf("accepted invalid quiet hours %+v", q)
		}
	}
}

func TestPrivateNotificationRemovesPreview(t *testing.T) {
	n := Notification{Title: "synthetic group", Body: "synthetic sender: private message", URL: "https://example.invalid/?conversation=1", Data: map[string]any{"type": "message", "conversationId": int64(1), "messageId": int64(2), "senderName": "synthetic sender", "text": "private message"}}
	private := privateNotification(n)
	want := map[string]any{"type": "message", "conversationId": int64(1), "messageId": int64(2)}
	if private.Title != "ChatNet" || private.Body == n.Body || private.URL != n.URL || !reflect.DeepEqual(private.Data, want) {
		t.Fatalf("private notification not redacted: %+v", private)
	}
	if len(n.Data) != 5 || n.Title != "synthetic group" {
		t.Fatal("original notification mutated")
	}
}
