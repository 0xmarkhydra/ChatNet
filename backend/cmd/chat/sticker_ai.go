package main

import (
	"bytes"
	"context"
	"fmt"
	"image"
	_ "image/jpeg"
	"image/png"
	"io"
	"mime/multipart"
	"net/http"
	"os"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/ratelimit"
)

const stickerInputLimit = 8 << 20
const stickerOutputLimit = 4 << 20

var stickerAIClient = &http.Client{
	Timeout:       35 * time.Second,
	CheckRedirect: func(_ *http.Request, _ []*http.Request) error { return http.ErrUseLastResponse },
}

func validStickerPhoto(data []byte) bool {
	cfg, format, err := image.DecodeConfig(bytes.NewReader(data))
	return err == nil && (format == "jpeg" || format == "png") && cfg.Width > 0 && cfg.Height > 0 &&
		cfg.Width <= 8000 && cfg.Height <= 8000 && int64(cfg.Width)*int64(cfg.Height) <= 25000000
}

func cutSticker(ctx context.Context, client *http.Client, endpoint, key string, data []byte) ([]byte, error) {
	var body bytes.Buffer
	form := multipart.NewWriter(&body)
	part, err := form.CreateFormFile("image_file", "photo")
	if err != nil {
		return nil, err
	}
	if _, err = part.Write(data); err != nil {
		return nil, err
	}
	for name, value := range map[string]string{"size": "preview", "format": "png", "crop": "true", "crop_margin": "5%"} {
		if err = form.WriteField(name, value); err != nil {
			return nil, err
		}
	}
	if err = form.Close(); err != nil {
		return nil, err
	}
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, endpoint, &body)
	if err != nil {
		return nil, err
	}
	req.Header.Set("X-API-Key", key)
	req.Header.Set("Content-Type", form.FormDataContentType())
	res, err := client.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("background removal HTTP %d", res.StatusCode)
	}
	result, err := io.ReadAll(io.LimitReader(res.Body, stickerOutputLimit+1))
	if err != nil || len(result) > stickerOutputLimit {
		return nil, fmt.Errorf("invalid background removal response")
	}
	cfg, err := png.DecodeConfig(bytes.NewReader(result))
	if err != nil || cfg.Width < 1 || cfg.Height < 1 || cfg.Width > 2048 || cfg.Height > 2048 {
		return nil, fmt.Errorf("invalid sticker PNG")
	}
	// Decode the bounded PNG to reject corrupt responses, then return only the processed image.
	if _, err = png.Decode(bytes.NewReader(result)); err != nil {
		return nil, fmt.Errorf("invalid sticker PNG")
	}
	return result, nil
}

func (s *server) createAISticker(w http.ResponseWriter, r *http.Request) {
	key := strings.TrimSpace(os.Getenv("REMOVE_BG_API_KEY"))
	if key == "" {
		httpx.Error(w, 503, "sticker AI unavailable")
		return
	}
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "unauthorized")
		return
	}
	data, err := io.ReadAll(http.MaxBytesReader(w, r.Body, stickerInputLimit))
	if err != nil || !validStickerPhoto(data) {
		httpx.Error(w, 400, "invalid sticker photo")
		return
	}
	// Fail closed when the shared limiter is unavailable; this is a billable provider.
	if s.redis == nil {
		httpx.Error(w, 503, "sticker AI unavailable")
		return
	}
	limiter := ratelimit.Limiter{Redis: s.redis}
	allowed, _, err := limiter.Allow(r.Context(), "sticker-ai-user", fmt.Sprint(claims.UserID), 5, time.Hour)
	if err != nil {
		httpx.Error(w, 503, "sticker AI unavailable")
		return
	}
	if !allowed {
		httpx.Error(w, 429, "sticker AI rate limit")
		return
	}
	allowed, _, err = limiter.Allow(r.Context(), "sticker-ai-global", "all", 100, time.Hour)
	if err != nil {
		httpx.Error(w, 503, "sticker AI unavailable")
		return
	}
	if !allowed {
		httpx.Error(w, 429, "sticker AI rate limit")
		return
	}
	result, err := cutSticker(r.Context(), stickerAIClient, "https://api.remove.bg/v1.0/removebg", key, data)
	if err != nil {
		httpx.Error(w, 502, "sticker AI processing failed")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", "image/png")
	w.Header().Set("X-Content-Type-Options", "nosniff")
	_, _ = w.Write(result)
}
