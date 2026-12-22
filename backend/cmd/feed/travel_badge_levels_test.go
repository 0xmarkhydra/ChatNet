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
			// The grid must be finer than the smallest radius, 0.5 km.
			sites := map[string]bool{}
			for lat := 8.0; lat < 23.6; lat += 0.006 {
				for lon := 103.0; lon < 109.6; lon += 0.006 {
					sites[rule.evidence(travelBadgeCheckin{point: travelPoint{lon, lat}})] = true
				}
			}
			if len(sites)-1 < rule.goals[4] {
				t.Errorf("%s has %d sites for goal %s", rule.code, len(sites)-1, strconv.Itoa(rule.goals[4]))
			}
		}
	}
}
