package main

import (
	"context"
	"math"
	"strconv"
	"strings"
	"time"
	"unicode"

	"github.com/jackc/pgx/v5"
)

// travelBadgeLevel is derived at read time from eligible public check-ins, so
// a level drops again when its evidence is deleted or hidden.
type travelBadgeLevel struct {
	Code  string `json:"code"`
	Level int    `json:"level"`
	Value int    `json:"value"`
	Goals [5]int `json:"goals"`
}

type travelBadgeCheckin struct {
	postID            int64
	point             travelPoint
	at                time.Time
	country, province string
	text              string
	storyLength       int
	photo             bool
}

// evidence returns the unit a check-in contributes (a day, a site, a region),
// or "" when it does not qualify. A badge value is its number of distinct units.
type travelBadgeRule struct {
	code     string
	goals    [5]int
	evidence func(travelBadgeCheckin) string
}

type travelSite struct{ lat, lon, radiusKm float64 }

const travelCompanionBadge = "friends"

// Vietnam has used a single fixed offset without daylight saving since 1975.
var travelBadgeZone = time.FixedZone("ICT", 7*60*60)

var (
	remoteDays = [5]int{1, 2, 3, 5, 8}
	cityDays   = [5]int{1, 3, 7, 15, 30}
	foodDays   = [5]int{1, 5, 15, 30, 60}
)

