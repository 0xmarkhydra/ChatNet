package main

import (
	"context"
	"net/url"
	"strings"
	"testing"
	"time"

	"chatnet/internal/mediax"
)

func TestChatMediaTicketsAreScopedAndExpire(t *testing.T) {
	s := &server{jwtSecret: "media-secret"}
	raw := s.mediaTicket(context.Background(), 48, 12)
	parsed, err := url.Parse(raw)
	if err != nil {
		t.Fatal(err)
	}
	if !strings.HasPrefix(parsed.Path, "/api/media/chat/48") {
		t.Fatalf("invalid path: %s", parsed.Path)
	}
	viewer, valid := s.verifyMediaTicket(48, parsed.Query())
	if !valid || viewer != 12 {
		t.Fatalf("valid ticket rejected, viewer=%d", viewer)
	}
	if _, valid := s.verifyMediaTicket(49, parsed.Query()); valid {
		t.Fatal("ticket replays on another attachment")
	}
	for _, tc := range []struct{ name, key, value string }{
		{"different viewer", "viewer", "13"},
		{"expired", "expires", "1"},
		{"too far in future", "expires", "9999999999"},
		{"bad signature", "sig", "00"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			params := parsed.Query()
			params.Set(tc.key, tc.value)
			if _, valid := s.verifyMediaTicket(48, params); valid {
				t.Fatal("invalid ticket accepted")
			}
		})
	}
	dup := parsed.Query()
	dup.Add("viewer", "12")
	if _, valid := s.verifyMediaTicket(48, dup); valid {
		t.Fatal("duplicate viewer accepted")
	}
	differentSecret := &server{jwtSecret: "another-secret"}
	if _, valid := differentSecret.verifyMediaTicket(48, parsed.Query()); valid {
		t.Fatal("ticket signed by different key accepted")
	}
}

func TestOrphanCleanupRetention(t *testing.T) {
	now := time.Date(2027, time.January, 2, 0, 0, 0, 0, time.UTC)
	if eligibleChatOrphan(now.Add(-time.Hour), now) {
		t.Fatal("new upload marked orphan")
	}
	if eligibleChatOrphan(now.Add(-6*24*time.Hour), now) {
		t.Fatal("offline draft before retention marked orphan")
	}
	if !eligibleChatOrphan(now.Add(-8*24*time.Hour), now) {
		t.Fatal("old orphan not eligible")
	}
	boundary := now.Add(-7 * 24 * time.Hour)
	if eligibleChatOrphan(boundary.Add(time.Nanosecond), now) ||
		eligibleChatOrphan(boundary, now) ||
		!eligibleChatOrphan(boundary.Add(-time.Nanosecond), now) {
		t.Fatal("retention boundary must be strictly older than seven days")
	}
	if eligibleChatOrphan(time.Time{}, now) {
		t.Fatal("zero timestamp accepted")
	}
	if eligibleChatOrphan(now.Add(time.Hour), now) {
		t.Fatal("future timestamp accepted")
	}
}

func TestSignChatAttachmentsClearsUnpersistedURLs(t *testing.T) {
	t.Setenv("MEDIA_PUBLIC_ORIGIN", "https://media.example.invalid")
	s := &server{jwtSecret: "test-only-media-signing-key"}
	s.signChatAttachments(context.Background(), nil, 12)
	m := &message{Attachments: []mediax.Attachment{
		{URL: "placeholder"},
		{ID: -1, URL: "placeholder"},
		{ID: 48, URL: "placeholder"},
	}}
	s.signChatAttachments(context.Background(), m, 12)
	for _, i := range []int{0, 1} {
		if m.Attachments[i].URL != "" {
			t.Fatalf("unpersisted attachment at index %d retained a URL", i)
		}
	}
	got, err := url.Parse(m.Attachments[2].URL)
	if err != nil || got.Host != "media.example.invalid" || got.Path != "/api/media/chat/48" {
		t.Fatalf("expected a new ticket for the persisted attachment, got %q (%v)", m.Attachments[2].URL, err)
	}
	if viewer, ok := s.verifyMediaTicket(48, got.Query()); !ok || viewer != 12 {
		t.Fatalf("ticket verified for viewer %d, success %t", viewer, ok)
	}
}
