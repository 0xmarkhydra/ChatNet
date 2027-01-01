package main

import (
	"slices"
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

func TestRankedFeedWireOrderAndCursor(t *testing.T) {
	now := time.Date(2026, 12, 16, 5, 0, 0, 0, time.UTC)
	high, low := 100, 1
	input := []post{
		{ID: 5, Author: "friend", CreatedAt: now.Add(-time.Hour), viewerFriend: true, RecommendationScore: &low},
		{ID: 100, Author: "stranger", CreatedAt: now.Add(-time.Minute), RecommendationScore: &high},
		{ID: 99, Author: "other", CreatedAt: now.Add(-time.Hour), RecommendationScore: &low},
	}
	ranked := rankFeedPage(input, now)
	if ranked[0].ID != 5 || ranked[1].ID != 100 || ranked[2].ID != 99 {
		t.Fatalf("unexpected rank: %+v", ranked)
	}
	cursor := rankedFeedCursor{at: now, priority: 0, id: 99}
	decoded, err := parseRankedFeedCursor(cursor.encode(), now.Add(time.Second))
	if err != nil || decoded.id != cursor.id || decoded.priority != cursor.priority || !decoded.at.Equal(now) {
		t.Fatalf("cursor round trip: %+v %v", decoded, err)
	}
	for _, invalid := range []string{"abc", "1:0:5", "1797397200000:2:1", "1797397200000:0:0"} {
		if _, err := parseRankedFeedCursor(invalid, now); err == nil {
			t.Fatalf("accepted invalid cursor %q", invalid)
		}
	}
}

func TestRankedFeedExhaustedAuthorSuffixPreservesOrder(t *testing.T) {
	now := time.Date(2026, 12, 31, 5, 0, 0, 0, time.UTC)
	score := 100
	posts := []post{
		{ID: 8, Author: "a", CreatedAt: now.Add(-time.Minute), viewerFriend: true, RecommendationScore: &score},
		{ID: 7, Author: "a", CreatedAt: now.Add(-time.Hour), viewerFriend: true, RecommendationScore: &score},
		{ID: 6, Author: "a", RecommendationScore: &score},
		{ID: 5, Author: "a", RecommendationScore: &score},
		{ID: 4, Author: "a", RecommendationScore: &score},
		{ID: 3, Author: "b", RecommendationScore: &score},
		{ID: 2, Author: "a", RecommendationScore: &score},
		{ID: 1, Author: "a", RecommendationScore: &score},
	}
	// Fresh friends keep their priority. Pull the lone distinct author
	// forward once, then preserve the stable suffix when no alternative exists.
	want := []int{0, 1, 2, 5, 3, 4, 6, 7}
	if got := rankedFeedIndices(posts, now); !slices.Equal(got, want) {
		t.Fatalf("rank order = %v; want %v", got, want)
	}
	ranked := rankFeedPage(posts, now)
	for idx, original := range want {
		if ranked[idx].ID != posts[original].ID {
			t.Fatalf("ranked post at %d = %d; want %d", idx, ranked[idx].ID, posts[original].ID)
		}
	}
}

func TestRankedFeedSameAuthorLargePageRetainsStableOrder(t *testing.T) {
	now := time.Date(2026, 12, 31, 5, 0, 0, 0, time.UTC)
	const count = 10000
	score := 10
	posts := make([]post, count)
	for i := range posts {
		posts[i] = post{ID: int64(count - i), Author: "same", RecommendationScore: &score}
	}
	got := rankedFeedIndices(posts, now)
	if len(got) != count {
		t.Fatalf("ranked %d posts; want %d", len(got), count)
	}
	for i, index := range got {
		if index != i || posts[i].ID != int64(count-i) {
			t.Fatalf("unstable or mutated row %d => %d", i, index)
		}
	}
}