var travelBadgeRules = []travelBadgeRule{
	{"halong", remoteDays, daysAt(travelSite{20.9000, 107.2000, 22})},
	{"terrace", [5]int{1, 2, 3, 4, 5}, sitesAt(
		travelSite{21.8516, 104.0896, 15}, // Mù Cang Chải
		travelSite{22.3364, 103.8438, 10}, // Sa Pa
		travelSite{22.7461, 104.6810, 15}, // Hoàng Su Phì
		travelSite{22.6578, 103.6144, 10}, // Y Tý
		travelSite{20.4447, 105.1795, 12}, // Pù Luông
	)},
	{"lungcu", remoteDays, daysAt(travelSite{23.3679, 105.3156, 5})},
	{"turtle", cityDays, daysAt(travelSite{21.0289, 105.8525, 1})},
	{"hue", cityDays, daysAt(travelSite{16.4702, 107.5773, 2})},
	{"hoian", cityDays, daysAt(travelSite{15.8790, 108.3300, 2})},
	{"dragon", cityDays, daysAt(travelSite{16.0612, 108.2279, 1})},
	{"cham", [5]int{1, 2, 3, 5, 7}, sitesAt(
		travelSite{15.7667, 108.1167, 3}, // Mỹ Sơn
		travelSite{12.2653, 109.1956, 1}, // Po Nagar
		travelSite{11.6018, 108.9443, 2}, // Po Klong Garai
		travelSite{10.9361, 108.1461, 1}, // Po Sah Inư
		travelSite{13.0778, 109.2972, 1}, // Tháp Nhạn
		travelSite{13.9250, 108.9904, 2}, // Dương Long
		travelSite{13.8684, 109.1352, 2}, // Bánh Ít
		travelSite{13.7863, 109.2111, 1}, // Tháp Đôi
	)},
	{"cave", remoteDays, daysAt(travelSite{17.5372, 106.1513, 20})}, // Phong Nha - Kẻ Bàng, including Sơn Đoòng
	{"benthanh", cityDays, daysAt(travelSite{10.7725, 106.6980, 1})},
	{"market", remoteDays, daysAt(
		travelSite{10.0050, 105.7460, 3}, // Cái Răng
		travelSite{9.9937, 105.6677, 3},  // Phong Điền
		travelSite{9.5664, 105.5972, 3},  // Ngã Năm
		travelSite{10.3122, 106.0327, 3}, // Cái Bè
	)},
	{"pho", foodDays, daysMentioning("phở", "pho", "越南粉", "ベトナムフォー", "쌀국수")},
	{"coffee", foodDays, daysMentioning("cà phê", "ca phe", "caphe", "cafe", "café", "coffee", "咖啡", "コーヒー", "カフェ", "커피", "카페")},
	{"nonla", [5]int{1, 2, 3, 4, 5}, sitesAt(
		travelSite{20.8320, 105.7607, 2},  // Làng Chuông
		travelSite{21.0550, 105.8200, 2},  // Hồ Tây
		travelSite{18.6799, 105.5520, 3},  // Kim Liên
		travelSite{16.4776, 107.5757, 1},  // Hồ Tịnh Tâm
		travelSite{10.7250, 105.5170, 10}, // Tràm Chim
	)},
	{"drum", [5]int{1, 2, 3, 4, 5}, sitesAt(
		travelSite{21.0247, 105.8597, 0.5}, // National Museum of History
		travelSite{21.3682, 105.3214, 3},   // Đền Hùng
		travelSite{21.1140, 105.8706, 2},   // Cổ Loa
		travelSite{20.4845, 106.0708, 3},   // Ngọc Lũ
		travelSite{19.8300, 105.7800, 3},   // Đông Sơn, Hàm Rồng
	)},
	{"banhmi", foodDays, daysMentioning("bánh mì", "bánh mỳ", "banh mi", "banhmi", "越南法包", "バインミー", "바인미")},
	{"tet", [5]int{1, 3, 6, 10, 15}, tetDay},
	{"train", [5]int{2, 5, 8, 12, 15}, provinceIn("01 37 38 40 42 44 46 48 51 52 66 56 68 75 79")},
	{"pass", [5]int{1, 2, 3, 5, 7}, sitesAt(
		travelSite{16.1875, 108.1308, 4}, // Hải Vân
		travelSite{22.3532, 103.7645, 3}, // Ô Quy Hồ
		travelSite{23.2408, 105.4109, 5}, // Mã Pí Lèng
		travelSite{21.7750, 104.2717, 5}, // Khau Phạ
		travelSite{21.5564, 103.5164, 7}, // Pha Đin
		travelSite{12.8740, 109.3853, 6}, // Đèo Cả
		travelSite{17.9561, 106.4678, 4}, // Đèo Ngang
	)},
	{"lighthouse", [5]int{1, 2, 3, 5, 8}, sitesAt(
		travelSite{10.2161, 103.9594, 30}, // Phú Quốc
		travelSite{8.6824, 106.6072, 15},  // Côn Đảo
		travelSite{15.3716, 109.1189, 6},  // Lý Sơn
		travelSite{20.7630, 107.0450, 10}, // Cát Bà
		travelSite{20.9835, 107.7619, 8},  // Cô Tô
		travelSite{10.5261, 108.9429, 6},  // Phú Quý
		travelSite{9.6856, 104.3464, 10},  // Nam Du
		travelSite{15.9511, 108.5231, 6},  // Cù Lao Chàm
	)},
	{"peak", [5]int{1, 2, 3, 5, 8}, sitesAt(
		travelSite{22.3043, 103.7771, 2}, // Fansipan
		travelSite{11.3814, 106.1712, 3}, // Bà Đen
		travelSite{21.2756, 104.4350, 6}, // Tà Xùa
		travelSite{22.5077, 103.5875, 4}, // Ky Quan San
		travelSite{12.0473, 108.4406, 3}, // Lang Biang
		travelSite{10.9410, 107.3791, 3}, // Chứa Chan
		travelSite{22.4228, 103.6033, 4}, // Pu Ta Leng
		travelSite{15.0875, 107.9264, 6}, // Ngọc Linh
		travelSite{22.8016, 104.8061, 5}, // Tây Côn Lĩnh
	)},
	{"sunrise", cityDays, coastalSunrise},
	{"camp", [5]int{1, 3, 6, 10, 20}, daysMentioning("cắm trại", "camtrai", "lửa trại", "camping", "campfire", "campsite", "露营", "キャンプ", "캠핑")},
	{"asean", [5]int{1, 3, 5, 7, 10}, countryIn("BN KH ID LA MY MM PH SG TH TL")},
	{"silk", [5]int{1, 3, 5, 8, 12}, countryIn("CN HK MO TW JP KR KP MN IN NP BT BD LK MV PK AF KZ KG TJ TM UZ IR IQ SY LB JO IL PS SA YE OM AE QA BH KW TR GE AM AZ")},
	{"europe", [5]int{1, 3, 6, 12, 20}, countryIn("AL AD AT BY BE BA BG HR CY CZ DK EE FI FR DE GR HU IS IE IT LV LI LT LU MT MD MC ME NL MK NO PL PT RO RU SM RS SK SI ES SE CH UA GB VA XK")},
	{"story", [5]int{1, 5, 15, 40, 100}, func(c travelBadgeCheckin) string {
		if c.storyLength < 200 {
			return ""
		}
		return strconv.FormatInt(c.postID, 10)
	}},
	{"moment", [5]int{1, 10, 30, 80, 200}, func(c travelBadgeCheckin) string {
		if !c.photo {
			return ""
		}
		return badgeDay(c)
	}},
	{travelCompanionBadge, [5]int{1, 3, 6, 12, 25}, nil},
	{"green", [5]int{1, 3, 5, 7, 10}, sitesAt(
		travelSite{20.3167, 105.6083, 12}, // Cúc Phương
		travelSite{11.4350, 107.3300, 20}, // Cát Tiên
		travelSite{16.2000, 107.8667, 8},  // Bạch Mã
		travelSite{12.8900, 107.6650, 20}, // Yok Đôn
		travelSite{8.6750, 104.7917, 12},  // Mũi Cà Mau
		travelSite{20.2300, 106.5170, 8},  // Xuân Thủy
		travelSite{21.0781, 105.3583, 6},  // Ba Vì
		travelSite{8.6917, 106.6333, 10},  // Côn Đảo
		travelSite{11.7003, 109.1528, 10}, // Núi Chúa
		travelSite{10.7250, 105.5170, 10}, // Tràm Chim
		travelSite{17.5372, 106.1513, 20}, // Phong Nha - Kẻ Bàng
		travelSite{20.8063, 107.0383, 6},  // Cát Bà
	)},
}

