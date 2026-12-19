package main

import "testing"

func TestStoryMusicDuration(t *testing.T) {
	for _, tc := range []struct {
		duration float64
		valid    bool
	}{
		{0, false}, {0.9, false}, {1, true}, {5, true}, {15, true},
		{30, true}, {60, true}, {300, true}, {300.1, false},
	} {
		m := &storyMusic{Provider: "jamendo", TrackID: "123", Title: "test", Start: 10, Duration: tc.duration}
		if got := validStoryMusic(m); got != tc.valid {
			t.Errorf("duration %v: valid=%v, want %v", tc.duration, got, tc.valid)
		}
	}
	m := &storyMusic{Provider: "jamendo", TrackID: "123", Title: "test", Start: 86395, Duration: 30}
	if validStoryMusic(m) {
		t.Fatal("segment exceeds provider time bound")
	}
}
