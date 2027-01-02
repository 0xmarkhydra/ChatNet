package travel

import (
	"strings"
	"time"
	"unicode"
	"unicode/utf8"
)

// ValidText preserves the existing nonempty, rune-count and control rules.
func ValidText(value string, max int) bool {
	return ValidTextRange(value, 1, max)
}

// ValidTextRange is the shared inclusive rune-count rule, including
// optional fields whose minimum is zero.
func ValidTextRange(value string, min, max int) bool {
	if !utf8.ValidString(value) {
		return false
	}
	n := utf8.RuneCountInString(value)
	return n >= min && n <= max && strings.IndexFunc(value, unicode.IsControl) < 0
}

// ValidNote admits line breaks and tabs but requires non-whitespace text.
func ValidNote(content string) bool {
	if strings.TrimSpace(content) == "" {
		return false
	}
	n := 0
	for i, r := range content {
		if r == utf8.RuneError {
			_, size := utf8.DecodeRuneInString(content[i:])
			if size == 1 {
				return false
			}
		}
		n++
		if n > 2000 || (unicode.IsControl(r) && r != '\n' && r != '\r' && r != '\t') {
			return false
		}
	}
	return n > 0
}

// ValidTrip checks the existing trip text, calendar and companion rules.
func ValidTrip(title, destination, startDate, endDate string, current, lookingForCompanion bool) bool {
	a, e1 := time.Parse(time.DateOnly, startDate)
	b, e2 := time.Parse(time.DateOnly, endDate)
	return ValidText(title, 120) && ValidText(destination, 160) && e1 == nil && e2 == nil && a.Year() >= 1900 && b.Year() <= 2100 && !b.Before(a) && (!lookingForCompanion || current)
}
