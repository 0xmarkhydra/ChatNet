package main

import (
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestTravelBadgeRuleTable(t *testing.T) {
	provinces := map[string]bool{}
	for _, p := range travelProvinces {
		provinces[p.Code] = true
	}
	for _, code := range strings.Fields("01 37 38 40 42 44 46 48 51 52 66 56 68 75 79 22 31 33 82 86 91 92 96") {
		if !provinces[code] {
			t.Errorf("unknown province %s", code)
		}
	}
	seen := map[string]bool{}
	for _, rule := range travelBadgeRules {
		if seen[rule.code] || (rule.evidence == nil) != (rule.code == travelCompanionBadge) {
			t.Errorf("invalid rule %s", rule.code)
		}
		seen[rule.code] = true
		for i := range rule.goals {
			if rule.goals[i] < 1 || (i > 0 && rule.goals[i] <= rule.goals[i-1]) {
				t.Errorf("%s goals must increase: %v", rule.code, rule.goals)
			}
		}
	}
	if len(seen) != 30 {
		t.Fatalf("badges: %d", len(seen))
	}
}

func TestTravelBadgeEvidence(t *testing.T) {
	at := func(value string) time.Time {
		parsed, err := time.Parse(time.RFC3339, value)
		if err != nil {
			t.Fatal(err)
		}
		return parsed
	}
	noon := at("2026-12-10T12:00:00+07:00")
	nowhere := travelPoint{0, 0}
	for name, tc := range map[string]struct {
		checkin travelBadgeCheckin
		code    string
		want    bool
	}{
		"inside Hoan Kiem":         {travelBadgeCheckin{point: travelPoint{105.8520, 21.0290}, at: noon}, "turtle", true},
		"outside Hoan Kiem":        {travelBadgeCheckin{point: travelPoint{105.8750, 21.0289}, at: noon}, "turtle", false},
		"pho as a word":            {travelBadgeCheckin{point: nowhere, at: noon, text: "Sáng nay ăn PHỞ, ngon!"}, "pho", true},
		"pho hashtag":              {travelBadgeCheckin{point: nowhere, at: noon, text: "#phở"}, "pho", true},
		"street is not pho":        {travelBadgeCheckin{point: nowhere, at: noon, text: "đi dạo phố cổ, photo"}, "pho", false},
		"coffee without spaces":    {travelBadgeCheckin{point: nowhere, at: noon, text: "今天喝咖啡很好"}, "coffee", true},
		"banh mi":                  {travelBadgeCheckin{point: nowhere, at: noon, text: "Bánh mì Hội An"}, "banhmi", true},
		"Tet eve minus three days": {travelBadgeCheckin{point: nowhere, at: at("2026-02-14T00:10:00+07:00"), country: "VN"}, "tet", true},
		"before Tet window":        {travelBadgeCheckin{point: nowhere, at: at("2026-02-13T23:50:00+07:00"), country: "VN"}, "tet", false},
		"Tet abroad":               {travelBadgeCheckin{point: nowhere, at: at("2026-02-17T12:00:00+07:00"), country: "JP"}, "tet", false},
		"Tet without a known date": {travelBadgeCheckin{point: nowhere, at: at("2050-01-23T12:00:00+07:00"), country: "VN"}, "tet", false},
		"coastal sunrise in UTC":   {travelBadgeCheckin{point: nowhere, at: at("2026-12-09T22:30:00Z"), country: "VN", province: "56"}, "sunrise", true},
		"inland sunrise":           {travelBadgeCheckin{point: nowhere, at: at("2026-12-09T22:30:00Z"), country: "VN", province: "01"}, "sunrise", false},
		"coastal breakfast":        {travelBadgeCheckin{point: nowhere, at: at("2026-12-10T06:30:00+07:00"), country: "VN", province: "56"}, "sunrise", false},
		"Vietnam is not a trip":    {travelBadgeCheckin{point: nowhere, at: noon, country: "VN"}, "asean", false},
		"Thailand":                 {travelBadgeCheckin{point: nowhere, at: noon, country: "TH"}, "asean", true},
		"unresolved country":       {travelBadgeCheckin{point: nowhere, at: noon}, "europe", false},
		"short story":              {travelBadgeCheckin{point: nowhere, at: noon, storyLength: 199}, "story", false},
		"long story":               {travelBadgeCheckin{point: nowhere, at: noon, storyLength: 200}, "story", true},
		"photo":                    {travelBadgeCheckin{point: nowhere, at: noon, photo: true}, "moment", true},
	} {
		tally := travelBadgeTally{}
		tally.add(tc.checkin)
		if got := len(tally[tc.code]) == 1; got != tc.want {
			t.Errorf("%s: got %v", name, got)
		}
	}
}

func TestTravelBadgeLevels(t *testing.T) {
	tally := travelBadgeTally{}
	day := time.Date(2026, 12, 1, 5, 0, 0, 0, time.UTC)
	hoiAn := travelPoint{108.33, 15.879}
	for i := 0; i < 7; i++ {
		// Two check-ins on one day count once.
		for hour := 0; hour < 2; hour++ {
			tally.add(travelBadgeCheckin{postID: int64(i*2 + hour), point: hoiAn, at: day.AddDate(0, 0, i).Add(time.Duration(hour) * time.Hour)})
		}
	}
	find := func(levels []travelBadgeLevel, code string) *travelBadgeLevel {
		for i := range levels {
			if levels[i].Code == code {
				return &levels[i]
			}
		}
		return nil
	}
	owner := tally.levels(3, true)
	if got := find(owner, "hoian"); len(owner) != 30 || got.Value != 7 || got.Level != 3 {
		t.Fatalf("owner levels: %d %+v", len(owner), got)
	}
	if got := find(owner, "friends"); got.Value != 3 || got.Level != 2 {
		t.Fatalf("companions: %+v", got)
	}
	if visitor := tally.levels(0, false); len(visitor) != 1 || visitor[0].Code != "hoian" {
		t.Fatalf("visitors must only see earned badges: %+v", visitor)
	}
}

func TestTravelBadgeMaximumLevelIsReachable(t *testing.T) {
	for _, rule := range travelBadgeRules {
		switch rule.code {
		case "asean", "silk", "europe", "train":
			units := map[string]bool{}
			for a := 'A'; a <= 'Z'; a++ {
				for b := 'A'; b <= 'Z'; b++ {
					units[rule.evidence(travelBadgeCheckin{country: string(a) + string(b)})] = true
				}
			}
			for _, p := range travelProvinces {
				units[rule.evidence(travelBadgeCheckin{province: p.Code})] = true
			}
			if len(units)-1 < rule.goals[4] {
				t.Errorf("%s has %d regions", rule.code, len(units)-1)
			}
		case "terrace", "cham", "nonla", "drum", "pass", "lighthouse", "peak", "green":
			// Preserve the original fine grid, but try a sparse subset first.
			// If it cannot prove reachability, scan the full grid.
			sites := map[string]bool{}
			for _, stride := range []int{8, 1} {
			grid:
				for y, lat := 0, 8.0; lat < 23.6; y, lat = y+1, lat+0.006 {
					if y%stride != 0 {
						continue
					}
					for x, lon := 0, 103.0; lon < 109.6; x, lon = x+1, lon+0.006 {
						if x%stride != 0 {
							continue
						}
						if unit := rule.evidence(travelBadgeCheckin{point: travelPoint{lon, lat}}); unit != "" {
							sites[unit] = true
						}
						if len(sites) >= rule.goals[4] {
							break grid
						}
					}
				}
				if len(sites) >= rule.goals[4] {
					break
				}
			}
			if len(sites) < rule.goals[4] {
				t.Errorf("%s has %d sites for goal %s", rule.code, len(sites), strconv.Itoa(rule.goals[4]))
			}
		}
	}
}

func TestTravelBadgeLevelBoundaryMatrix(t *testing.T) {
	// Product thresholds, independent of the rule table. Every progress
	// boundary is checked even when two adjacent levels differ by one unit.
	remote := [5]int{1, 2, 3, 5, 8}
	city := [5]int{1, 3, 7, 15, 30}
	food := [5]int{1, 5, 15, 30, 60}
	goals := map[string][5]int{
		"halong": remote, "lungcu": remote, "cave": remote, "market": remote,
		"turtle": city, "hue": city, "hoian": city, "dragon": city, "benthanh": city, "sunrise": city,
		"pho": food, "coffee": food, "banhmi": food,
		"terrace": {1, 2, 3, 4, 5}, "nonla": {1, 2, 3, 4, 5}, "drum": {1, 2, 3, 4, 5},
		"cham": {1, 2, 3, 5, 7}, "pass": {1, 2, 3, 5, 7},
		"lighthouse": remote, "peak": remote,
		"tet": {1, 3, 6, 10, 15}, "train": {2, 5, 8, 12, 15},
		"camp": {1, 3, 6, 10, 20}, "asean": {1, 3, 5, 7, 10},
		"silk": {1, 3, 5, 8, 12}, "europe": {1, 3, 6, 12, 20},
		"story": {1, 5, 15, 40, 100}, "moment": {1, 10, 30, 80, 200},
		"friends": {1, 3, 6, 12, 25}, "green": {1, 3, 5, 7, 10},
	}
	// Run in catalogue order so test names and failures are reproducible.
	for _, rule := range travelBadgeRules {
		expected, ok := goals[rule.code]
		if !ok || expected != rule.goals {
			t.Fatalf("unexpected thresholds for %s: %v", rule.code, rule.goals)
		}
		t.Run(rule.code, func(t *testing.T) {
			values := map[int]bool{0: true}
			for _, goal := range expected {
				values[goal-1], values[goal], values[goal+1] = true, true, true
			}
			for count := 0; count <= expected[4]+1; count++ {
				if !values[count] {
					continue
				}
				units := map[string]struct{}{}
				for i := 0; i < count; i++ {
					units[strconv.Itoa(i)] = struct{}{}
				}
				tally := travelBadgeTally{}
				companions := 0
				if rule.code == "friends" {
					companions = count
				} else {
					tally[rule.code] = units
				}
				level := 0
				for _, goal := range expected {
					if count >= goal {
						level++
					}
				}
				want := travelBadgeLevel{Code: rule.code, Level: level, Value: count, Goals: expected}
				owner := tally.levels(companions, true)
				visitor := tally.levels(companions, false)
				if len(owner) != len(goals) {
					t.Fatalf("count %d: owner catalogue length %d", count, len(owner))
				}
				for i, b := range owner {
					if b.Code != travelBadgeRules[i].code || b.Goals != goals[b.Code] {
						t.Fatalf("count %d: unexpected catalogue entry %+v", count, b)
					}
					if b.Code == rule.code {
						if b != want {
							t.Fatalf("count %d: got %+v, want %+v", count, b, want)
						}
					} else if b.Value != 0 || b.Level != 0 {
						t.Fatalf("count %d: unrelated badge changed: %+v", count, b)
					}
				}
				if level == 0 {
					if len(visitor) != 0 {
						t.Fatalf("count %d: visitor got %+v", count, visitor)
					}
				} else if len(visitor) != 1 || visitor[0] != want {
					t.Fatalf("count %d: visitor got %+v, want %+v", count, visitor, want)
				}
				if len(units) != count {
					t.Fatalf("count %d: progress calculation changed evidence", count)
				}
				for i := 0; i < count; i++ {
					if _, ok := units[strconv.Itoa(i)]; !ok {
						t.Fatalf("count %d: missing evidence %d", count, i)
					}
				}
			}
		})
	}
}

func legacyTetDayForTest(c travelBadgeCheckin) string {
	if c.country != "VN" {
		return ""
	}
	day := badgeDay(c)
	tet, err := time.Parse(time.DateOnly, tetDates[c.at.In(travelBadgeZone).Year()])
	if err != nil || day < tet.AddDate(0, 0, -3).Format(time.DateOnly) || day > tet.AddDate(0, 0, 6).Format(time.DateOnly) {
		return ""
	}
	return day
}

func TestTravelBadgeTetWindowParity(t *testing.T) {
	start := time.Date(2023, 1, 1, 0, 0, 0, 0, time.UTC)
	end := time.Date(2037, 1, 1, 0, 0, 0, 0, time.UTC)
	for day := start; day.Before(end); day = day.AddDate(0, 0, 1) {
		// Offsets deliberately bracket the ICT midnight across UTC years.
		for _, offset := range []time.Duration{0, 16*time.Hour + 59*time.Minute + 59*time.Second, 17 * time.Hour, 23*time.Hour + 59*time.Minute} {
			for _, country := range []string{"VN", "JP", ""} {
				c := travelBadgeCheckin{at: day.Add(offset), country: country}
				if got, want := tetDay(c), legacyTetDayForTest(c); got != want {
					t.Fatalf("%s %s: got %q, want %q", c.at, country, got, want)
				}
			}
		}
	}
}

func BenchmarkTravelBadgeTetWindow(b *testing.B) {
	rows := make([]travelBadgeCheckin, 10000)
	base := time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC)
	for i := range rows {
		country := "VN"
		if i%7 == 0 {
			country = "JP"
		}
		rows[i] = travelBadgeCheckin{at: base.Add(time.Duration(i) * 53 * time.Minute), country: country}
	}
	for _, size := range []int{100, 1000, 10000} {
		want := 0
		for _, c := range rows[:size] {
			if legacyTetDayForTest(c) != "" {
				want++
			}
		}
		b.Run(strconv.Itoa(size), func(b *testing.B) {
			for _, variant := range []struct {
				name string
				run  func(travelBadgeCheckin) string
			}{
				{"original_a", legacyTetDayForTest}, {"candidate_b", tetDay},
				{"candidate_c", tetDay}, {"original_d", legacyTetDayForTest},
			} {
				b.Run(variant.name, func(b *testing.B) {
					b.ReportAllocs()
					for b.Loop() {
						count := 0
						for _, c := range rows[:size] {
							if variant.run(c) != "" {
								count++
							}
						}
						if count != want {
							b.Fatal(count)
						}
					}
				})
			}
		})
	}
}
