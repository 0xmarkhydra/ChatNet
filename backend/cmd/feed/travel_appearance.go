package main

import (
	"encoding/json"
	"net/http"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

const (
	maxPassportStickers = 6
	maxPassportTagline  = 40
)

type passportSlotSpec struct {
	Target string
	X      float64
	Y      float64
	Scale  float64
	Rotate float64
}

// Canonical fixed slots keep passport layouts lightweight, overlap-free, and
// identical across web, mobile, and exported cards.
var passportSlots = map[string]passportSlotSpec{
	"cover-tl": {Target: "cover", X: 18, Y: 16, Scale: 0.9, Rotate: -10},
	"cover-tr": {Target: "cover", X: 84, Y: 16, Scale: 0.9, Rotate: 9},
	"cover-bl": {Target: "cover", X: 18, Y: 78, Scale: 0.9, Rotate: 8},
	"cover-br": {Target: "cover", X: 84, Y: 78, Scale: 0.9, Rotate: -9},
	"id-tr":    {Target: "identity", X: 84, Y: 22, Scale: 0.85, Rotate: 8},
	"id-br":    {Target: "identity", X: 84, Y: 76, Scale: 0.85, Rotate: -7},
}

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

func validPassportDesignID(id string) bool {
	return len(id) == 2 && id[0] >= '0' && id[0] <= '9' && id[1] >= '0' && id[1] <= '9'
}

func normalizePassportAppearance(in passportAppearance) (passportAppearance, bool) {
	out := defaultPassportAppearance()
	if in.DesignID != nil {
		id := strings.TrimSpace(*in.DesignID)
		if id != "" {
			if !validPassportDesignID(id) {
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
		slotID := strings.TrimSpace(st.ID)
		spec, ok := passportSlots[slotID]
		if !ok || seen[slotID] {
			return out, false
		}
		seen[slotID] = true
		url := strings.TrimSpace(st.URL)
		if !validPassportStickerURL(url) {
			return out, false
		}
		// Always snap to the canonical fixed slot position/size/tilt.
		out.Stickers = append(out.Stickers, passportStickerPlacement{
			ID:     slotID,
			URL:    url,
			Target: spec.Target,
			X:      spec.X,
			Y:      spec.Y,
			Scale:  spec.Scale,
			Rotate: spec.Rotate,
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
