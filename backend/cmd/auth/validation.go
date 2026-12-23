package main

import (
	"regexp"
	"strings"
)

const maxPasswordLength = 72 // bcrypt accepts at most 72 bytes, not 72 Unicode characters.

var (
	emailRE = regexp.MustCompile(`^[^\s@]+@[^\s@]+\.[^\s@]+$`)
	codeRE  = regexp.MustCompile(`^[0-9]{6}$`)
	tokenRE = regexp.MustCompile(`^[A-Za-z0-9_-]{24,128}$`)
)

func validEmail(value string) bool {
	return len(value) <= 254 && emailRE.MatchString(value)
}

func validUsername(value string) bool {
	for _, r := range value {
		switch {
		case r >= 'a' && r <= 'z':
		case r >= '0' && r <= '9':
		case r == '.', r == '_', r == '-':
		default:
			return false
		}
	}
	return true
}

func maskEmail(email string) string {
	parts := strings.SplitN(email, "@", 2)
	if len(parts) != 2 || parts[0] == "" {
		return email
	}
	local := parts[0]
	if len(local) == 1 {
		local = local[:1] + "***"
	} else {
		maskLen := len(local) - 1
		if maskLen > 6 {
			maskLen = 6
		}
		local = local[:1] + strings.Repeat("*", maskLen)
	}
	return local + "@" + parts[1]
}