func badgeDay(c travelBadgeCheckin) string {
	return c.at.In(travelBadgeZone).Format(time.DateOnly)
}

func (site travelSite) contains(point travelPoint) bool {
	const kmPerDegree = 111.195
	dy := (point[1] - site.lat) * kmPerDegree
	if math.Abs(dy) > site.radiusKm {
		return false
	}
	// Flat approximation: sites span at most 30 km and lie in Vietnam.
	dx := (point[0] - site.lon) * kmPerDegree * math.Cos(site.lat*math.Pi/180)
	return dx*dx+dy*dy <= site.radiusKm*site.radiusKm
}

func sitesAt(sites ...travelSite) func(travelBadgeCheckin) string {
	return func(c travelBadgeCheckin) string {
		for i, site := range sites {
			if site.contains(c.point) {
				return strconv.Itoa(i)
			}
		}
		return ""
	}
}

func daysAt(sites ...travelSite) func(travelBadgeCheckin) string {
	at := sitesAt(sites...)
	return func(c travelBadgeCheckin) string {
		if at(c) == "" {
			return ""
		}
		return badgeDay(c)
	}
}

// badgeWords pads normalized words with spaces so " phở " cannot match "phởn".
func badgeWords(text string) string {
	var out strings.Builder
	boundary := true
	for _, r := range text {
		var word bool
		if r < 128 {
			if r >= 'A' && r <= 'Z' {
				r += 'a' - 'A'
			}
			word = r >= 'a' && r <= 'z' || r >= '0' && r <= '9'
		} else {
			r = unicode.ToLower(r)
			word = unicode.IsLetter(r) || unicode.IsNumber(r) || unicode.IsMark(r)
		}
		if !word {
			boundary = true
			continue
		}
		if boundary {
			out.WriteByte(' ')
			boundary = false
		}
		out.WriteRune(r)
	}
	if out.Len() == 0 {
		return "  "
	}
	out.WriteByte(' ')
	return out.String()
}

func daysMentioning(terms ...string) func(travelBadgeCheckin) string {
	for i, term := range terms {
		// Chinese, Japanese and Korean text has no dependable word separators.
		if []rune(term)[0] < 0x2E80 {
			terms[i] = " " + term + " "
		}
	}
	return func(c travelBadgeCheckin) string {
		for _, term := range terms {
			if strings.Contains(c.text, term) {
				return badgeDay(c)
			}
		}
		return ""
	}
}

