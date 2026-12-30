package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
	"github.com/jackc/pgx/v5/pgxpool"
)

func visits(codes ...string) []travelVisit {
	base := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	out := make([]travelVisit, len(codes))
	for i, c := range codes {
		out[i] = travelVisit{Code: c, FirstVisitedAt: base.AddDate(0, 0, i)}
	}
	return out
}

func badgeByID(t *testing.T, list []travelBadge, id string) travelBadge {
	t.Helper()
	for _, b := range list {
		if b.ID == id {
			return b
		}
	}
	t.Fatalf("missing badge %s", id)
	return travelBadge{}
}

func TestTravelBadgeProgress(t *testing.T) {
	empty := travelBadgeProgress(nil, nil, nil)
	if len(empty) != 6 {
		t.Fatalf("want 6 design badges, got %d", len(empty))
	}
	for _, b := range empty {
		if b.Unlocked || b.Current != 0 {
			t.Fatalf("empty passport unlocked %+v", b)
		}
	}
	if lvl := travelLevelFor(empty); lvl.XP != 0 || lvl.Level != 0 || lvl.NextLevel != 500 {
		t.Fatalf("empty level %+v", lvl)
	}
	provinces := visits("01", "79", "48", "31", "46", "56", "66", "75", "92", "96", "04")
	countries := visits("VN", "JP", "TH", "KR", "SG", "CN", "FR")
	got := travelBadgeProgress(provinces, countries, nil)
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
	if lvl := travelLevelFor(got); lvl.XP != 850 || lvl.Level != 1 || lvl.LevelAt != 500 || lvl.NextLevel != 1200 {
		t.Fatalf("level %+v", lvl)
	}
	if !validTravelBadgeID(badgeEastAsia) || validTravelBadgeID("first_checkin") || validTravelBadgeID("") {
		t.Fatal("badge id validation")
	}
}

