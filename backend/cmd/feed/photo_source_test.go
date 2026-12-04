package main

import (
	"testing"
	"time"

	"chatnet/internal/mediax"
)

func TestNormalizePhotoSource(t *testing.T) {
	now := time.Now()
	fresh, old, future := now.Add(-time.Minute), now.Add(-6*time.Minute), now.Add(time.Minute)
	image := mediax.Attachment{Kind: "image"}
	video := mediax.Attachment{Kind: "video"}
	for _, tc := range []struct {
		name, source, want string
		at                 *time.Time
		media              []mediax.Attachment
		valid              bool
	}{
		{"legacy", "", "", &fresh, nil, true},
		{"camera", "camera", "camera", &fresh, []mediax.Attachment{image}, true},
		{"library", "library", "library", &fresh, []mediax.Attachment{image}, true},
		{"older capture", "camera", "camera", &old, []mediax.Attachment{image}, true},
		{"future", "camera", "library", &future, []mediax.Attachment{image}, true},
		{"mixed", "camera", "library", &fresh, []mediax.Attachment{image, video}, true},
		{"missing", "camera", "library", nil, []mediax.Attachment{image}, true},
		{"video only", "camera", "", &fresh, []mediax.Attachment{video}, false},
		{"unknown", "unknown", "", &fresh, []mediax.Attachment{image}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			source, capturedAt, valid := normalizePhotoSource(tc.source, tc.at, tc.media, now)
			if source != tc.want || valid != tc.valid || (capturedAt != nil) != (tc.want == "camera") {
				t.Fatalf("got %q %v %v", source, capturedAt, valid)
			}
		})
	}
}
