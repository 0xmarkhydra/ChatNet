package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"log"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type historyEntry struct {
	ID             uuid.UUID `json:"id"`
	Text           string    `json:"text"`
	Target         string    `json:"target"`
	TranslatedText string    `json:"translatedText"`
	Favorite       bool      `json:"favorite"`
	CreatedAt      time.Time `json:"createdAt"`
}

const historyVisible = "(favorite OR created_at > NOW()-INTERVAL '90 days')"

func (s *server) mountTranslationHistory(mux *http.ServeMux) {
	for pattern, h := range map[string]http.HandlerFunc{
		"GET /api/translate/history":                 s.listTranslationHistory,
		"GET /api/translate/history/settings":        s.getHistorySettings,
		"PUT /api/translate/history/settings":        s.setHistorySettings,
		"PATCH /api/translate/history/{id}/favorite": s.favoriteHistory,
		"DELETE /api/translate/history/{id}":         s.deleteHistoryEntry,
		"DELETE /api/translate/history":              s.deleteHistory,
	} {
		mux.Handle(pattern, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
}

func historyUser(w http.ResponseWriter, r *http.Request) int64 {
	w.Header().Set("Cache-Control", "no-store")
	claims, _ := authx.ClaimsFromContext(r.Context())
	return claims.UserID
}

func (s *server) getHistorySettings(w http.ResponseWriter, r *http.Request) {
	user := historyUser(w, r)
	var enabled bool
	if e := s.db.QueryRow(r.Context(), "SELECT COALESCE((SELECT enabled FROM translation_history_settings WHERE user_id=$1),true)", user).Scan(&enabled); e != nil {
		httpx.Error(w, 503, "cannot load history settings")
		return
	}
	httpx.JSON(w, 200, map[string]bool{"enabled": enabled})
}

func (s *server) setHistorySettings(w http.ResponseWriter, r *http.Request) {
	user := historyUser(w, r)
	var body struct {
		Enabled *bool `json:"enabled"`
	}
	if json.NewDecoder(r.Body).Decode(&body) != nil || body.Enabled == nil {
		httpx.Error(w, 400, "enabled is required")
		return
	}
	if _, e := s.db.Exec(r.Context(), "INSERT INTO translation_history_settings(user_id,enabled) VALUES($1,$2) ON CONFLICT(user_id) DO UPDATE SET enabled=EXCLUDED.enabled", user, *body.Enabled); e != nil {
		httpx.Error(w, 503, "cannot update history settings")
		return
	}
	httpx.JSON(w, 200, map[string]bool{"enabled": *body.Enabled})
}

func historyCursor(entry historyEntry) string {
	return base64.RawURLEncoding.EncodeToString([]byte(entry.CreatedAt.UTC().Format(time.RFC3339Nano) + "|" + entry.ID.String()))
}

func (s *server) listTranslationHistory(w http.ResponseWriter, r *http.Request) {
	user := historyUser(w, r)
	q := r.URL.Query()
	limit := 30
	if raw := q.Get("limit"); raw != "" {
		n, e := strconv.Atoi(raw)
		if e != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	search := strings.TrimSpace(q.Get("q"))
	if len(search) > 800 {
		httpx.Error(w, 400, "search too long")
		return
	}
	favorites := false
	if raw := q.Get("favorites"); raw != "" {
		value, e := strconv.ParseBool(raw)
		if e != nil {
			httpx.Error(w, 400, "invalid favorites")
			return
		}
		favorites = value
	}
	var before *time.Time
	var beforeID *uuid.UUID
	if raw := q.Get("cursor"); raw != "" {
		decoded, e := base64.RawURLEncoding.DecodeString(raw)
		if e != nil {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		a, b, ok := strings.Cut(string(decoded), "|")
		ts, e := time.Parse(time.RFC3339Nano, a)
		id, e2 := uuid.Parse(b)
		if !ok || e != nil || e2 != nil {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		before = &ts
		beforeID = &id
	}
	rows, e := s.db.Query(r.Context(), `SELECT id,source_text,target_language,translated_text,favorite,created_at
 FROM translation_history WHERE user_id=$1 AND `+historyVisible+`
 AND (NOT $2 OR favorite)
 AND ($3='' OR strpos(lower(source_text),lower($3))>0 OR strpos(lower(translated_text),lower($3))>0)
 AND ($4::timestamptz IS NULL OR (created_at,id)<($4,$5::uuid))
 ORDER BY created_at DESC,id DESC LIMIT $6`, user, favorites, search, before, beforeID, limit+1)
	if e != nil {
		httpx.Error(w, 503, "cannot load history")
		return
	}
	defer rows.Close()
	items := make([]historyEntry, 0, limit)
	for rows.Next() {
		var v historyEntry
		if e = rows.Scan(&v.ID, &v.Text, &v.Target, &v.TranslatedText, &v.Favorite, &v.CreatedAt); e != nil {
			httpx.Error(w, 503, "cannot load history")
			return
		}
		items = append(items, v)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load history")
		return
	}
	var next *string
	if len(items) > limit {
		items = items[:limit]
		c := historyCursor(items[limit-1])
		next = &c
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}

func (s *server) favoriteHistory(w http.ResponseWriter, r *http.Request) {
	user := historyUser(w, r)
	id, e := uuid.Parse(r.PathValue("id"))
	var body struct {
		Favorite *bool `json:"favorite"`
	}
	if e != nil || id == uuid.Nil || json.NewDecoder(r.Body).Decode(&body) != nil || body.Favorite == nil {
		httpx.Error(w, 400, "invalid favorite")
		return
	}
	tag, e := s.db.Exec(r.Context(), "UPDATE translation_history SET favorite=$3 WHERE user_id=$1 AND id=$2 AND "+historyVisible, user, id, *body.Favorite)
	if e != nil {
		httpx.Error(w, 503, "cannot update favorite")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "history entry not found")
		return
	}
	httpx.JSON(w, 200, map[string]bool{"favorite": *body.Favorite})
}

func (s *server) deleteHistoryEntry(w http.ResponseWriter, r *http.Request) {
	user := historyUser(w, r)
	id, e := uuid.Parse(r.PathValue("id"))
	if e != nil || id == uuid.Nil {
		httpx.Error(w, 400, "invalid history id")
		return
	}
	tag, e := s.db.Exec(r.Context(), "DELETE FROM translation_history WHERE user_id=$1 AND id=$2", user, id)
	if e != nil {
		httpx.Error(w, 503, "cannot delete history")
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "history entry not found")
		return
	}
	w.WriteHeader(204)
}

func (s *server) deleteHistory(w http.ResponseWriter, r *http.Request) {
	user := historyUser(w, r)
	if _, e := s.db.Exec(r.Context(), "DELETE FROM translation_history WHERE user_id=$1", user); e != nil {
		httpx.Error(w, 503, "cannot delete history")
		return
	}
	w.WriteHeader(204)
}

var errHistoryConflict = errors.New("history id already used for different text or target")

func lookupHistory(ctx context.Context, db interface {
	QueryRow(context.Context, string, ...any) pgx.Row
}, user int64, id uuid.UUID, text, target string) (string, bool, error) {
	var storedText, storedTarget, value string
	e := db.QueryRow(ctx, "SELECT source_text,target_language,translated_text FROM translation_history WHERE user_id=$1 AND id=$2 AND "+historyVisible, user, id).Scan(&storedText, &storedTarget, &value)
	if errors.Is(e, pgx.ErrNoRows) {
		return "", false, nil
	}
	if e != nil {
		return "", false, e
	}
	if text != storedText || target != storedTarget {
		return "", false, errHistoryConflict
	}
	return value, true, nil
}

func (s *server) saveHistory(ctx context.Context, user int64, id uuid.UUID, text, target, value string) (string, error) {
	tx, e := s.db.Begin(ctx)
	if e != nil {
		return "", e
	}
	defer tx.Rollback(ctx)
	// Serialize saves with the setting update, ensuring opt-out is observed.
	if _, e = tx.Exec(ctx, "INSERT INTO translation_history_settings(user_id) VALUES($1) ON CONFLICT DO NOTHING", user); e != nil {
		return "", e
	}
	var enabled bool
	if e = tx.QueryRow(ctx, "SELECT enabled FROM translation_history_settings WHERE user_id=$1 FOR UPDATE", user).Scan(&enabled); e != nil {
		return "", e
	}
	if enabled {
		if _, e = tx.Exec(ctx, "DELETE FROM translation_history WHERE user_id=$1 AND id=$2 AND NOT "+historyVisible, user, id); e != nil {
			return "", e
		}
		if _, e = tx.Exec(ctx, "INSERT INTO translation_history(user_id,id,source_text,target_language,translated_text) VALUES($1,$2,$3,$4,$5) ON CONFLICT(user_id,id) DO NOTHING", user, id, text, target, value); e != nil {
			return "", e
		}
		stored, ok, e := lookupHistory(ctx, tx, user, id, text, target)
		if e != nil {
			return "", e
		}
		if !ok {
			return "", pgx.ErrNoRows
		}
		value = stored
	}
	return value, tx.Commit(ctx)
}

func historyError(w http.ResponseWriter, e error) {
	if errors.Is(e, errHistoryConflict) {
		httpx.Error(w, 409, "history id already used")
		return
	}
	httpx.Error(w, 503, "translation history unavailable")
}

func (s *server) purgeTranslationHistory(ctx context.Context) error {
	_, e := s.db.Exec(ctx, "DELETE FROM translation_history WHERE NOT favorite AND created_at<=NOW()-INTERVAL '90 days'")
	return e
}

func (s *server) runHistoryCleanup(ctx context.Context) {
	ticker := time.NewTicker(time.Hour)
	defer ticker.Stop()
	for {
		work, cancel := context.WithTimeout(ctx, time.Minute)
		if e := s.purgeTranslationHistory(work); e != nil {
			log.Print("translation history cleanup failed")
		}
		cancel()
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
