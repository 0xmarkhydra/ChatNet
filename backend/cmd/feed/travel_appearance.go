package main

import (
	"encoding/json"
	"math"
	"net/http"
	"regexp"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

const (
	maxPassportStickers = 8
	maxPassportTagline  = 40
)

var (
	passportDesignPattern    = regexp.MustCompile(`^[0-9]{2}$`)
	passportStickerIDPattern = regexp.MustCompile(`^[a-zA-Z0-9_-]{1,32}$`)
)

type passportStickerPlacement struct {
	ID     string  `json:"id"`
	URL    string  `json:"url"`
	Target string  `json:"target"`
	X      float64 `json:"x"`
	Y      float64 `json:"y"`
	Scale  float64 `json:"scale"`
	Rotate float64 `json:"rotate"`
}

type passportAppearance struct {
	DesignID *string                    `json:"designId"`
	Material string                     `json:"material"`
	Foil     string                     `json:"foil"`
	Tagline  string                     `json:"tagline"`
	Stickers []passportStickerPlacement `json:"stickers"`
}

func defaultPassportAppearance() passportAppearance {
	return passportAppearance{
		Material: "leather",
		Foil:     "sky",
		Tagline:  "",
		Stickers: []passportStickerPlacement{},
	}
}

func validPassportStickerURL(raw string) bool {
	if !strings.HasPrefix(raw, "/stickers/") || strings.Contains(raw, "..") || len(raw) > 160 {
		return false
	}
	return strings.HasSuffix(raw, ".webp") || strings.HasSuffix(raw, ".png")
}

func normalizePassportAppearance(in passportAppearance) (passportAppearance, bool) {
	out := defaultPassportAppearance()
	if in.DesignID != nil {
		id := strings.TrimSpace(*in.DesignID)
		if id != "" {
			if !passportDesignPattern.MatchString(id) {
				return out, false
			}
			out.DesignID = &id
		}
	}
	if in.Material != "" {
		if in.Material != "leather" && in.Material != "fabric" && in.Material != "plastic" {
			return out, false
		}
		out.Material = in.Material
	}
	if in.Foil != "" {
		if in.Foil != "sky" && in.Foil != "gold" && in.Foil != "rose" && in.Foil != "emerald" {
			return out, false
		}
		out.Foil = in.Foil
	}
	tagline := strings.TrimSpace(in.Tagline)
	if !utf8.ValidString(tagline) || utf8.RuneCountInString(tagline) > maxPassportTagline || strings.IndexFunc(tagline, unicode.IsControl) >= 0 {
		return out, false
	}
	out.Tagline = tagline
	if len(in.Stickers) > maxPassportStickers {
		return out, false
	}
	seen := make(map[string]bool, len(in.Stickers))
	out.Stickers = make([]passportStickerPlacement, 0, len(in.Stickers))
	for _, st := range in.Stickers {
		id := strings.TrimSpace(st.ID)
		if !passportStickerIDPattern.MatchString(id) || seen[id] {
			return out, false
		}
		seen[id] = true
		url := strings.TrimSpace(st.URL)
		if !validPassportStickerURL(url) {
			return out, false
		}
		target := st.Target
		if target == "" {
			target = "cover"
		}
		if target != "cover" && target != "identity" {
			return out, false
		}
		if math.IsNaN(st.X) || math.IsInf(st.X, 0) || math.IsNaN(st.Y) || math.IsInf(st.Y, 0) ||
			math.IsNaN(st.Scale) || math.IsInf(st.Scale, 0) || math.IsNaN(st.Rotate) || math.IsInf(st.Rotate, 0) {
			return out, false
		}
		x := math.Max(8, math.Min(92, st.X))
		y := math.Max(8, math.Min(92, st.Y))
		scale := st.Scale
		if scale == 0 {
			scale = 1
		}
		scale = math.Max(0.6, math.Min(1.6, scale))
		rotate := math.Max(-45, math.Min(45, st.Rotate))
		out.Stickers = append(out.Stickers, passportStickerPlacement{
			ID: id, URL: url, Target: target, X: x, Y: y, Scale: scale, Rotate: rotate,
		})
	}
	return out, true
}

func decodePassportAppearance(raw []byte) *passportAppearance {
	if len(raw) == 0 {
		return nil
	}
	var parsed passportAppearance
	if json.Unmarshal(raw, &parsed) != nil {
		return nil
	}
	normalized, ok := normalizePassportAppearance(parsed)
	if !ok {
		return nil
	}
	return &normalized
}

func (s *server) updateTravelAppearance(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	var body passportAppearance
	if !travelDecode(w, r, &body) {
		return
	}
	normalized, ok := normalizePassportAppearance(body)
	if !ok {
		httpx.Error(w, 400, "invalid passport appearance")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-settings", 30, time.Minute) {
		return
	}
	raw, err := json.Marshal(normalized)
	if err != nil {
		httpx.Error(w, 500, "cannot encode passport appearance")
		return
	}
	_, err = s.db.Exec(r.Context(), `
		INSERT INTO travel_passport_settings(user_id, appearance_json)
		VALUES($1, $2::jsonb)
		ON CONFLICT(user_id) DO UPDATE SET appearance_json = EXCLUDED.appearance_json`,
		claims.UserID, raw)
	if err != nil {
		httpx.Error(w, 503, "travel settings unavailable")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeTrips, claims.UserID)
	httpx.JSON(w, 200, normalized)
}
