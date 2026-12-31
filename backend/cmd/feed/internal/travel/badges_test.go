package travel

import (
	"encoding/json"
	"fmt"
	"reflect"
	"sort"
	"strings"
	"testing"
	"time"
)

func visits(codes ...string) []Visit {
	base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	out := make([]Visit, len(codes))
	for i, c := range codes {
		out[i] = Visit{Code: c, FirstVisitedAt: base.AddDate(0, 0, i)}
	}
	return out
}

func badgeByID(t *testing.T, list []Badge, id string) Badge {
	t.Helper()
	for _, b := range list {
		if b.ID == id {
			return b
		}
	}
	t.Fatalf("missing badge %s", id)
	return Badge{}
}

func TestTravelBadgeProgress(t *testing.T) {
	empty := BadgeProgress(nil, nil, nil)
	if len(empty) != 6 {
		t.Fatalf("want 6 design badges, got %d", len(empty))
	}
	for _, b := range empty {
		if b.Unlocked || b.Current != 0 {
			t.Fatalf("empty passport unlocked %+v", b)
		}
	}
	if lvl := LevelFor(empty); lvl.XP != 0 || lvl.Level != 0 || lvl.NextLevel != 500 {
		t.Fatalf("empty level %+v", lvl)
	}
	provinces := visits("01", "79", "48", "31", "46", "56", "66", "75", "92", "96", "04")
	countries := visits("VN", "JP", "TH", "KR", "SG", "CN", "FR")
	got := BadgeProgress(provinces, countries, nil)
	if b := badgeByID(t, got, badgeDeparture); !b.Unlocked || !b.UnlockedAt.Equal(countries[0].FirstVisitedAt) {
		t.Fatalf("departure %+v", b)
	}
	if b := badgeByID(t, got, badgeCrossVietnam); !b.Unlocked || b.Current != 10 || !b.UnlockedAt.Equal(provinces[9].FirstVisitedAt) {
		t.Fatalf("cross vietnam %+v", b)
	}
	// JP, KR and CN count for East Asia; the third one unlocks it.
	if b := badgeByID(t, got, badgeEastAsia); !b.Unlocked || b.Current != 3 || !b.UnlockedAt.Equal(countries[5].FirstVisitedAt) {
		t.Fatalf("east asia %+v", b)
	}
	if b := badgeByID(t, got, badgeTenCountries); b.Unlocked || b.Current != 7 || b.Target != 10 {
		t.Fatalf("ten countries %+v", b)
	}
	if b := badgeByID(t, got, badgeLocalFood); b.Unlocked || b.RulePending || b.Target != 15 {
		t.Fatalf("local food %+v", b)
	}
	var food []time.Time
	for i := 0; i < 16; i++ {
		food = append(food, time.Date(2026, 2, 1+i, 0, 0, 0, 0, time.UTC))
	}
	if b := foodBadge(food[:14]); b.Unlocked || b.Current != 14 {
		t.Fatalf("14 food posts %+v", b)
	}
	if b := foodBadge(food); !b.Unlocked || b.Current != 15 || !b.UnlockedAt.Equal(food[14]) {
		t.Fatalf("15 food posts %+v", b)
	}
	if b := badgeByID(t, got, badgeGlobalExplore); b.Unlocked || b.Target != 25 {
		t.Fatalf("global %+v", b)
	}
	// 100 + 250 + 500 XP reaches Lv.1 Đồng and points at Lv.2 Bạc.
	if lvl := LevelFor(got); lvl.XP != 850 || lvl.Level != 1 || lvl.LevelAt != 500 || lvl.NextLevel != 1200 {
		t.Fatalf("level %+v", lvl)
	}
	if !ValidBadgeID(badgeEastAsia) || ValidBadgeID("first_checkin") || ValidBadgeID("") {
		t.Fatal("badge id validation")
	}
}

