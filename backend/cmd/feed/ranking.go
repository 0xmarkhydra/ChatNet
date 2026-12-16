package main

import (
	"sort"
	"time"
)

const freshFeedWindow = 24 * time.Hour

// Each chronological page owns a disjoint range of order keys. Assign those
// keys by relevance, leaving the wire order and before cursor unchanged.
// Later pages cannot displace a card the reader has already passed.
func assignRecommendationOrder(posts []post) {
	assignRecommendationOrderAt(posts, time.Now())
}

func assignRecommendationOrderAt(posts []post, now time.Time) {
	if len(posts) == 0 || posts[0].RecommendationScore == nil {
		return
	}
	cutoff := now.Add(-freshFeedWindow)
	fresh := func(p post) bool { return p.viewerFriend && !p.CreatedAt.Before(cutoff) }
	order := make([]int, len(posts))
	for i := range posts {
		order[i] = i
	}
	sort.SliceStable(order, func(i, j int) bool {
		a, b := posts[order[i]], posts[order[j]]
		if fresh(a) != fresh(b) {
			return fresh(a)
		}
		if fresh(a) {
			if !a.CreatedAt.Equal(b.CreatedAt) {
				return a.CreatedAt.After(b.CreatedAt)
			}
			return a.ID > b.ID
		}
		return *a.RecommendationScore > *b.RecommendationScore
	})
	for i := range order {
		// Apply author diversity only outside the prioritized fresh-friend group.
		if i > 0 && !fresh(posts[order[i]]) && !fresh(posts[order[i-1]]) && posts[order[i]].Author == posts[order[i-1]].Author {
			for j := i + 1; j < len(order); j++ {
				if posts[order[j]].Author != posts[order[i-1]].Author {
					next := order[j]
					copy(order[i+1:j+1], order[i:j])
					order[i] = next
					break
				}
			}
		}
		posts[order[i]].RecommendationOrder = posts[i].ID
	}
}
