package main

import (
	"encoding/json"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

type savedPlace struct {
	ID        int64     `json:"id"`
	PlaceKey  string    `json:"placeKey"`
	Name      string    `json:"name"`
	Category  string    `json:"category"`
	Address   string    `json:"address"`
	Note      string    `json:"note"`
	Lat       *float64  `json:"lat,omitempty"`
	Lng       *float64  `json:"lng,omitempty"`
	CreatedAt time.Time `json:"createdAt"`
}

func validPlaceCategory(cat string) bool {
	switch cat {
	case "food", "cafe", "hotel", "attraction", "shop", "other":
		return true
	}
	return false
}

func (s *server) registerSavedPlaces(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("GET /api/places/saved", wrap(s.listSavedPlaces))
	mux.Handle("POST /api/places/saved", wrap(s.savePlace))
	mux.Handle("DELETE /api/places/saved/{id}", wrap(s.deleteSavedPlace))
}

func (s *server) listSavedPlaces(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	category := strings.TrimSpace(r.URL.Query().Get("category"))
	if category != "" && !validPlaceCategory(category) {
		httpx.Error(w, http.StatusBadRequest, "invalid place category")
		return
	}
	rows, err := s.db.Query(r.Context(), `
		SELECT id, place_key, name, category, address, note, lat, lng, created_at
		FROM saved_custom_places
		WHERE user_id=$1 AND ($2='' OR category=$2)
		ORDER BY created_at DESC, id DESC
		LIMIT 200
	`, claims.UserID, category)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load saved places")
		return
	}
	defer rows.Close()
	items := []savedPlace{}
	for rows.Next() {
		var p savedPlace
		if err := rows.Scan(&p.ID, &p.PlaceKey, &p.Name, &p.Category, &p.Address, &p.Note, &p.Lat, &p.Lng, &p.CreatedAt); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot scan saved place")
			return
		}
		items = append(items, p)
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) savePlace(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var input struct {
		PlaceKey string   `json:"placeKey"`
		Name     string   `json:"name"`
		Category string   `json:"category"`
		Address  string   `json:"address"`
		Note     string   `json:"note"`
		Lat      *float64 `json:"lat"`
		Lng      *float64 `json:"lng"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&input); err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid request body")
		return
	}
	input.PlaceKey = strings.TrimSpace(input.PlaceKey)
	input.Name = strings.TrimSpace(input.Name)
	input.Category = strings.TrimSpace(input.Category)
	if input.Category == "" {
		input.Category = "other"
	}
	if input.Name == "" || len([]rune(input.Name)) > 160 || !validPlaceCategory(input.Category) {
		httpx.Error(w, http.StatusBadRequest, "invalid place fields")
		return
	}
	if input.PlaceKey == "" {
		input.PlaceKey = strings.ToLower(input.Name)
	}
	var p savedPlace
	err := s.db.QueryRow(r.Context(), `
		INSERT INTO saved_custom_places (user_id, place_key, name, category, address, note, lat, lng)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
		ON CONFLICT (user_id, place_key) DO UPDATE SET
			name = EXCLUDED.name,
			category = EXCLUDED.category,
			address = EXCLUDED.address,
			note = EXCLUDED.note,
			lat = EXCLUDED.lat,
			lng = EXCLUDED.lng
		RETURNING id, place_key, name, category, address, note, lat, lng, created_at
	`, claims.UserID, input.PlaceKey, input.Name, input.Category, strings.TrimSpace(input.Address), strings.TrimSpace(input.Note), input.Lat, input.Lng).
		Scan(&p.ID, &p.PlaceKey, &p.Name, &p.Category, &p.Address, &p.Note, &p.Lat, &p.Lng, &p.CreatedAt)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save place")
		return
	}
	httpx.JSON(w, http.StatusCreated, p)
}

func (s *server) deleteSavedPlace(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	res, err := s.db.Exec(r.Context(), `DELETE FROM saved_custom_places WHERE id=$1 AND user_id=$2`, id, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot delete saved place")
		return
	}
	if res.RowsAffected() == 0 {
		httpx.Error(w, http.StatusNotFound, "saved place not found")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
