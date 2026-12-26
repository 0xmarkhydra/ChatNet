package main

import (
	"encoding/json"
	"net/http"
	"regexp"
	"strings"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

const maxFavoriteStickers = 200

var stickerSlugPattern = regexp.MustCompile(`^[a-z0-9_-]{1,64}$`)

type catalogSticker struct {
	Slug      string            `json:"slug"`
	PackSlug  string            `json:"packSlug"`
	Kind      string            `json:"kind"`
	Group     string            `json:"group"`
	ImageURL  string            `json:"imageUrl"`
	MemeViURL *string           `json:"memeViUrl,omitempty"`
	Labels    map[string]string `json:"labels"`
	Keywords  string            `json:"keywords"`
	Width     int               `json:"width"`
	Height    int               `json:"height"`
	SortOrder int               `json:"sortOrder"`
	Favorite  bool              `json:"favorite"`
}

type stickerPack struct {
	Slug       string            `json:"slug"`
	Name       map[string]string `json:"name"`
	CoverURL   string            `json:"coverUrl"`
	IsOfficial bool              `json:"isOfficial"`
	SortOrder  int               `json:"sortOrder"`
	Stickers   []catalogSticker  `json:"stickers"`
}

func (s *server) registerStickers(mux *http.ServeMux) {
	session := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("GET /api/stickers/packs", session(s.listStickerPacks))
	mux.Handle("GET /api/stickers/favorites", session(s.listStickerFavorites))
	mux.Handle("PUT /api/stickers/favorites/{slug}", session(s.setStickerFavorite))
	mux.Handle("DELETE /api/stickers/favorites/{slug}", session(s.deleteStickerFavorite))
}

func (s *server) listStickerPacks(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	packRows, err := s.db.Query(r.Context(), `
		SELECT slug, name_json, cover_url, is_official, sort_order
		FROM sticker_packs
		WHERE is_active
		ORDER BY sort_order ASC, id ASC
		LIMIT 50`)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load sticker packs")
		return
	}
	defer packRows.Close()

	packs := []stickerPack{}
	packIndex := map[string]int{}
	for packRows.Next() {
		var p stickerPack
		var nameRaw []byte
		if err := packRows.Scan(&p.Slug, &nameRaw, &p.CoverURL, &p.IsOfficial, &p.SortOrder); err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot load sticker packs")
			return
		}
		p.Name = decodeLabelMap(nameRaw)
		p.Stickers = []catalogSticker{}
		packIndex[p.Slug] = len(packs)
		packs = append(packs, p)
	}
	if packRows.Err() != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load sticker packs")
		return
	}

	itemRows, err := s.db.Query(r.Context(), `
		SELECT st.slug, p.slug, st.kind, st.group_key, st.image_url, st.meme_vi_url,
		       st.labels_json, st.keywords, st.width, st.height, st.sort_order,
		       (f.user_id IS NOT NULL) AS is_fav
		FROM stickers st
		JOIN sticker_packs p ON p.id = st.pack_id AND p.is_active
		LEFT JOIN user_sticker_favorites f ON f.sticker_id = st.id AND f.user_id = $1
		WHERE st.is_active
		ORDER BY p.sort_order ASC, st.sort_order ASC, st.id ASC
		LIMIT 1000`, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load stickers")
		return
	}
	defer itemRows.Close()

	favoriteSlugs := []string{}
	for itemRows.Next() {
		var st catalogSticker
		var labelsRaw []byte
		if err := itemRows.Scan(
			&st.Slug, &st.PackSlug, &st.Kind, &st.Group, &st.ImageURL, &st.MemeViURL,
			&labelsRaw, &st.Keywords, &st.Width, &st.Height, &st.SortOrder, &st.Favorite,
		); err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot load stickers")
			return
		}
		st.Labels = decodeLabelMap(labelsRaw)
		if idx, ok := packIndex[st.PackSlug]; ok {
			packs[idx].Stickers = append(packs[idx].Stickers, st)
		}
		if st.Favorite {
			favoriteSlugs = append(favoriteSlugs, st.Slug)
		}
	}
	if itemRows.Err() != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load stickers")
		return
	}

	w.Header().Set("Cache-Control", "private, max-age=60")
	httpx.JSON(w, http.StatusOK, map[string]any{
		"packs":         packs,
		"favoriteSlugs": favoriteSlugs,
	})
}

func (s *server) listStickerFavorites(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), `
		SELECT st.slug
		FROM user_sticker_favorites f
		JOIN stickers st ON st.id = f.sticker_id AND st.is_active
		WHERE f.user_id = $1
		ORDER BY f.created_at DESC
		LIMIT $2`, claims.UserID, maxFavoriteStickers)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load favorite stickers")
		return
	}
	defer rows.Close()
	slugs := []string{}
	for rows.Next() {
		var slug string
		if err := rows.Scan(&slug); err != nil {
			httpx.Error(w, http.StatusServiceUnavailable, "cannot load favorite stickers")
			return
		}
		slugs = append(slugs, slug)
	}
	if rows.Err() != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load favorite stickers")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]any{"slugs": slugs})
}

func (s *server) setStickerFavorite(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	slug := strings.ToLower(strings.TrimSpace(r.PathValue("slug")))
	if !stickerSlugPattern.MatchString(slug) {
		httpx.Error(w, http.StatusBadRequest, "invalid sticker slug")
		return
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save favorite sticker")
		return
	}
	defer tx.Rollback(r.Context())

	var uid int64
	if err := tx.QueryRow(r.Context(), `SELECT id FROM users WHERE id=$1 FOR UPDATE`, claims.UserID).Scan(&uid); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save favorite sticker")
		return
	}
	var stickerID int64
	if err := tx.QueryRow(r.Context(), `SELECT id FROM stickers WHERE slug=$1 AND is_active`, slug).Scan(&stickerID); err != nil {
		httpx.Error(w, http.StatusNotFound, "sticker not found")
		return
	}
	var count int
	if err := tx.QueryRow(r.Context(), `SELECT count(*) FROM user_sticker_favorites WHERE user_id=$1`, claims.UserID).Scan(&count); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save favorite sticker")
		return
	}
	var exists bool
	_ = tx.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM user_sticker_favorites WHERE user_id=$1 AND sticker_id=$2)`, claims.UserID, stickerID).Scan(&exists)
	if !exists && count >= maxFavoriteStickers {
		httpx.Error(w, http.StatusBadRequest, "favorite sticker limit reached")
		return
	}
	if _, err := tx.Exec(r.Context(), `
		INSERT INTO user_sticker_favorites (user_id, sticker_id)
		VALUES ($1, $2)
		ON CONFLICT (user_id, sticker_id) DO NOTHING`, claims.UserID, stickerID); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save favorite sticker")
		return
	}
	if err := tx.Commit(r.Context()); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save favorite sticker")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]any{"slug": slug, "favorite": true})
}

func (s *server) deleteStickerFavorite(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	slug := strings.ToLower(strings.TrimSpace(r.PathValue("slug")))
	if !stickerSlugPattern.MatchString(slug) {
		httpx.Error(w, http.StatusBadRequest, "invalid sticker slug")
		return
	}
	if _, err := s.db.Exec(r.Context(), `
		DELETE FROM user_sticker_favorites f
		USING stickers st
		WHERE f.sticker_id = st.id AND f.user_id = $1 AND st.slug = $2`, claims.UserID, slug); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot remove favorite sticker")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, http.StatusOK, map[string]any{"slug": slug, "favorite": false})
}

func decodeLabelMap(raw []byte) map[string]string {
	out := map[string]string{}
	_ = json.Unmarshal(raw, &out)
	return out
}
