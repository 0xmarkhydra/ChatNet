package main

import (
	"fmt"
	"sort"
	"strconv"
	"strings"
	"time"
)

const freshFeedWindow = 24 * time.Hour

// The ranked endpoint uses a stable time boundary and an opaque keyset cursor.
// Priority is selected before LIMIT, while IDs remain the pagination keys
// within each priority group.
type rankedFeedCursor struct {
	at       time.Time
	priority int
	id       int64
}

type rankedFeedPage struct {
	Posts      []post `json:"posts"`
	NextCursor string `json:"nextCursor,omitempty"`
}

func (c rankedFeedCursor) encode() string {
	return fmt.Sprintf("%d:%d:%d", c.at.UnixMilli(), c.priority, c.id)
}

func parseRankedFeedCursor(raw string, now time.Time) (rankedFeedCursor, error) {
	if raw == "" {
		return rankedFeedCursor{at: now.UTC().Truncate(time.Millisecond)}, nil
	}
	msRaw, rest, ok := strings.Cut(raw, ":")
	if !ok {
		return rankedFeedCursor{}, fmt.Errorf("invalid ranked feed cursor")
	}
	priorityRaw, idRaw, ok := strings.Cut(rest, ":")
	if !ok || strings.Contains(idRaw, ":") {
		return rankedFeedCursor{}, fmt.Errorf("invalid ranked feed cursor")
	}
	ms, e1 := strconv.ParseInt(msRaw, 10, 64)
	priority, e2 := strconv.Atoi(priorityRaw)
	id, e3 := strconv.ParseInt(idRaw, 10, 64)
	at := time.UnixMilli(ms).UTC()
	if e1 != nil || e2 != nil || e3 != nil || id <= 0 ||
		(priority != 0 && priority != 1) || at.After(now) || at.Before(now.Add(-7*24*time.Hour)) {
		return rankedFeedCursor{}, fmt.Errorf("invalid or expired ranked feed cursor")
	}
	return rankedFeedCursor{at: at, priority: priority, id: id}, nil
}

func freshFriendAt(p post, now time.Time) bool {
	return p.viewerFriend && !p.CreatedAt.Before(now.Add(-freshFeedWindow)) && !p.CreatedAt.After(now)
}

func rankedFeedIndices(posts []post, now time.Time) []int {
	order := make([]int, len(posts))
	for i := range posts {
		order[i] = i
	}
	score := func(p post) int {
		if p.RecommendationScore == nil {
			return 0
		}
		return *p.RecommendationScore
	}
	fresh := func(p post) bool { return freshFriendAt(p, now) }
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
		return score(a) > score(b)
	})
	for i := range order {
		// Keep author diversity outside the recent-friend priority group.
		if i > 0 && !fresh(posts[order[i]]) && !fresh(posts[order[i-1]]) && posts[order[i]].Author == posts[order[i-1]].Author {
			j := i + 1
			for j < len(order) && posts[order[j]].Author == posts[order[i-1]].Author {
				j++
			}
			if j == len(order) {
				// The remaining suffix has only this author; no later swap is possible.
				break
			}
			next := order[j]
			copy(order[i+1:j+1], order[i:j])
			order[i] = next
		}
	}
	return order
}

// Legacy clients keep chronological wire order and receive server rank slots.
func assignRecommendationOrder(posts []post) {
	assignRecommendationOrderAt(posts, time.Now())
}

func assignRecommendationOrderAt(posts []post, now time.Time) {
	if len(posts) == 0 || posts[0].RecommendationScore == nil {
		return
	}
	for i, index := range rankedFeedIndices(posts, now) {
		posts[index].RecommendationOrder = posts[i].ID
	}
}

// New clients receive the final ranked order directly, not rank inputs.
func rankFeedPage(posts []post, now time.Time) []post {
	ranked := make([]post, 0, len(posts))
	for _, index := range rankedFeedIndices(posts, now) {
		ranked = append(ranked, posts[index])
	}
	return ranked
}
