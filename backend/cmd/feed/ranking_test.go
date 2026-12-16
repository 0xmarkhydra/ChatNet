package main

import (
	"testing"
	"time"
)

func TestRankedFeedFreshFriendsFirst(t *testing.T) {
	now := time.Date(2026, 12, 16, 5, 0, 0, 0, time.UTC)
	low, high, medium := 1, 100, 50
	posts := []post{
		{ID: 9, Author: "c", CreatedAt: now.Add(-time.Minute), RecommendationScore: &high},
		{ID: 8, Author: "a", CreatedAt: now.Add(-time.Hour), RecommendationScore: &low, viewerFriend: true},
		{ID: 7, Author: "a", CreatedAt: now.Add(-24 * time.Hour), RecommendationScore: &low, viewerFriend: true},
		{ID: 6, Author: "a", CreatedAt: now.Add(-25 * time.Hour), RecommendationScore: &medium, viewerFriend: true},
		{ID: 5, Author: "b", CreatedAt: now.Add(-48 * time.Hour), RecommendationScore: &high},
		{ID: 4, Author: "c", CreatedAt: now.Add(-72 * time.Hour), RecommendationScore: &medium},
	}
	assignRecommendationOrderAt(posts, now)
	// Only recent accepted friends bypass relevance, even from the same author.
	// New strangers and older friends retain normal relevance ranking.
	want := []int64{7, 9, 8, 5, 6, 4}
	for i, p := range posts {
		if p.ID != int64(9-i) || p.RecommendationOrder != want[i] {
			t.Fatalf("post %d: id=%d order=%d, want order=%d", i, p.ID, p.RecommendationOrder, want[i])
		}
	}
}
