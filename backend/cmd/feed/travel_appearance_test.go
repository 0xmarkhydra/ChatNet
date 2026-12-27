package main

import "testing"

func TestNormalizePassportAppearanceSnapsToFixedSlots(t *testing.T) {
	design := "01"
	got, ok := normalizePassportAppearance(passportAppearance{
		DesignID: &design,
		Material: "fabric",
		Foil:     "gold",
		Tagline:  "  Đi để lớn lên  ",
		Stickers: []passportStickerPlacement{
			{ID: "cover-tl", URL: "/stickers/cats/meme-vi/cat-01-curious.webp", Target: "identity", X: 99, Y: 99, Scale: 5, Rotate: 80},
			{ID: "id-br", URL: "/stickers/sovi/clean/sovi-hi.webp", Target: "cover", X: 0, Y: 0, Scale: 0, Rotate: 0},
		},
	})
	if !ok {
		t.Fatal("expected valid appearance")
	}
	if got.DesignID == nil || *got.DesignID != "01" || got.Material != "fabric" || got.Foil != "gold" {
		t.Fatalf("unexpected appearance header: %#v", got)
	}
	if got.Tagline != "Đi để lớn lên" {
		t.Fatalf("unexpected tagline: %q", got.Tagline)
	}
	if got.Stickers[0].Target != "cover" || got.Stickers[0].X != 18 || got.Stickers[0].Y != 16 || got.Stickers[0].Scale != 0.9 || got.Stickers[0].Rotate != -10 {
		t.Fatalf("expected cover-tl snapped to canonical spec, got %#v", got.Stickers[0])
	}
	if got.Stickers[1].Target != "identity" || got.Stickers[1].X != 84 || got.Stickers[1].Y != 76 || got.Stickers[1].Scale != 0.85 || got.Stickers[1].Rotate != -7 {
		t.Fatalf("expected id-br snapped to canonical spec, got %#v", got.Stickers[1])
	}
}

func TestNormalizePassportAppearanceRejectsUnsafeInput(t *testing.T) {
	badDesign := "abc"
	cases := []passportAppearance{
		{DesignID: &badDesign},
		{Material: "wood"},
		{Foil: "neon"},
		{Tagline: "line1\nline2"},
		{Stickers: []passportStickerPlacement{{ID: "free-slot", URL: "/stickers/sovi/clean/sovi-hi.webp"}}},
		{Stickers: []passportStickerPlacement{{ID: "cover-tl", URL: "https://evil.example/x.png"}}},
		{Stickers: []passportStickerPlacement{{ID: "cover-tl", URL: "/stickers/../secret.png"}}},
		{Stickers: []passportStickerPlacement{
			{ID: "cover-tl", URL: "/stickers/sovi/clean/sovi-hi.webp"},
			{ID: "cover-tl", URL: "/stickers/sovi/clean/sovi-ok.webp"},
		}},
	}
	for i, tc := range cases {
		if _, ok := normalizePassportAppearance(tc); ok {
			t.Fatalf("case %d should have been rejected: %#v", i, tc)
		}
	}
}
