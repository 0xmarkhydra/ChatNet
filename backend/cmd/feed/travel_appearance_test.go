package main

import (
	"testing"
)

func TestNormalizePassportAppearance(t *testing.T) {
	design := "01"
	got, ok := normalizePassportAppearance(passportAppearance{
		DesignID: &design,
		Material: "fabric",
		Foil:     "gold",
		Tagline:  "  Đi để lớn lên  ",
		Stickers: []passportStickerPlacement{
			{ID: "st-1", URL: "/stickers/cats/meme-vi/cat-01-curious.webp", Target: "cover", X: 200, Y: -10, Scale: 3, Rotate: 90},
			{ID: "st-2", URL: "/stickers/sovi/clean/sovi-hi.webp", Target: "identity", X: 50, Y: 50, Scale: 0, Rotate: -12},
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
	if got.Stickers[0].X != 92 || got.Stickers[0].Y != 8 || got.Stickers[0].Scale != 1.6 || got.Stickers[0].Rotate != 45 {
		t.Fatalf("expected clamping on sticker 0, got %#v", got.Stickers[0])
	}
	if got.Stickers[1].Scale != 1 {
		t.Fatalf("expected default scale 1, got %#v", got.Stickers[1])
	}
}

func TestNormalizePassportAppearanceRejectsUnsafeInput(t *testing.T) {
	badDesign := "abc"
	cases := []passportAppearance{
		{DesignID: &badDesign},
		{Material: "wood"},
		{Foil: "neon"},
		{Tagline: "line1\nline2"},
		{Stickers: []passportStickerPlacement{{ID: "st-1", URL: "https://evil.example/x.png", Target: "cover", X: 50, Y: 50, Scale: 1}}},
		{Stickers: []passportStickerPlacement{{ID: "st-1", URL: "/stickers/../secret.png", Target: "cover", X: 50, Y: 50, Scale: 1}}},
		{Stickers: []passportStickerPlacement{{ID: "st-1", URL: "/stickers/sovi/clean/sovi-hi.webp", Target: "back", X: 50, Y: 50, Scale: 1}}},
		{Stickers: []passportStickerPlacement{
			{ID: "dup", URL: "/stickers/sovi/clean/sovi-hi.webp", Target: "cover", X: 50, Y: 50, Scale: 1},
			{ID: "dup", URL: "/stickers/sovi/clean/sovi-ok.webp", Target: "cover", X: 60, Y: 60, Scale: 1},
		}},
	}
	for i, tc := range cases {
		if _, ok := normalizePassportAppearance(tc); ok {
			t.Fatalf("case %d should have been rejected: %#v", i, tc)
		}
	}
}
