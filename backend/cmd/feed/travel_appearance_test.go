package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
)

func TestNormalizePassportAppearanceSnapsToInsideSlotsOnly(t *testing.T) {
	design := "01"
	longNote := "Thích rong ruổi qua những cung đường ven biển, nhâm nhi cà phê sáng và gom đủ dấu khắp mọi miền đất nước."
	got, ok := normalizePassportAppearance(passportAppearance{
		DesignID: &design,
		Material: "fabric",
		Foil:     "gold",
		Tagline:  "  " + longNote + "  ",
		Stickers: []passportStickerPlacement{
			{ID: "id-tr", URL: "/stickers/cats/meme-vi/cat-05-smirk.webp", Target: "cover", X: 99, Y: 99, Scale: 5, Rotate: 80},
			{ID: "prov-br", URL: "/stickers/sovi/clean/sovi-hi.webp", Target: "identity", X: 0, Y: 0, Scale: 0, Rotate: 0},
		},
	})
	if !ok {
		t.Fatal("expected valid appearance")
	}
	if got.DesignID == nil || *got.DesignID != "01" || got.Material != "fabric" || got.Foil != "gold" {
		t.Fatalf("unexpected appearance header: %#v", got)
	}
	if got.Tagline != longNote {
		t.Fatalf("unexpected tagline: %q", got.Tagline)
	}
	if got.Stickers[0].Target != "identity" || got.Stickers[0].X != 84 || got.Stickers[0].Y != 22 || got.Stickers[0].Scale != 0.85 || got.Stickers[0].Rotate != 8 {
		t.Fatalf("expected id-tr snapped to canonical spec, got %#v", got.Stickers[0])
	}
	if got.Stickers[1].Target != "provinces" || got.Stickers[1].X != 76 || got.Stickers[1].Y != 76 || got.Stickers[1].Scale != 0.9 || got.Stickers[1].Rotate != 8 {
		t.Fatalf("expected prov-br snapped to canonical spec, got %#v", got.Stickers[1])
	}
}

func TestNormalizePassportAppearanceRejectsCoverAndUnsafeInput(t *testing.T) {
	badDesign := "abc"
	cases := []passportAppearance{
		{DesignID: &badDesign},
		{Material: "wood"},
		{Foil: "neon"},
		{Tagline: "line1\nline2"},
		{Stickers: []passportStickerPlacement{{ID: "cover-tl", URL: "/stickers/sovi/clean/sovi-hi.webp"}}},
		{Stickers: []passportStickerPlacement{{ID: "id-tr", URL: "https://evil.example/x.png"}}},
		{Stickers: []passportStickerPlacement{{ID: "id-tr", URL: "/stickers/../secret.png"}}},
		{Stickers: []passportStickerPlacement{
			{ID: "id-tr", URL: "/stickers/sovi/clean/sovi-hi.webp"},
			{ID: "id-tr", URL: "/stickers/sovi/clean/sovi-ok.webp"},
		}},
	}
	for i, tc := range cases {
		if _, ok := normalizePassportAppearance(tc); ok {
			t.Fatalf("case %d should have been rejected: %#v", i, tc)
		}
	}
}

