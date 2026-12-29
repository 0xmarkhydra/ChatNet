package main

import "testing"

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