func TestTravelBadgeThresholds(t *testing.T) {
	base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	countryCodes := strings.Fields("VN TH SG JP KR MY ID KH LA PH AU NZ IN NP FR GB DE IT ES PT CA US MX BR AR CL")
	provinceCodes := strings.Fields("01 79 48 31 46 56 66 75 92 96 04")
	for _, tc := range []struct {
		id, rarity string
		target, xp int
	}{
		{badgeDeparture, "common", 1, 100},
		{badgeCrossVietnam, "rare", 10, 250},
		{badgeEastAsia, "epic", 3, 500},
		{badgeTenCountries, "epic", 10, 500},
		{badgeLocalFood, "rare", 15, 250},
		{badgeGlobalExplore, "legendary", 25, 1000},
	} {
		for _, count := range []int{tc.target - 1, tc.target, tc.target + 1} {
			t.Run(fmt.Sprintf("%s/%d", tc.id, count), func(t *testing.T) {
				var provinces, countries []Visit
				var food []time.Time
				for i := 0; i < count; i++ {
					// The visit order deliberately differs from chronological order.
					visit := Visit{Code: countryCodes[i], FirstVisitedAt: base.AddDate(0, 0, count-1-i)}
					switch tc.id {
					case badgeCrossVietnam:
						visit.Code = provinceCodes[i]
						provinces = append(provinces, visit)
					case badgeEastAsia:
						visit.Code = []string{"JP", "KR", "TW", "MN"}[i]
						countries = append(countries, visit)
					case badgeLocalFood:
						// The SQL producer returns food posts oldest first.
						food = append(food, base.AddDate(0, 0, i))
					default:
						countries = append(countries, visit)
					}
				}
				if tc.id == badgeEastAsia {
					countries = append(countries, Visit{Code: "TH", FirstVisitedAt: base.AddDate(0, 0, -1)})
				}
				beforeProvinces := append([]Visit(nil), provinces...)
				beforeCountries := append([]Visit(nil), countries...)
				beforeFood := append([]time.Time(nil), food...)
				got := badgeByID(t, BadgeProgress(provinces, countries, food), tc.id)
				want := Badge{ID: tc.id, Rarity: tc.rarity, XP: tc.xp, Current: min(count, tc.target), Target: tc.target}
				if count >= tc.target {
					at := base.AddDate(0, 0, tc.target-1)
					want.Unlocked, want.UnlockedAt = true, &at
				}
				if !reflect.DeepEqual(got, want) {
					t.Fatalf("badge = %+v, want %+v", got, want)
				}
				if !reflect.DeepEqual(provinces, beforeProvinces) || !reflect.DeepEqual(countries, beforeCountries) || !reflect.DeepEqual(food, beforeFood) {
					t.Fatal("badge calculation changed its input")
				}
			})
		}
	}
}

func TestTravelXPLevelThresholds(t *testing.T) {
	// Explicit product thresholds, independent of the implementation table.
	thresholds := []int{0, 500, 1200, 2000, 3000, 5000}
	for i := 1; i < len(thresholds); i++ {
		for _, xp := range []int{thresholds[i] - 1, thresholds[i], thresholds[i] + 1} {
			t.Run(fmt.Sprintf("%d", xp), func(t *testing.T) {
				level := i
				if xp < thresholds[i] {
					level--
				}
				want := Level{XP: xp, Level: level, LevelAt: thresholds[level]}
				if level+1 < len(thresholds) {
					want.NextLevel = thresholds[level+1]
				}
				// Locked XP is not counted, regardless of its advertised reward.
				got := LevelFor([]Badge{{XP: xp, Unlocked: true}, {XP: 1000}})
				if got != want {
					t.Fatalf("XP %d: got %+v, want %+v", xp, got, want)
				}
			})
		}
	}
}
func TestLegacyBadgeJSONContract(t *testing.T) {
	at := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	for _, tc := range []struct {
		name  string
		value any
		want  string
	}{
		{"visit", Visit{Code: "VN", FirstVisitedAt: at}, `{"code":"VN","firstVisitedAt":"2026-01-01T00:00:00Z"}`},
		{"locked", Badge{ID: "departure", Rarity: "common", XP: 100, Target: 1}, `{"id":"departure","rarity":"common","xp":100,"current":0,"target":1,"unlocked":false}`},
		{"unlocked", Badge{ID: "departure", Rarity: "common", XP: 100, Current: 1, Target: 1, Unlocked: true, UnlockedAt: &at}, `{"id":"departure","rarity":"common","xp":100,"current":1,"target":1,"unlocked":true,"unlockedAt":"2026-01-01T00:00:00Z"}`},
		{"pending", Badge{ID: "pending", RulePending: true}, `{"id":"pending","rarity":"","xp":0,"current":0,"target":0,"unlocked":false,"rulePending":true}`},
		{"level", Level{XP: 850, Level: 1, LevelAt: 500, NextLevel: 1200}, `{"xp":850,"level":1,"levelAt":500,"nextLevelAt":1200}`},
		{"max level", Level{XP: 5000, Level: 5, LevelAt: 5000}, `{"xp":5000,"level":5,"levelAt":5000}`},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got, err := json.Marshal(tc.value)
			if err != nil || string(got) != tc.want {
				t.Fatalf("legacy JSON = %s (%v), want %s", got, err, tc.want)
			}
		})
	}
}
func TestLegacyPassportBadgeThresholds(t *testing.T) {
	for _, tc := range []struct {
		name                                       string
		provinces, countries, trips, provinceTotal int
		want                                       []string
	}{
		{"empty", 0, 0, 0, 34, []string{}},
		{"first province", 1, 0, 0, 34, []string{"first_checkin"}},
		{"first country", 0, 1, 0, 34, []string{"first_checkin"}},
		{"below thresholds", 9, 2, 4, 34, []string{"first_checkin"}},
		{"at thresholds", 10, 3, 5, 34, []string{"first_checkin", "ten_provinces", "three_countries", "five_shared_trips"}},
		{"province total minus one", 33, 0, 0, 34, []string{"first_checkin", "ten_provinces"}},
		{"all provinces", 34, 3, 5, 34, []string{"first_checkin", "ten_provinces", "all_vietnam", "three_countries", "five_shared_trips"}},
		{"catalog expanded", 34, 0, 0, 35, []string{"first_checkin", "ten_provinces"}},
		{"trips only", 0, 0, 5, 34, []string{"five_shared_trips"}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			got := LegacyBadgeIDs(tc.provinces, tc.countries, tc.trips, tc.provinceTotal)
			if !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("legacy badge ids = %#v, want %#v", got, tc.want)
			}
		})
	}
}

