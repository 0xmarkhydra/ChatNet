package main

import (
	"time"

	"chatnet/internal/mediax"
)

// Source is client-reported, not cryptographic evidence of camera capture.
// Legacy clients omit source and keep their existing contract.
func normalizePhotoSource(source string, capturedAt *time.Time, attachments []mediax.Attachment, now time.Time) (string, *time.Time, bool) {
	if source == "" {
		return "", nil, true
	}
	if source != "camera" && source != "library" {
		return "", nil, false
	}
	hasImage := false
	for _, attachment := range attachments {
		if attachment.Kind == "image" {
			hasImage = true
			break
		}
	}
	if !hasImage {
		return "", nil, false
	}
	if source != "camera" || len(attachments) != 1 || capturedAt == nil || capturedAt.IsZero() || capturedAt.After(now.Add(15*time.Second)) || capturedAt.Before(now.Add(-5*time.Minute)) {
		return "library", nil, true
	}
	return "camera", capturedAt, true
}
