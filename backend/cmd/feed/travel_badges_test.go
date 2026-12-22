package main

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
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
	post := func(content, visibility string) {
		t.Helper()
		if _, err := db.Exec(ctx, `INSERT INTO posts(user_id,content,visibility) VALUES($1,$2,$3)`, id, content, visibility); err != nil {
			t.Fatal(err)
		}
	}
	for i := 0; i < 14; i++ {
		post(fmt.Sprintf("📍 Quán %d\nNgon quá #AmThuc", i), "public")
	}
	post("📍 Quán khác\n#amthucviet", "public")
	post("📍 Quán bạn bè\n#amthuc", "friends")
	post("Không check-in #amthuc", "public")
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":"local_food"}`, 200)
	food := func() travelBadge {
		t.Helper()
		var out travelPassport
		if err := json.Unmarshal(request("GET", "/api/feed/travel/passports/"+name, "", 200).Body.Bytes(), &out); err != nil {
			t.Fatal(err)
		}
		if b := badgeByID(t, out.BadgeProgress, badgeLocalFood); b.Unlocked != (out.PinnedBadge == badgeLocalFood) {
			t.Fatalf("pin shown for a locked badge: %+v %q", b, out.PinnedBadge)
		}
		return badgeByID(t, out.BadgeProgress, badgeLocalFood)
	}
	if b := food(); b.Unlocked || b.Current != 14 {
		t.Fatalf("14 tagged check-ins %+v", b)
	}
	post("📍 Bún chả\n#amthuc", "public")
	if b := food(); !b.Unlocked || b.Current != 15 || b.UnlockedAt == nil {
		t.Fatalf("15 tagged check-ins %+v", b)
	}
	request("PUT", "/api/feed/travel/me/pinned-badge", `{"badge":""}`, 200)
	var cleared *string
	if err = db.QueryRow(ctx, `SELECT pinned_badge FROM travel_passport_settings WHERE user_id=$1`, id).Scan(&cleared); err != nil || cleared != nil {
		t.Fatalf("pin not cleared: %v %v", cleared, err)
	}
}
