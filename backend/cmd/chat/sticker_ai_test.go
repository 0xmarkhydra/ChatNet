package main

import (
	"bytes"
	"context"
	"image"
	"image/color"
	"image/png"
	"net/http"
	"net/http/httptest"
	"testing"
)

func stickerTestPNG(t *testing.T) []byte {
	t.Helper()
	var buf bytes.Buffer
	img := image.NewNRGBA(image.Rect(0, 0, 4, 4))
	img.SetNRGBA(1, 1, color.NRGBA{R: 120, A: 255})
	if err := png.Encode(&buf, img); err != nil {
		t.Fatal(err)
	}
	return buf.Bytes()
}

func TestStickerAIPhotoValidation(t *testing.T) {
	if !validStickerPhoto(stickerTestPNG(t)) {
		t.Fatal("valid PNG rejected")
	}
	if validStickerPhoto([]byte("<svg/>")) {
		t.Fatal("SVG accepted")
	}
	if validStickerPhoto([]byte("not an image")) {
		t.Fatal("invalid image accepted")
	}
}

func TestStickerAICutProvider(t *testing.T) {
	photo := stickerTestPNG(t)
	provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost || r.Header.Get("X-API-Key") != "test-key" {
			t.Error("incorrect provider request")
			w.WriteHeader(400)
			return
		}
		if err := r.ParseMultipartForm(1 << 20); err != nil {
			t.Error(err)
			w.WriteHeader(400)
			return
		}
		defer r.MultipartForm.RemoveAll()
		if r.FormValue("format") != "png" || r.FormValue("crop") != "true" || r.FormValue("size") != "preview" {
			t.Error("incorrect sticker options")
		}
		file, _, err := r.FormFile("image_file")
		if err != nil {
			t.Error(err)
			w.WriteHeader(400)
			return
		}
		defer file.Close()
		if _, err = png.Decode(file); err != nil {
			t.Error(err)
			w.WriteHeader(400)
			return
		}
		w.Header().Set("Content-Type", "image/png")
		_, _ = w.Write(photo)
	}))
	defer provider.Close()
	result, err := cutSticker(context.Background(), provider.Client(), provider.URL, "test-key", photo)
	if err != nil || !bytes.Equal(result, photo) {
		t.Fatalf("unexpected result: %v", err)
	}
}

func TestStickerAIRejectsInvalidResponse(t *testing.T) {
	for _, status := range []int{200, 429, 500} {
		provider := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			w.WriteHeader(status)
			_, _ = w.Write([]byte("not png"))
		}))
		_, err := cutSticker(context.Background(), provider.Client(), provider.URL, "test-key", stickerTestPNG(t))
		provider.Close()
		if err == nil {
			t.Fatalf("invalid provider response accepted, status %d", status)
		}
	}
}
