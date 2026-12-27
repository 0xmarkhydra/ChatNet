package main

import (
	"encoding/json"
	"strings"
	"testing"

	"chatnet/internal/mediax"
)

func TestPassportPhotoValidation(t *testing.T) {
	for _, bad := range []string{"", "0", "5", "-1", "abc"} {
		if _, ok := parsePassportPhotoSlot(bad); ok {
			t.Fatalf("expected invalid slot for %q", bad)
		}
	}
	for _, good := range []string{"1", "2", "3", "4"} {
		if _, ok := parsePassportPhotoSlot(good); !ok {
			t.Fatalf("expected valid slot for %q", good)
		}
	}
	if got, ok := normalizePassportPhotoCaption("  Hoàng hôn Đà Lạt  "); !ok || got != "Hoàng hôn Đà Lạt" {
		t.Fatalf("unexpected caption: %q ok=%v", got, ok)
	}
	if _, ok := normalizePassportPhotoCaption("line1\nline2"); ok {
		t.Fatal("expected newline caption rejected")
	}
	if _, ok := normalizePassportPhotoCaption(strings.Repeat("a", maxPassportPhotoCaption+1)); ok {
		t.Fatal("expected too-long caption rejected")
	}
}

func TestDecodeStoredPassportPhotosDedupesAndSorts(t *testing.T) {
	raw, err := json.Marshal([]storedPassportPhoto{
		{Slot: 3, Caption: "Hội An", Image: mediax.Attachment{StorageRef: "feed/1/c.jpg", Kind: "image", URL: "https://stale.example"}},
		{Slot: 1, Caption: "Hà Nội", Image: mediax.Attachment{StorageRef: "feed/1/a.jpg", Kind: "image"}},
		{Slot: 1, Caption: "Trùng slot", Image: mediax.Attachment{StorageRef: "feed/1/dup.jpg", Kind: "image"}},
		{Slot: 2, Caption: "Video sai", Image: mediax.Attachment{StorageRef: "feed/1/v.mp4", Kind: "video"}},
		{Slot: 9, Caption: "Ngoài khung", Image: mediax.Attachment{StorageRef: "feed/1/x.jpg", Kind: "image"}},
	})
	if err != nil {
		t.Fatal(err)
	}
	got := decodeStoredPassportPhotos(raw)
	if len(got) != 2 {
		t.Fatalf("expected 2 valid photos, got %d: %#v", len(got), got)
	}
	if got[0].Slot != 1 || got[0].Caption != "Hà Nội" || got[1].Slot != 3 || got[1].Image.URL != "" {
		t.Fatalf("unexpected decoded photos: %#v", got)
	}
}