func TestPassportAppearancePersistenceIntegration(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db := newVolumeFixturePool(t, nil)
	const name = "passport_appearance_fixture"
	var id int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
		VALUES($1,$2,'!','Passport Fixture') RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	// Keep a nonempty photo metadata fixture and pinned badge to detect accidental replacement.
	if _, err := db.Exec(ctx, `INSERT INTO travel_passport_settings(user_id,visibility,pinned_badge,photos_json)
		VALUES($1,'counts','east_asia',$2::jsonb)`, id, `[{"slot":1,"caption":"Hà Nội","image":{"storageRef":"fixture/photo","name":"photo.png","sizeBytes":42,"contentType":"image/png","kind":"image"}}]`); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	mux := http.NewServeMux()
	const appearancePath = "/api/feed/travel/me/appearance"
	const settingsPath = "/api/feed/travel/me/settings"
	const summaryPath = "/api/feed/travel/passports/" + name
	mux.HandleFunc("PUT "+appearancePath, s.updateTravelAppearance)
	mux.HandleFunc("PUT "+settingsPath, s.updateTravelVisibility)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}", s.travelSummary)
	const secret = "passport-fixture"
	handler := authx.Middleware(secret, mux)
	var tokens [2]string
	for i := range tokens {
		var err error
		tokens[i], err = authx.Sign(secret, id, name, name, fmt.Sprintf("passport-device-%d", i))
		if err != nil {
			t.Fatal(err)
		}
	}
	call := func(device int, method, path string, body []byte, status int) []byte {
		t.Helper()
		req := httptest.NewRequest(method, path, bytes.NewReader(body))
		req.Header.Set("Authorization", "Bearer "+tokens[device])
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		if rec.Code != status || rec.Header().Get("Cache-Control") != "no-store" {
			t.Fatalf("%s %s: got status %d and cache %q, want %d/no-store", method, path, rec.Code, rec.Header().Get("Cache-Control"), status)
		}
		return rec.Body.Bytes()
	}
	marshal := func(value passportAppearance) []byte {
		t.Helper()
		raw, err := json.Marshal(value)
		if err != nil {
			t.Fatal(err)
		}
		return raw
	}
	check := func(device int, want *passportAppearance, visibility string) {
		t.Helper()
		var got travelPassport
		if err := json.Unmarshal(call(device, http.MethodGet, summaryPath, nil, http.StatusOK), &got); err != nil ||
			!got.IsOwner || got.Visibility != visibility || !reflect.DeepEqual(got.Appearance, want) {
			t.Fatalf("device %d passport appearance/visibility mismatch: %+v, %v", device, got.Appearance, err)
		}
	}
	snapshot := func() (passportAppearance, string, string) {
		t.Helper()
		var raw []byte
		var unrelated, entire string
		if err := db.QueryRow(ctx, `SELECT appearance_json, (to_jsonb(t)-'appearance_json'-'visibility')::text, to_jsonb(t)::text
			FROM travel_passport_settings t WHERE user_id=$1`, id).Scan(&raw, &unrelated, &entire); err != nil {
			t.Fatal(err)
		}
		var got passportAppearance
		if raw != nil {
			if err := json.Unmarshal(raw, &got); err != nil {
				t.Fatal(err)
			}
		}
		return got, unrelated, entire
	}
	check(0, nil, "counts")
	check(1, nil, "counts")
	_, preserved, _ := snapshot()

	design := "07"
	tagline := strings.Repeat("旅", 70) + strings.Repeat("á", 69) + "✈"
	want := passportAppearance{DesignID: &design, Material: "fabric", Foil: "gold", Tagline: tagline, Stickers: []passportStickerPlacement{
		{ID: "id-tr", URL: "/stickers/fixture/one.webp", Target: "identity", X: 84, Y: 22, Scale: 0.85, Rotate: 8},
		{ID: "id-br", URL: "/stickers/fixture/two.webp", Target: "identity", X: 84, Y: 74, Scale: 0.85, Rotate: -7},
		{ID: "prov-br", URL: "/stickers/fixture/three.png", Target: "provinces", X: 76, Y: 76, Scale: 0.9, Rotate: 8},
		{ID: "ctry-br", URL: "/stickers/fixture/four.png", Target: "countries", X: 76, Y: 76, Scale: 0.9, Rotate: -9},
	}}
	input := want
	input.Tagline = "  " + tagline + "  "
	input.Stickers = append([]passportStickerPlacement(nil), want.Stickers...)
	for i := range input.Stickers {
		input.Stickers[i].X = 50
		input.Stickers[i].Y = 50
	}
	put := func(device int, raw []byte, expected passportAppearance) {
		t.Helper()
		var got passportAppearance
		if err := json.Unmarshal(call(device, http.MethodPut, appearancePath, raw, http.StatusOK), &got); err != nil || !reflect.DeepEqual(got, expected) {
			t.Fatalf("device %d appearance response mismatch: %+v, %v", device, got, err)
		}
		stored, unchanged, _ := snapshot()
		if !reflect.DeepEqual(stored, expected) || unchanged != preserved {
			t.Fatal("appearance write changed other passport settings or stored wrong appearance")
		}
	}
	put(0, marshal(input), want)
	check(1, &want, "counts")
	_, _, atSave := snapshot()
	put(1, marshal(input), want)
	if _, _, got := snapshot(); got != atSave {
		t.Fatal("repeated save changed the persisted row")
	}
	for _, invalid := range []passportAppearance{
		{Tagline: tagline + "旅"},
		{Stickers: append(append([]passportStickerPlacement(nil), want.Stickers...), want.Stickers[0])},
	} {
		call(0, http.MethodPut, appearancePath, marshal(invalid), http.StatusBadRequest)
		if _, _, got := snapshot(); got != atSave {
			t.Fatal("rejected appearance changed the stored row")
		}
	}
	call(1, http.MethodPut, settingsPath, []byte(`{"visibility":"details"}`), http.StatusOK)
	check(0, &want, "details")
	check(1, &want, "details")
	stored, unrelated, beforeMigration := snapshot()
	if !reflect.DeepEqual(stored, want) || unrelated != preserved {
		t.Fatal("visibility update changed appearance, badge or photos")
	}
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if _, _, got := snapshot(); got != beforeMigration {
		t.Fatal("migration replay changed passport settings")
	}
	check(0, &want, "details")
	check(1, &want, "details")
	defaults := passportAppearance{Material: "leather", Foil: "sky", Stickers: []passportStickerPlacement{}}
	put(1, []byte("{}"), defaults)
	check(0, &defaults, "details")
	check(1, &defaults, "details")
}
