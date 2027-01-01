package profile

import (
	"unicode"
	"unicode/utf8"
)

// ValidNote validates note text and the requested visibility value, not viewer authorization.
func ValidNote(content, visibility string) bool {
	if !utf8.ValidString(content) || utf8.RuneCountInString(content) < 1 || utf8.RuneCountInString(content) > 60 {
		return false
	}
	for _, r := range content {
		if unicode.IsControl(r) && r != '\n' {
			return false
		}
	}
	return visibility == "public" || visibility == "friends" || visibility == "private"
}
