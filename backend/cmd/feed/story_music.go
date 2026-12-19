package main

import (
	"regexp"
	"strings"
	"unicode/utf8"
)

// Store a provider identifier and timing, not a client-controlled streaming URL.
type storyMusic struct {
	Provider string  `json:"provider"`
	TrackID  string  `json:"trackId"`
	Title    string  `json:"title"`
	Artist   string  `json:"artist"`
	Start    float64 `json:"start"`
	Duration float64 `json:"duration"`
}

var jamendoTrackID = regexp.MustCompile(`^[0-9]{1,20}$`)

func validStoryMusic(m *storyMusic) bool {
	if m == nil {
		return true
	}
	return m.Provider == "jamendo" && jamendoTrackID.MatchString(m.TrackID) &&
		strings.TrimSpace(m.Title) != "" && utf8.RuneCountInString(m.Title) <= 200 &&
		utf8.RuneCountInString(m.Artist) <= 200 &&
		!strings.ContainsRune(m.Title, 0) && !strings.ContainsRune(m.Artist, 0) &&
		m.Start >= 0 && m.Start <= 86400 &&
		m.Duration >= 1 && m.Duration <= 300 && m.Start+m.Duration <= 86400
}
