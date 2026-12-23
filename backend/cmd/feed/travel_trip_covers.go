package main

import (
	"context"
	"encoding/json"
	"errors"
	"slices"

	"chatnet/internal/mediax"
)

var tripCoverPresets = []string{"coast", "heritage", "highlands"}

type travelTripCover struct {
	Preset string `json:"preset,omitempty"`
	URL    string `json:"url,omitempty"`
}

type storedTripCover struct {
	Preset string             `json:"preset,omitempty"`
	Image  *mediax.Attachment `json:"image,omitempty"`
}

type travelTripWrite struct {
	travelTrip
	CoverPreset *string                 `json:"coverPreset,omitempty"`
	CoverImage  *mediax.AttachmentInput `json:"coverImage,omitempty"`
	ClearCover  bool                    `json:"clearCover,omitempty"`
}

var errInvalidTripCover = errors.New("invalid trip cover")

// Omitted fields preserve the existing cover for older clients.
func (s *server) tripCoverWrite(ctx context.Context, userID int64, in travelTripWrite) ([]byte, bool, error) {
	n := 0
	if in.CoverPreset != nil {
		n++
	}
	if in.CoverImage != nil {
		n++
	}
	if in.ClearCover {
		n++
	}
	if n > 1 {
		return nil, false, errInvalidTripCover
	}
	if n == 0 {
		return nil, false, nil
	}
	if in.ClearCover {
		return nil, true, nil
	}

	var cover storedTripCover
	if in.CoverPreset != nil {
		if !slices.Contains(tripCoverPresets, *in.CoverPreset) {
			return nil, false, errInvalidTripCover
		}
		cover.Preset = *in.CoverPreset
	} else {
		items, err := mediax.ValidateAttachments(ctx, s.storage, "feed", userID,
			[]mediax.AttachmentInput{*in.CoverImage}, 1)
		if err != nil || len(items) != 1 || items[0].Kind != "image" {
			return nil, false, errInvalidTripCover
		}
		items[0].URL = ""
		cover.Image = &items[0]
	}
	raw, err := json.Marshal(cover)
	return raw, true, err
}

func (s *server) tripCoverRead(userID int64, raw []byte) *travelTripCover {
	if len(raw) == 0 {
		return nil
	}
	var c storedTripCover
	if json.Unmarshal(raw, &c) != nil {
		return nil
	}
	if c.Image == nil && slices.Contains(tripCoverPresets, c.Preset) {
		return &travelTripCover{Preset: c.Preset}
	}
	if c.Preset != "" || c.Image == nil || c.Image.Kind != "image" ||
		s.storage == nil || !s.storage.Owns(c.Image.StorageRef, "feed", userID) {
		return nil
	}
	c.Image.URL = ""
	mediax.SignAttachment(s.storage, c.Image)
	if c.Image.URL == "" {
		return nil
	}
	return &travelTripCover{URL: c.Image.URL}
}
