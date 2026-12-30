package httpx

import (
	"encoding/base64"
	"encoding/json"
	"errors"
	"strings"
	"time"
)

const cursorLifetime = 7 * 24 * time.Hour

var (
	ErrInvalidCursor = errors.New("invalid cursor")
	ErrExpiredCursor = errors.New("expired cursor")
)

// Cursor identifies the last row in a stable (sort time, ID) keyset.
type Cursor struct {
	Scope    string    `json:"s"`
	SortTime time.Time `json:"t"`
	ID       int64     `json:"i"`
	IssuedAt time.Time `json:"a"`
}

func (c Cursor) Encode() string {
	raw, _ := json.Marshal(c)
	return base64.RawURLEncoding.EncodeToString(raw)
}

func ParseCursor(raw, scope string, now time.Time) (Cursor, error) {
	var cursor Cursor
	if len(raw) > 512 {
		return cursor, ErrInvalidCursor
	}
	data, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil || !DecodeStrictJSON(strings.NewReader(string(data)), &cursor) || cursor.Scope != scope ||
		cursor.ID < 1 || cursor.ID > 1<<53-1 || cursor.SortTime.IsZero() || cursor.IssuedAt.IsZero() || cursor.IssuedAt.After(now) {
		return Cursor{}, ErrInvalidCursor
	}
	if now.Sub(cursor.IssuedAt) > cursorLifetime {
		return Cursor{}, ErrExpiredCursor
	}
	return cursor, nil
}
