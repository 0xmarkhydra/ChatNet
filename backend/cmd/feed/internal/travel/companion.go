package travel

import "strings"

const maxCompanionNames = 20

// CompanionNames normalizes the first valid comma-separated companion names.
// Preserve their order and duplicates, including the existing non-nil empty result.
func CompanionNames(raw string) []string {
	names := []string{}
	for {
		name, rest, more := strings.Cut(raw, ",")
		name = strings.ToLower(strings.TrimSpace(name))
		if ValidText(name, 64) {
			names = append(names, name)
			if len(names) == maxCompanionNames {
				break
			}
		}
		if !more {
			break
		}
		raw = rest
	}
	return names
}
