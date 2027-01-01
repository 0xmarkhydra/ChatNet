package main

import (
	"math"
	"strconv"
	"strings"
	"testing"
	"time"
	"unicode"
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

func legacyBadgeCodeForTest(codes, code string) string {
	if code == "" || !strings.Contains(" "+codes+" ", " "+code+" ") {
		return ""
	}
	return code
}

type badgeRegionComparison struct {
	name         string
	old, current func(travelBadgeCheckin) string
}

func badgeRegionComparisons(tb testing.TB) []badgeRegionComparison {
	tb.Helper()
	result := []badgeRegionComparison{}
	for _, row := range []struct {
		name, codes string
		province    bool
	}{
		{"train", "01 37 38 40 42 44 46 48 51 52 66 56 68 75 79", true},
		{"asean", "BN KH ID LA MY MM PH SG TH TL", false},
		{"silk", "CN HK MO TW JP KR KP MN IN NP BT BD LK MV PK AF KZ KG TJ TM UZ IR IQ SY LB JO IL PS SA YE OM AE QA BH KW TR GE AM AZ", false},
		{"europe", "AL AD AT BY BE BA BG HR CY CZ DK EE FI FR DE GR HU IS IE IT LV LI LT LU MT MD MC ME NL MK NO PL PT RO RU SM RS SK SI ES SE CH UA GB VA XK", false},
		{"sunrise", "", true},
	} {
		var current func(travelBadgeCheckin) string
		for _, rule := range travelBadgeRules {
			if rule.code == row.name {
				current = rule.evidence
				break
			}
		}
		if current == nil {
			tb.Fatalf("missing rule %s", row.name)
		}
		var old func(travelBadgeCheckin) string
		switch {
		case row.name == "sunrise":
			// Match the original literal argument, including its compiler optimizations.
			old = func(c travelBadgeCheckin) string {
				if legacyBadgeCodeForTest("22 31 33 37 38 40 42 44 46 48 51 52 66 56 68 79 82 86 91 92 96", c.province) == "" {
					return ""
				}
				at := c.at.In(travelBadgeZone)
				minute := at.Hour()*60 + at.Minute()
				if minute < 4*60+30 || minute >= 6*60+30 {
					return ""
				}
				return badgeDay(c)
			}
		case row.province:
			old = func(c travelBadgeCheckin) string { return legacyBadgeCodeForTest(row.codes, c.province) }
		default:
			old = func(c travelBadgeCheckin) string { return legacyBadgeCodeForTest(row.codes, c.country) }
		}
		result = append(result, badgeRegionComparison{row.name, old, current})
	}
	return result
}

func TestTravelBadgeRegionMatchingParity(t *testing.T) {
	codes := []string{"", " ", " 01", "01 ", "01 37", "CN HK", "jp", "J", "JPN", "01\t37", "01\n37", "未知", "00", "999"}
	for a := 'A'; a <= 'Z'; a++ {
		for b := 'A'; b <= 'Z'; b++ {
			codes = append(codes, string([]rune{a, b}))
		}
	}
	for i := 0; i < 100; i++ {
		codes = append(codes, string([]byte{byte('0' + i/10), byte('0' + i%10)}))
	}
	for _, rule := range badgeRegionComparisons(t) {
		for _, code := range codes {
			for _, minute := range []int{269, 270, 389, 390, 720} {
				c := travelBadgeCheckin{country: code, province: code, at: time.Date(2027, 1, 1, 0, minute, 0, 0, travelBadgeZone)}
				if got, want := rule.current(c), rule.old(c); got != want {
					t.Fatalf("%s %q %s: got %q, want %q", rule.name, code, c.at, got, want)
				}
			}
		}
	}
}

func BenchmarkTravelBadgeRegionMatching(b *testing.B) {
	rules := badgeRegionComparisons(b)
	rows := make([]travelBadgeCheckin, 10000)
	countries := []string{"VN", "JP", "TH", "FR", "US", "CN", "", "KH"}
	provinces := []string{"01", "22", "56", "79", "", "96", "37", "00"}
	for i := range rows {
		rows[i] = travelBadgeCheckin{country: countries[i%len(countries)], province: provinces[(i/3)%len(provinces)], at: time.Date(2027, 1, 1, 0, i*37, 0, 0, travelBadgeZone)}
	}
	for _, size := range []int{100, 1000, 10000} {
		b.Run(strconv.Itoa(size), func(b *testing.B) {
			want := 0
			for _, c := range rows[:size] {
				for _, rule := range rules {
					if rule.old(c) != "" {
						want++
					}
				}
			}
			for _, variant := range []struct {
				name     string
				original bool
			}{
				{"original_a", true}, {"candidate_b", false}, {"candidate_c", false}, {"original_d", true},
			} {
				b.Run(variant.name, func(b *testing.B) {
					fns := make([]func(travelBadgeCheckin) string, len(rules))
					for i, rule := range rules {
						fns[i] = rule.current
						if variant.original {
							fns[i] = rule.old
						}
					}
					b.ReportAllocs()
					for b.Loop() {
						count := 0
						for _, c := range rows[:size] {
							for _, fn := range fns {
								if fn(c) != "" {
									count++
								}
							}
						}
						if count != want {
							b.Fatalf("got %d, want %d", count, want)
						}
					}
				})
			}
		})
	}
}

func legacyBadgeWordsForTest(text string) string {
	return " " + strings.Join(strings.FieldsFunc(strings.ToLower(text), func(r rune) bool {
		return !unicode.IsLetter(r) && !unicode.IsNumber(r) && !unicode.IsMark(r)
	}), " ") + " "
}

func TestTravelBadgeWordsParity(t *testing.T) {
	check := func(text string) {
		t.Helper()
		if got, want := badgeWords(text), legacyBadgeWordsForTest(text); got != want {
			t.Fatalf("%q: got %q, want %q", text, got, want)
		}
	}
	parts := []string{"", "PHỞ", "phố", "#cà phê!", "CAFE", "BÁNH MÌ", "Cắm trại", "a\u0301", "\u0301", "旅行", "コーヒー", "커피", "١٢", "²", "İ", "K", "ẞ", "𐐀", "🎉", "\u200d", " ", "\n", "\r\t", "-", "\x00", "\xff", "\xc0\xaf", "\xef\xbf\xbd"}
	for _, a := range parts {
		for _, separator := range []string{"", " ", "--", "🎉", "\n"} {
			for _, b := range parts {
				check(a + separator + b)
			}
		}
	}
	for r := rune(0); r <= unicode.MaxRune; r++ {
		// Cover all scalar values that might form words or change with case conversion.
		if unicode.IsLetter(r) || unicode.IsNumber(r) || unicode.IsMark(r) || unicode.ToLower(r) != r {
			check("A-" + string(r) + "-Z")
		}
	}
	check(strings.Repeat("! ", 1000))
	check(strings.Repeat("phở CAfé 旅 123 🎉 ", 100))
}

func BenchmarkTravelBadgeWords(b *testing.B) {
	for _, item := range []struct{ name, text string }{
		{"empty", ""},
		{"short_lower", "pho"},
		{"short_mixed", "Ăn PHỞ! Cà phê"},
		{"long_ascii", strings.Repeat("Travel coffee, PHO; camping 123! ", 50)},
		{"long_unicode", strings.Repeat("Phở CÀ PHÊ, 旅行! 커피; Bánh mì 🎉 ", 50)},
		{"few_words", "pho" + strings.Repeat("! ", 900)},
		{"no_words", strings.Repeat("! 🎉 ", 400)},
	} {
		b.Run(item.name, func(b *testing.B) {
			want := legacyBadgeWordsForTest(item.text)
			for _, variant := range []struct {
				name string
				run  func(string) string
			}{
				{"original_a", legacyBadgeWordsForTest}, {"candidate_b", badgeWords}, {"candidate_c", badgeWords}, {"original_d", legacyBadgeWordsForTest},
			} {
				b.Run(variant.name, func(b *testing.B) {
					b.ReportAllocs()
					for b.Loop() {
						if got := variant.run(item.text); got != want {
							b.Fatalf("got %q, want %q", got, want)
						}
					}
				})
			}
		})
	}
}

func TestTravelBadgeSiteBoundariesAndOrdering(t *testing.T) {
	// At the equator the existing flat distance formula has cosine 1.
	atBoundary := travelPoint{0.01, 0}
	distance := atBoundary[0] * 111.195
	for _, tc := range []struct {
		name  string
		site  travelSite
		point travelPoint
		want  bool
	}{
		{"center", travelSite{0, 0, distance}, travelPoint{0, 0}, true},
		{"east boundary inclusive", travelSite{0, 0, distance}, atBoundary, true},
		{"radius just smaller", travelSite{0, 0, math.Nextafter(distance, 0)}, atBoundary, false},
		{"north boundary inclusive", travelSite{0, 0, distance}, travelPoint{0, 0.01}, true},
		{"north radius just smaller", travelSite{0, 0, math.Nextafter(distance, 0)}, travelPoint{0, 0.01}, false},
		{"negative radius", travelSite{0, 0, -1}, travelPoint{0, 0}, false},
		{"nonfinite longitude", travelSite{0, 0, 1}, travelPoint{math.NaN(), 0}, false},
		{"nonfinite latitude", travelSite{0, 0, 1}, travelPoint{0, math.Inf(1)}, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got := tc.site.contains(tc.point); got != tc.want {
				t.Fatalf("got %v, want %v", got, tc.want)
			}
		})
	}

	first, second := travelSite{0, 0, 1.2}, travelSite{0, 0.01, 1.2}
	match := sitesAt(first, second)
	for _, tc := range []struct {
		point travelPoint
		want  string
	}{
		{travelPoint{0.005, 0}, "0"}, // overlap, first rule wins
		{travelPoint{0.02, 0}, "1"},  // second site only
		{travelPoint{1, 1}, ""},
	} {
		if got := match(travelBadgeCheckin{point: tc.point}); got != tc.want {
			t.Fatalf("point %v got %q, want %q", tc.point, got, tc.want)
		}
	}
	if got := sitesAt()(travelBadgeCheckin{point: travelPoint{0, 0}}); got != "" {
		t.Fatalf("empty rule must not match: %q", got)
	}
	day := daysAt(first, second)
	for _, tc := range []struct {
		at   time.Time
		want string
	}{
		{time.Date(2027, 1, 1, 16, 59, 59, 0, time.UTC), "2027-01-01"},
		{time.Date(2027, 1, 1, 17, 0, 0, 0, time.UTC), "2027-01-02"},
	} {
		if got := day(travelBadgeCheckin{point: travelPoint{0.005, 0}, at: tc.at}); got != tc.want {
			t.Fatalf("ICT boundary %s: got %q, want %q", tc.at, got, tc.want)
		}
	}
}
