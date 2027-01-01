package marketplace

import (
	"unicode"
	"unicode/utf8"
)

// ValidCategory accepts the marketplace's supported product categories.
func ValidCategory(v string) bool {
	switch v {
	case "electronics", "esim_tickets", "home", "fashion", "sports", "other":
		return true
	}
	return false
}

// ValidCondition accepts the supported product conditions.
func ValidCondition(v string) bool {
	switch v {
	case "unspecified", "new", "like_new", "used":
		return true
	}
	return false
}

// ValidArea accepts an optional city or district name.
func ValidArea(v string) bool {
	if v == "" {
		return true
	}
	if !utf8.ValidString(v) || utf8.RuneCountInString(v) > 80 {
		return false
	}
	letters := false
	for _, r := range v {
		if unicode.IsLetter(r) {
			letters = true
			continue
		}
		if unicode.IsDigit(r) || r == ' ' || r == '.' || r == '-' || r == '\'' || r == '’' {
			continue
		}
		return false
	}
	return letters
}
