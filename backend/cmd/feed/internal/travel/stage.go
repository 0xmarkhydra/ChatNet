package travel

import (
	"strings"
	"time"
	"unicode/utf8"
)

// ValidReference checks the existing optional place and post references.
func ValidReference(place *string, post *int64) bool {
	return (place == nil || ValidText(*place, 120)) && (post == nil || *post > 0)
}

// StageDraft contains only the values required by the stage validation rules.
// Media details, JSON optional fields and persistence belong to the adapter.
type StageDraft struct {
	Day, Note string
	PlaceID   *string
	PostID    *int64
	HasName   bool
	Photos    int
	Version   int64
	Position  *int
}

func ValidStage(d StageDraft) bool {
	day, err := time.Parse(time.DateOnly, d.Day)
	if err != nil || day.Year() < 1900 || day.Year() > 2100 {
		return false
	}
	if !utf8.ValidString(d.Note) || utf8.RuneCountInString(d.Note) > 2000 || strings.IndexByte(d.Note, 0) >= 0 {
		return false
	}
	if !ValidReference(d.PlaceID, d.PostID) || d.Photos < 0 || d.Photos > 4 || d.Version < 0 {
		return false
	}
	if d.Position != nil && (*d.Position < 0 || *d.Position > 1000000) {
		return false
	}
	return strings.TrimSpace(d.Note) != "" || d.PlaceID != nil || d.PostID != nil || d.Photos > 0 || d.HasName
}
