package travel

import (
	"sort"
	"time"
)

// Badge represents an XP reward from verified visits. Sovo design page 07b: six travel badges, each worth XP by rarity. Progress
// is derived from the same verified check-ins as the passport counts, so no
// badge state is stored except the owner's pinned choice.
type Badge struct {
	ID         string     `json:"id"`
	Rarity     string     `json:"rarity"`
	XP         int        `json:"xp"`
	Current    int        `json:"current"`
	Target     int        `json:"target"`
	Unlocked   bool       `json:"unlocked"`
	UnlockedAt *time.Time `json:"unlockedAt,omitempty"`
	// RulePending marks a badge whose earning rule is not approved yet; it
	// is shown as coming soon and never unlocks. No badge uses it today.
	RulePending bool `json:"rulePending,omitempty"`
}

// Level is the XP progression exposed in the passport summary.
type Level struct {
	XP        int `json:"xp"`
	Level     int `json:"level"`
	LevelAt   int `json:"levelAt"`
	NextLevel int `json:"nextLevelAt,omitempty"`
}

const (
	badgeDeparture     = "departure"
	badgeCrossVietnam  = "cross_vietnam"
	badgeEastAsia      = "east_asia"
	badgeTenCountries  = "ten_countries"
	badgeLocalFood     = "local_food"
	badgeGlobalExplore = "global_explorer"
)

var badgeOrder = []string{badgeDeparture, badgeCrossVietnam, badgeEastAsia, badgeTenCountries, badgeLocalFood, badgeGlobalExplore}

// East Asia as in the design sample (JP · KR · TW) plus the rest of the
// region. TW resolves under CN in the bundled boundaries but stays listed for
// operator-supplied data.
var eastAsiaCountries = map[string]bool{"CN": true, "HK": true, "JP": true, "KP": true, "KR": true, "MN": true, "MO": true, "TW": true}

// FoodTarget is the number of eligible check-ins required for the local food badge.
const FoodTarget = 15

// Level thresholds from the XP meter: Lv.1 Đồng 500 … Lv.5 Kim cương 5000.
var levelThresholds = []int{500, 1200, 2000, 3000, 5000}

// ValidBadgeID reports whether the identifier belongs to the six design badges.
func ValidBadgeID(id string) bool {
	for _, b := range badgeOrder {
		if b == id {
			return true
		}
	}
	return false
}

// sortedVisitTimes copies and sorts visits only when a badge can unlock.
func sortedVisitTimes(visits []Visit, minCount int) []time.Time {
	if minCount < 1 || len(visits) < minCount {
		return nil
	}
	times := make([]time.Time, len(visits))
	for i, v := range visits {
		times[i] = v.FirstVisitedAt
	}
	sort.Slice(times, func(i, j int) bool { return times[i].Before(times[j]) })
	return times
}

func countBadge(id, rarity string, xp, count, target int, times []time.Time) Badge {
	b := Badge{ID: id, Rarity: rarity, XP: xp, Current: min(count, target), Target: target}
	if target > 0 && len(times) >= target {
		at := times[target-1]
		b.Unlocked, b.UnlockedAt = true, &at
	}
	return b
}

// BadgeProgress calculates the six design badges without mutating the visits.
func BadgeProgress(provinces, countries []Visit, foodPosts []time.Time) []Badge {
	var eastAsia []Visit
	for _, c := range countries {
		if eastAsiaCountries[c.Code] {
			eastAsia = append(eastAsia, c)
		}
	}
	// Three badges use the same country order; sort that copy once.
	countryTimes := sortedVisitTimes(countries, 1)
	return []Badge{
		countBadge(badgeDeparture, "common", 100, len(countries), 1, countryTimes),
		countBadge(badgeCrossVietnam, "rare", 250, len(provinces), 10, sortedVisitTimes(provinces, 10)),
		countBadge(badgeEastAsia, "epic", 500, len(eastAsia), 3, sortedVisitTimes(eastAsia, 3)),
		countBadge(badgeTenCountries, "epic", 500, len(countries), 10, countryTimes),
		foodBadge(foodPosts),
		countBadge(badgeGlobalExplore, "legendary", 1000, len(countries), 25, countryTimes),
	}
}

func foodBadge(posts []time.Time) Badge {
	b := Badge{ID: badgeLocalFood, Rarity: "rare", XP: 250, Current: min(len(posts), FoodTarget), Target: FoodTarget}
	if len(posts) >= FoodTarget {
		at := posts[FoodTarget-1]
		b.Unlocked, b.UnlockedAt = true, &at
	}
	return b
}

// LevelFor sums unlocked badge XP and applies the published level thresholds.
func LevelFor(badges []Badge) Level {
	out := Level{}
	for _, b := range badges {
		if b.Unlocked {
			out.XP += b.XP
		}
	}
	for i, at := range levelThresholds {
		if out.XP >= at {
			out.Level, out.LevelAt = i+1, at
		} else {
			out.NextLevel = at
			break
		}
	}
	return out
}

// LegacyBadgeIDs preserves the original passport badge identifiers and order.
// The caller supplies the current province catalog size rather than duplicating it.
func LegacyBadgeIDs(provinces, countries, trips, provinceTotal int) []string {
	out := []string{}
	if provinces > 0 || countries > 0 {
		out = append(out, "first_checkin")
	}
	if provinces >= 10 {
		out = append(out, "ten_provinces")
	}
	if provinces >= provinceTotal {
		out = append(out, "all_vietnam")
	}
	if countries >= 3 {
		out = append(out, "three_countries")
	}
	if trips >= 5 {
		out = append(out, "five_shared_trips")
	}
	return out
}
