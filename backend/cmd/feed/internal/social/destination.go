// Package social contains pure post destination and topic rules for Feed.
package social

import (
	"errors"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Topic communities are public post collections, independent of chat groups.
func cleanTopic(value string) string {
	return strings.Join(strings.Fields(strings.TrimLeft(strings.TrimSpace(value), "# \t")), " ")
}
func NormalizeTopic(value string) string { return strings.ToLower(cleanTopic(value)) }

// ValidTopic also accepts the empty discovery filter.
func ValidTopic(value string) bool {
	if utf8.RuneCountInString(value) > 80 {
		return false
	}
	for _, r := range value {
		if unicode.IsControl(r) {
			return false
		}
	}
	return true
}

const maxPostTopics = 5

func NormalizeTopics(raw []string) ([]string, []string, bool) {
	names, keys := []string{}, []string{}
	if len(raw) > maxPostTopics {
		return nil, nil, false
	}
	seen := map[string]bool{}
	for _, value := range raw {
		name := cleanTopic(value)
		key := NormalizeTopic(name)
		if name == "" || key == "" || !ValidTopic(name) || !ValidTopic(key) {
			return nil, nil, false
		}
		if seen[key] {
			continue
		}
		seen[key] = true
		names = append(names, name)
		keys = append(keys, key)
	}
	return names, keys, true
}

func ValidVisibility(s string) bool { return s == "public" || s == "friends" || s == "private" }
func ValidBackground(s string) bool {
	switch s {
	case "", "violet", "blue", "sunset", "mint", "night":
		return true
	}
	return false
}

type PostDestination struct {
	TopicNames []string
	TopicKeys  []string
	Visibility string
}

// NormalizePostDestination validates and canonicalizes the post destination.
func NormalizePostDestination(topics []string, legacyTopic, visibility, background string, communityID *int64) (PostDestination, error) {
	if topics == nil && legacyTopic != "" {
		topics = []string{legacyTopic}
	}
	names, keys, ok := NormalizeTopics(topics)
	if !ok || (len(names) > 0 && communityID != nil) {
		return PostDestination{}, errors.New("invalid topics: maximum 5 topics, 80 characters each")
	}
	if visibility == "" {
		visibility = "public"
	}
	if !ValidVisibility(visibility) || !ValidBackground(background) {
		return PostDestination{}, errors.New("invalid post visibility or background")
	}
	if len(keys) > 0 && visibility != "public" {
		return PostDestination{}, errors.New("topic posts must be public")
	}
	if communityID != nil {
		if *communityID <= 0 {
			return PostDestination{}, errors.New("invalid community id")
		}
		visibility = "private"
	}
	return PostDestination{TopicNames: names, TopicKeys: keys, Visibility: visibility}, nil
}
