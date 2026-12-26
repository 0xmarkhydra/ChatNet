package main

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"chatnet/internal/authx"
)

func TestStickerSlugValidation(t *testing.T) {
	valid := []string{"sovi-hi", "meme-brain-lag", "pack_1", "a"}
	for _, s := range valid {
		if !stickerSlugPattern.MatchString(s) {
			t.Errorf("expected valid slug %q", s)
		}
	}
	invalid := []string{"", "../etc/passwd", "Bad Upper", "slug with space", "a/b", "x?y=1"}
	for _, s := range invalid {
		if stickerSlugPattern.MatchString(s) {
			t.Errorf("expected invalid slug %q", s)
		}
	}
}

func TestStickerFavoriteRejectsInvalidSlug(t *testing.T) {
	s := &server{jwtSecret: contractSecret}
	token, err := authx.Sign(contractSecret, 1, "test", "Test User", "sess-1")
	if err != nil {
		t.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("PUT /api/stickers/favorites/{slug}", authx.Middleware(contractSecret, http.HandlerFunc(s.setStickerFavorite)))
	mux.Handle("DELETE /api/stickers/favorites/{slug}", authx.Middleware(contractSecret, http.HandlerFunc(s.deleteStickerFavorite)))
	for _, method := range []string{http.MethodPut, http.MethodDelete} {
		rec := httptest.NewRecorder()
		req := httptest.NewRequest(method, "/api/stickers/favorites/BAD!SLUG", nil)
		req.Header.Set("Authorization", "Bearer "+token)
		mux.ServeHTTP(rec, req)
		if rec.Code != http.StatusBadRequest {
			t.Fatalf("%s invalid slug: got %d, want 400", method, rec.Code)
		}
	}
}

func TestDecodeLabelMap(t *testing.T) {
	got := decodeLabelMap([]byte(`{"vi":"Chào nhé","en":"Wave hello"}`))
	if got["vi"] != "Chào nhé" || got["en"] != "Wave hello" {
		t.Fatalf("unexpected label map: %#v", got)
	}
	empty := decodeLabelMap([]byte(`not-json`))
	if len(empty) != 0 {
		t.Fatalf("expected empty map on invalid json, got %#v", empty)
	}
}
