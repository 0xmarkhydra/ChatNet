package travel

import (
	"errors"
	"strings"
)

var (
	ErrPollPlaces   = errors.New("invalid poll places")
	ErrPollSettings = errors.New("invalid poll settings")
)

// NormalizePollDraft validates the places before the settings, matching the
// existing error precedence. The returned names are trimmed, ordered, and owned
// by the result; the input is not mutated.
func NormalizePollDraft(places []string, days int) ([]string, error) {
	normalized := make([]string, min(len(places), 4))
	seen := map[string]struct{}{}
	for i, place := range places {
		place = strings.TrimSpace(place)
		key := strings.ToLower(place)
		if _, duplicate := seen[key]; !ValidText(place, 80) || duplicate {
			return nil, ErrPollPlaces
		}
		seen[key] = struct{}{}
		if i < len(normalized) {
			normalized[i] = place
		}
	}
	if len(places) < 2 || len(places) > 4 || days < 1 || days > 14 {
		return nil, ErrPollSettings
	}
	return normalized, nil
}
