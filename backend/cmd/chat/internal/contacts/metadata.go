// Package contacts contains pure contact metadata rules for Chat.
package contacts

import (
	"strings"
	"unicode/utf8"
)

// NormalizeMetadata trims the nickname and note and checks their existing rune limits.
func NormalizeMetadata(nickname, note string) (string, string, bool) {
	nickname = strings.TrimSpace(nickname)
	note = strings.TrimSpace(note)
	if utf8.RuneCountInString(nickname) > 60 || utf8.RuneCountInString(note) > 1500 {
		return nickname, note, false
	}
	return nickname, note, true
}