func TestTravelPinnedBadgeIntegration(t *testing.T) {
	uri := os.Getenv("CHATNET_TEST_DATABASE_URL")
	if uri == "" {
		t.Skip("set CHATNET_TEST_DATABASE_URL to a disposable PostgreSQL database")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db, err := pgxpool.New(ctx, uri)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	if err = database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	name := fmt.Sprintf("badge_%d", time.Now().UnixNano())
	var id int64
	if err = db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name) VALUES($1,$2,'test',$2) RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	defer db.Exec(context.Background(), "DELETE FROM users WHERE id=$1", id)
	srv := &server{db: db}
	mux := http.NewServeMux()
	mux.HandleFunc("GET /api/feed/travel/passports/{username}", srv.travelSummary)
	mux.HandleFunc("PUT /api/feed/travel/me/pinned-badge", srv.updateTravelPinnedBadge)
	handler := authx.Middleware("badge-test", mux)
	request := func(method, path, body string, status int) *httptest.ResponseRecorder {
		t.Helper()
		token, err := authx.Sign("badge-test", id, name, name)
		if err != nil {
			t.Fatal(err)
		}
		req := httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status {
			t.Fatalf("%s %s: expected %d got %d: %s", method, path, status, rec.Code, rec.Body.String())
		}
		return rec
	}
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"first_checkin"}`, 400)
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"east_asia","x":1}`, 400)
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"east_asia"}`, 200)
	var stored, visibility string
	if err = db.QueryRow(ctx, `SELECT pinned_badge,visibility FROM travel_passport_settings WHERE user_id=$1`, id).Scan(&stored, &visibility); err != nil || stored != "east_asia" || visibility != "counts" {
		t.Fatalf("stored %q %q %v", stored, visibility, err)
	}
	var out travelPassport
	if err = json.Unmarshal(request("GET", "/api/feed/travel/passports/"+name, "", 200).Body.Bytes(), &out); err != nil {
		t.Fatal(err)
	}
	// A locked badge is never shown as pinned, and the owner still sees all
	// six badges and the level with no check-ins.
	if out.PinnedBadge != "" || len(out.BadgeProgress) != 6 || out.Level == nil || out.Level.XP != 0 {
		t.Fatalf("summary %+v", out)
	}
	// Ẩm thực: whole-word #amthuc on public check-ins only.
	base := time.Date(2026, 1, 2, 3, 4, 5, 0, time.UTC)
	post := func(content, visibility string, at time.Time) int64 {
		t.Helper()
		var postID int64
		if err := db.QueryRow(ctx, `INSERT INTO posts(user_id,content,visibility,created_at) VALUES($1,$2,$3,$4) RETURNING id`, id, content, visibility, at).Scan(&postID); err != nil {
			t.Fatal(err)
		}
		return postID
	}
	for i := 0; i < 14; i++ {
		post(fmt.Sprintf("📍 Quán %d\nNgon quá #AmThuc", i), "public", base.Add(time.Duration(i)*time.Minute))
	}
	post("📍 Quán khác\n#amthucviet", "public", base)
	post("📍 Quán bạn bè\n#amthuc", "friends", base)
	post("Không check-in #amthuc", "public", base)
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"local_food"}`, 200)
	food := func(count int, unlockedAt *time.Time) {
		t.Helper()
		// Identical reads from independently issued synthetic owner tokens.
		for i := 0; i < 2; i++ {
			var out travelPassport
			if err := json.Unmarshal(request("GET", "/api/feed/travel/passports/"+name, "", 200).Body.Bytes(), &out); err != nil {
				t.Fatal(err)
			}
			want := travelBadge{ID: badgeLocalFood, Rarity: "rare", XP: 250, Current: count, Target: 15, Unlocked: unlockedAt != nil, UnlockedAt: unlockedAt}
			b := badgeByID(t, out.BadgeProgress, badgeLocalFood)
			if b.UnlockedAt != nil {
				at := b.UnlockedAt.UTC()
				b.UnlockedAt = &at
			}
			if !reflect.DeepEqual(b, want) {
				t.Fatalf("food badge: got %+v, want %+v", b, want)
			}
			xp, pin := 0, ""
			if unlockedAt != nil {
				xp, pin = 250, badgeLocalFood
			}
			if out.PinnedBadge != pin || out.Level == nil || out.Level.XP != xp {
				t.Fatalf("pin/XP: pin %q level %+v, want %q/%d", out.PinnedBadge, out.Level, pin, xp)
			}
		}
		var saved string
		if err := db.QueryRow(ctx, `SELECT pinned_badge FROM travel_passport_settings WHERE user_id=$1`, id).Scan(&saved); err != nil || saved != badgeLocalFood {
			t.Fatalf("stored pin changed: %q %v", saved, err)
		}
	}
	food(14, nil)
	fifteenthAt, sixteenthAt := base.Add(14*time.Minute), base.Add(15*time.Minute)
	const original = "📍 Bún chả\n#amthuc"
	fifteenth := post(original, "public", fifteenthAt)
	food(15, &fifteenthAt)
	sixteenth := post("📍 Bánh mì\n#amthuc", "public", sixteenthAt)
	food(15, &fifteenthAt)
	edit := func(postID int64, content string) {
		t.Helper()
		tag, err := db.Exec(ctx, `UPDATE posts SET content=$1 WHERE id=$2 AND user_id=$3`, content, postID, id)
		if err != nil || tag.RowsAffected() != 1 {
			t.Fatalf("edit fixture: %v %v", tag, err)
		}
	}
	// A tag edit shifts the derived unlock timestamp to the next qualifying
	// check-in. Removing the last qualifying tag hides rather than clears the pin.
	edit(fifteenth, "📍 Bún chả")
	food(15, &sixteenthAt)
	edit(sixteenth, "📍 Bánh mì")
	food(14, nil)
	edit(fifteenth, original)
	food(15, &fifteenthAt)
	var content string
	var created time.Time
	if err := db.QueryRow(ctx, `SELECT content,created_at FROM posts WHERE id=$1 AND user_id=$2`, fifteenth, id).Scan(&content, &created); err != nil || content != original || !created.Equal(fifteenthAt) {
		t.Fatalf("stored restored check-in: %q %v %v", content, created, err)
	}
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":""}`, 200)
	var cleared *string
	if err = db.QueryRow(ctx, `SELECT pinned_badge FROM travel_passport_settings WHERE user_id=$1`, id).Scan(&cleared); err != nil || cleared != nil {
		t.Fatalf("pin not cleared: %v %v", cleared, err)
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
				var provinces, countries []travelVisit
				var food []time.Time
				for i := 0; i < count; i++ {
					// The visit order deliberately differs from chronological order.
					visit := travelVisit{Code: countryCodes[i], FirstVisitedAt: base.AddDate(0, 0, count-1-i)}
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
					countries = append(countries, travelVisit{Code: "TH", FirstVisitedAt: base.AddDate(0, 0, -1)})
				}
				beforeProvinces := append([]travelVisit(nil), provinces...)
				beforeCountries := append([]travelVisit(nil), countries...)
				beforeFood := append([]time.Time(nil), food...)
				got := badgeByID(t, travelBadgeProgress(provinces, countries, food), tc.id)
				want := travelBadge{ID: tc.id, Rarity: tc.rarity, XP: tc.xp, Current: min(count, tc.target), Target: tc.target}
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
				want := travelLevel{XP: xp, Level: level, LevelAt: thresholds[level]}
				if level+1 < len(thresholds) {
					want.NextLevel = thresholds[level+1]
				}
				// Locked XP is not counted, regardless of its advertised reward.
				got := travelLevelFor([]travelBadge{{XP: xp, Unlocked: true}, {XP: 1000}})
				if got != want {
					t.Fatalf("XP %d: got %+v, want %+v", xp, got, want)
				}
			})
		}
	}
}