func TestBadgeProgressSharedSortParity(t *testing.T) {
	// Independent reference of the previous per-badge sorting rule.
	reference := func(id, rarity string, xp int, visits []Visit, target int) Badge {
		b := Badge{ID: id, Rarity: rarity, XP: xp, Current: min(len(visits), target), Target: target}
		if len(visits) >= target {
			times := make([]time.Time, len(visits))
			for i, visit := range visits {
				times[i] = visit.FirstVisitedAt
			}
			sort.Slice(times, func(i, j int) bool { return times[i].Before(times[j]) })
			at := times[target-1]
			b.Unlocked, b.UnlockedAt = true, &at
		}
		return b
	}
	base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	zones := []*time.Location{time.UTC, time.FixedZone("UTC+7", 7*3600), time.FixedZone("UTC-5", -5*3600)}
	east := []string{"JP", "KR", "TW", "CN", "MN", "HK", "KP", "MO"}
	for _, n := range []int{0, 1, 9, 10, 24, 25, 100, 200} {
		t.Run(fmt.Sprint(n), func(t *testing.T) {
			for rotation := 0; rotation < 12; rotation++ {
				countries := make([]Visit, n)
				for i := range countries {
					code := fmt.Sprintf("synthetic-%03d", i)
					if i < len(east) {
						code = east[i]
					}
					// Equal instants with distinct offsets and deliberately unsorted order.
					at := base.Add(time.Duration((i*37+rotation)%max(1, n/2)) * time.Hour).In(zones[(i+rotation)%len(zones)])
					countries[i] = Visit{Code: code, FirstVisitedAt: at}
				}
				provinces := make([]Visit, min(n, 34))
				for i := range provinces {
					provinces[i] = Visit{Code: fmt.Sprint(i), FirstVisitedAt: base.Add(time.Duration(len(provinces)-i) * time.Hour)}
				}
				food := make([]time.Time, min(n, 15))
				for i := range food {
					food[i] = base.Add(time.Duration(i) * time.Hour)
				}
				beforeCountries := append([]Visit{}, countries...)
				beforeProvinces := append([]Visit{}, provinces...)
				beforeFood := append([]time.Time{}, food...)
				var eastVisits []Visit
				for _, visit := range countries {
					if eastAsiaCountries[visit.Code] {
						eastVisits = append(eastVisits, visit)
					}
				}
				want := []Badge{
					reference("departure", "common", 100, countries, 1),
					reference("cross_vietnam", "rare", 250, provinces, 10),
					reference("east_asia", "epic", 500, eastVisits, 3),
					reference("ten_countries", "epic", 500, countries, 10),
					foodBadge(food), // unchanged by this optimization
					reference("global_explorer", "legendary", 1000, countries, 25),
				}
				got := BadgeProgress(provinces, countries, food)
				gotJSON, gotErr := json.Marshal(got)
				wantJSON, wantErr := json.Marshal(want)
				if gotErr != nil || wantErr != nil || string(gotJSON) != string(wantJSON) {
					t.Fatalf("rotation %d: got %s (%v), want %s (%v)", rotation, gotJSON, gotErr, wantJSON, wantErr)
				}
				if !reflect.DeepEqual(countries, beforeCountries) || !reflect.DeepEqual(provinces, beforeProvinces) || !reflect.DeepEqual(food, beforeFood) {
					t.Fatal("badge calculation mutated its input")
				}
			}
		})
	}
}
