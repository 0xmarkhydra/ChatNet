package main

import "sort"

// Each chronological page owns a disjoint range of order keys. Assign those
// keys by relevance, leaving the wire order and before cursor unchanged.
// Later pages cannot displace a card the reader has already passed.
func assignRecommendationOrder(posts []post) {
	if len(posts) == 0 || posts[0].RecommendationScore == nil {
		return
	}
	order := make([]int, len(posts))
	for i := range posts {
		order[i] = i
	}
	sort.SliceStable(order, func(i, j int) bool {
		return *posts[order[i]].RecommendationScore > *posts[order[j]].RecommendationScore
	})
	for i := range order {
		if i > 0 && posts[order[i]].Author == posts[order[i-1]].Author {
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
