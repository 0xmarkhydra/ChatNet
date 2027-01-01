package travel

import (
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// ValidText preserves the existing nonempty, rune-count and control rules.
func ValidText(value string, max int) bool {
	if !utf8.ValidString(value) {
		return false
	}
	n := utf8.RuneCountInString(value)
	return n > 0 && n <= max && strings.IndexFunc(value, unicode.IsControl) < 0
}

// ValidNote admits line breaks and tabs but requires non-whitespace text.
func ValidNote(content string) bool {
	if !utf8.ValidString(content) {
		return false
	}
	n := utf8.RuneCountInString(content)
	return n >= 1 && n <= 2000 && strings.TrimSpace(content) != "" &&
		strings.IndexFunc(content, func(r rune) bool {
			return unicode.IsControl(r) && r != '\n' && r != '\r' && r != '\t'
		}) < 0
}

// ValidTrip checks the existing trip text, calendar and companion rules.
func ValidTrip(title, destination, startDate, endDate string, current, lookingForCompanion bool) bool {
	a, e1 := time.Parse(time.DateOnly, startDate)
	b, e2 := time.Parse(time.DateOnly, endDate)
	return ValidText(title, 120) && ValidText(destination, 160) && e1 == nil && e2 == nil && a.Year() >= 1900 && b.Year() <= 2100 && !b.Before(a) && (!lookingForCompanion || current)
}
