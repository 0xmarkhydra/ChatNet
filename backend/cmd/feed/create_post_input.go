package main

import "errors"

type createPostDestination struct {
	topicNames []string
	topicKeys  []string
	visibility string
}

// Normalize the destination only after the decoded request has been hashed.
func normalizeCreatePostDestination(topics []string, legacyTopic, visibility, background string, communityID *int64) (createPostDestination, error) {
	if topics == nil && legacyTopic != "" {
		topics = []string{legacyTopic}
	}
	names, keys, ok := normalizeTopics(topics)
	if !ok || (len(names) > 0 && communityID != nil) {
		return createPostDestination{}, errors.New("invalid topics: maximum 5 topics, 80 characters each")
	}
	if visibility == "" {
		visibility = "public"
	}
	if !validVisibility(visibility) || !validBackground(background) {
		return createPostDestination{}, errors.New("invalid post visibility or background")
	}
	if len(keys) > 0 && visibility != "public" {
		return createPostDestination{}, errors.New("topic posts must be public")
	}
	if communityID != nil {
		if *communityID <= 0 {
			return createPostDestination{}, errors.New("invalid community id")
		}
		visibility = "private"
	}
	return createPostDestination{topicNames: names, topicKeys: keys, visibility: visibility}, nil
}
