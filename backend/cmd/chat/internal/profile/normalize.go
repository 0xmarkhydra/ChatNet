// Package profile contains pure profile-input normalization rules for Chat.
package profile

import (
	"errors"
	"strings"
	"unicode/utf8"
)

// NormalizeUsername canonicalizes and validates the existing username format.
func NormalizeUsername(value string) (string, error) {
	username := strings.ToLower(strings.TrimSpace(value))
	if len(username) < 3 || len(username) > 32 {
		return "", errors.New("username phải có từ 3 đến 32 ký tự")
	}
	for index, r := range username {
		allowed := r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '.' || r == '_' || r == '-'
		if !allowed {
			return "", errors.New("username chỉ gồm chữ thường, số, dấu chấm, gạch dưới hoặc gạch ngang")
		}
		if (index == 0 || index == len(username)-1) && (r == '.' || r == '_' || r == '-') {
			return "", errors.New("username phải bắt đầu và kết thúc bằng chữ hoặc số")
		}
	}
	return username, nil
}

// NormalizeDisplayName validates a trimmed display name.
func NormalizeDisplayName(value string) (string, error) {
	displayName := strings.TrimSpace(value)
	if !utf8.ValidString(displayName) || strings.ContainsAny(displayName, "\r\n\t") {
		return "", errors.New("tên hiển thị không hợp lệ")
	}
	length := utf8.RuneCountInString(displayName)
	if length < 1 || length > 100 {
		return "", errors.New("tên hiển thị phải có từ 1 đến 100 ký tự")
	}
	return displayName, nil
}

// NormalizeShortText validates an optional short profile field.
func NormalizeShortText(value string, max int, label string) (string, error) {
	value = strings.TrimSpace(value)
	if !utf8.ValidString(value) || strings.ContainsAny(value, "\r\n\t") || utf8.RuneCountInString(value) > max {
		return "", errors.New(label + " không hợp lệ hoặc quá dài")
	}
	for _, r := range value {
		if r < 32 || r == 127 {
			return "", errors.New(label + " chứa ký tự không hợp lệ")
		}
	}
	return value, nil
}
