package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/url"
	"reflect"
	"strings"
	"testing"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/database"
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

func TestPassportPhotoCollectionLifecycle(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 45*time.Second)
	defer cancel()
	db := newVolumeFixturePool(t, nil)
	const name = "passport_photo_fixture"
	var id int64
	if err := db.QueryRow(ctx, `INSERT INTO users(email,username,password_hash,display_name)
		VALUES($1,$2,'!','Passport Photo Fixture') RETURNING id`, name+"@example.invalid", name).Scan(&id); err != nil {
		t.Fatal(err)
	}
	if _, err := db.Exec(ctx, `INSERT INTO travel_passport_settings(user_id,visibility,pinned_badge,appearance_json)
		VALUES($1,'details','east_asia','{"designId":"07","material":"fabric","foil":"gold","tagline":"Hà Nội","stickers":[]}'::jsonb)`, id); err != nil {
		t.Fatal(err)
	}
	s := &server{db: db}
	configureAlbumTestStore(t, s)
	mux := http.NewServeMux()
	const photoPath = "/api/feed/travel/me/photos/"
	const summaryPath = "/api/feed/travel/passports/" + name
	mux.HandleFunc("PUT "+photoPath+"{slot}", s.upsertTravelPhoto)
	mux.HandleFunc("DELETE "+photoPath+"{slot}", s.deleteTravelPhoto)
	mux.HandleFunc("GET /api/feed/travel/passports/{username}", s.travelSummary)
	const secret = "passport-photo-fixture"
	handler := authx.Middleware(secret, mux)
	var tokens [2]string
	for i := range tokens {
		var err error
		tokens[i], err = authx.Sign(secret, id, name, name, fmt.Sprintf("photo-device-%d", i))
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
			t.Fatalf("%s %s: status %d, expected %d/no-store", method, path, rec.Code, status)
		}
		return rec.Body.Bytes()
	}
	snapshot := func() ([]storedPassportPhoto, string, string) {
		t.Helper()
		var raw []byte
		var other, entire string
		if err := db.QueryRow(ctx, `SELECT photos_json, (to_jsonb(t)-'photos_json')::text, to_jsonb(t)::text
			FROM travel_passport_settings t WHERE user_id=$1`, id).Scan(&raw, &other, &entire); err != nil {
			t.Fatal(err)
		}
		var photos []storedPassportPhoto
		if err := json.Unmarshal(raw, &photos); err != nil {
			t.Fatal("invalid stored photo data")
		}
		return photos, other, entire
	}
	_, preserved, _ := snapshot()
	expected := map[int]storedPassportPhoto{}
	assertPhoto := func(got passportPhoto, want storedPassportPhoto) {
		t.Helper()
		u, err := url.Parse(got.URL)
		path := "/" + strings.TrimPrefix(want.Image.StorageRef, "s3://")
		if got.Slot != want.Slot || got.Caption != want.Caption || err != nil || u.Hostname() != "127.0.0.1" || u.Path != path || u.RawQuery == "" {
			t.Fatalf("photo slot %d did not return expected caption/local media reference", want.Slot)
		}
	}
	check := func(device int) {
		t.Helper()
		var got travelPassport
		if err := json.Unmarshal(call(device, http.MethodGet, summaryPath, nil, http.StatusOK), &got); err != nil ||
			!got.IsOwner || got.Visibility != "details" || len(got.Photos) != len(expected) {
			t.Fatalf("device %d photo list mismatch", device)
		}
		stored, other, _ := snapshot()
		if len(stored) != len(expected) || other != preserved {
			t.Fatal("photo write changed unrelated settings or count")
		}
		index := 0
		for slot := 1; slot <= 4; slot++ {
			want, ok := expected[slot]
			if !ok {
				continue
			}
			assertPhoto(got.Photos[index], want)
			if !reflect.DeepEqual(stored[index], want) {
				t.Fatalf("stored photo slot %d metadata or order mismatch", slot)
			}
			index++
		}
	}
	payload := func(file, caption string) []byte {
		t.Helper()
		b, err := json.Marshal(map[string]any{"caption": caption, "image": mediax.AttachmentInput{
			Name: file, StorageRef: fmt.Sprintf("s3://album/chatnet/feed/%d/%s", id, file),
		}})
		if err != nil {
			t.Fatal(err)
		}
		return b
	}
	put := func(device, slot int, file, caption string) {
		t.Helper()
		want := storedPassportPhoto{Slot: slot, Caption: strings.TrimSpace(caption), Image: mediax.Attachment{
			Name: file, StorageRef: fmt.Sprintf("s3://album/chatnet/feed/%d/%s", id, file), ContentType: "image/jpeg", SizeBytes: 123, Kind: "image",
		}}
		var got passportPhoto
		if err := json.Unmarshal(call(device, http.MethodPut, fmt.Sprintf("%s%d", photoPath, slot), payload(file, caption), http.StatusOK), &got); err != nil {
			t.Fatal("invalid photo response")
		}
		assertPhoto(got, want)
		expected[slot] = want
		check(1 - device)
	}
	check(0)
	put(0, 4, "four.jpg", "  서울  ")
	put(1, 2, "two.jpg", strings.Repeat("旅", 40))
	put(0, 1, "one.jpg", "Hà Nội")
	put(1, 3, "three.jpg", "東京")
	_, _, beforeRetry := snapshot()
	put(0, 2, "two.jpg", strings.Repeat("旅", 40))
	if _, _, got := snapshot(); got != beforeRetry {
		t.Fatal("retry changed the stored row")
	}
	call(0, http.MethodPut, photoPath+"1", payload("one.jpg", strings.Repeat("旅", 41)), http.StatusBadRequest)
	call(1, http.MethodPut, photoPath+"5", payload("one.jpg", "Outside album"), http.StatusBadRequest)
	if _, _, got := snapshot(); got != beforeRetry {
		t.Fatal("rejected photo changed the stored row")
	}
	put(1, 2, "replacement.jpg", "Đà Lạt")
	call(0, http.MethodDelete, photoPath+"3", nil, http.StatusNoContent)
	delete(expected, 3)
	check(1)
	_, _, afterDelete := snapshot()
	call(1, http.MethodDelete, photoPath+"3", nil, http.StatusNoContent)
	if _, _, got := snapshot(); got != afterDelete {
		t.Fatal("repeated delete changed the stored row")
	}
	if err := database.Migrate(ctx, db); err != nil {
		t.Fatal(err)
	}
	if _, _, got := snapshot(); got != afterDelete {
		t.Fatal("migration replay changed passport photo data")
	}
	check(0)
	check(1)
}