func provinceIn(codes string) func(travelBadgeCheckin) string {
	padded := " " + codes + " "
	return func(c travelBadgeCheckin) string { return badgeCodeInList(padded, c.province) }
}

func countryIn(codes string) func(travelBadgeCheckin) string {
	padded := " " + codes + " "
	return func(c travelBadgeCheckin) string { return badgeCodeInList(padded, c.country) }
}

// The immutable list includes its boundary spaces, prepared once by the rule.
func badgeCodeInList(padded, code string) string {
	if code == "" || !strings.Contains(padded, " "+code+" ") {
		return ""
	}
	return code
}

func coastalSunrise(c travelBadgeCheckin) string {
	if badgeCodeInList(" 22 31 33 37 38 40 42 44 46 48 51 52 66 56 68 79 82 86 91 92 96 ", c.province) == "" {
		return ""
	}
	at := c.at.In(travelBadgeZone)
	if minute := at.Hour()*60 + at.Minute(); minute < 4*60+30 || minute >= 6*60+30 {
		return ""
	}
	return badgeDay(c)
}

// Lunar New Year's Day in Vietnam. Extend before 2036.
var tetDates = map[int]string{
	2024: "2024-02-10", 2025: "2025-01-29", 2026: "2026-02-17", 2027: "2027-02-06",
	2028: "2028-01-26", 2029: "2029-02-13", 2030: "2030-02-02", 2031: "2031-01-23",
	2032: "2032-02-11", 2033: "2033-01-31", 2034: "2034-02-19", 2035: "2035-02-08",
}

// Precompute local midnight bounds once for the fixed calendar.
var tetWindows = func() map[int][2]time.Time {
	windows := make(map[int][2]time.Time, len(tetDates))
	for year, date := range tetDates {
		tet, err := time.ParseInLocation(time.DateOnly, date, travelBadgeZone)
		if err == nil {
			windows[year] = [2]time.Time{tet.AddDate(0, 0, -3), tet.AddDate(0, 0, 7)}
		}
	}
	return windows
}()

// tetDay counts local check-ins from three days before Lunar New Year to six days after.
func tetDay(c travelBadgeCheckin) string {
	if c.country != "VN" {
		return ""
	}
	at := c.at.In(travelBadgeZone)
	window, ok := tetWindows[at.Year()]
	if !ok || at.Before(window[0]) || !at.Before(window[1]) {
		return ""
	}
	return at.Format(time.DateOnly)
}

type travelBadgeTally map[string]map[string]struct{}

func (tally travelBadgeTally) add(c travelBadgeCheckin) {
	c.text = badgeWords(c.text)
	for _, rule := range travelBadgeRules {
		if rule.evidence == nil {
			continue
		}
		if unit := rule.evidence(c); unit != "" {
			if tally[rule.code] == nil {
				tally[rule.code] = map[string]struct{}{}
			}
			tally[rule.code][unit] = struct{}{}
		}
	}
}

// levels lists every badge for its owner and only earned badges for visitors.
func (tally travelBadgeTally) levels(companions int, owner bool) []travelBadgeLevel {
	out := []travelBadgeLevel{}
	for _, rule := range travelBadgeRules {
		badge := travelBadgeLevel{Code: rule.code, Value: len(tally[rule.code]), Goals: rule.goals}
		if rule.code == travelCompanionBadge {
			badge.Value = companions
		}
		for _, goal := range rule.goals {
			if badge.Value >= goal {
				badge.Level++
			}
		}
		if owner || badge.Level > 0 {
			out = append(out, badge)
		}
	}
	return out
}

// travelCompanions counts distinct people who accepted a shared trip that has started.
func travelCompanions(ctx context.Context, tx pgx.Tx, userID int64) (int, error) {
	var count int
	err := tx.QueryRow(ctx, `SELECT count(DISTINCT CASE WHEN m.user_id=$1 THEN m.member_id ELSE m.user_id END)
 FROM travel_trip_members m JOIN travel_trips t ON t.user_id=m.user_id AND t.id=m.trip_id
 WHERE (m.user_id=$1 OR m.member_id=$1) AND m.accepted AND t.shared
 AND t.start_date <= (NOW() AT TIME ZONE 'UTC')::date`, userID).Scan(&count)
	return count, err
}
