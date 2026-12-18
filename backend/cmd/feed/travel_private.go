package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"golang.org/x/text/language"
)

type privateTravelNote struct {
	ID        string    `json:"id"`
	Content   string    `json:"content"`
	CreatedAt time.Time `json:"createdAt"`
	UpdatedAt time.Time `json:"updatedAt"`
}

func validTravelNote(content string) bool {
	return utf8.ValidString(content) && utf8.RuneCountInString(content) >= 1 &&
		utf8.RuneCountInString(content) <= 2000 && strings.TrimSpace(content) != "" &&
		strings.IndexFunc(content, func(r rune) bool {
			return unicode.IsControl(r) && r != '\n' && r != '\r' && r != '\t'
		}) < 0
}

func validTravelWish(code string) bool {
	if knownTravelProvince(code) {
		return true
	}
	region, err := language.ParseRegion(code)
	return err == nil && len(code) == 2 && region.String() == code && region.IsCountry()
}

func travelNoteCursor(value string) (time.Time, uuid.UUID, bool) {
	date, id, ok := strings.Cut(value, "/")
	if !ok {
		return time.Time{}, uuid.Nil, false
	}
	at, e1 := time.Parse(time.RFC3339Nano, date)
	key, e2 := uuid.Parse(id)
	return at, key, e1 == nil && e2 == nil && key != uuid.Nil
}

func (s *server) travelPrivateUser(w http.ResponseWriter, r *http.Request, bucket string, limit int64) (int64, bool) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return 0, false
	}
	if !s.allowFeedWrite(w, r, bucket, limit, time.Minute) {
		return 0, false
	}
	return claims.UserID, true
}

func (s *server) listTravelNotes(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-read", 60)
	if !ok {
		return
	}
	limit, before, cursor, ok := travelPageParams(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT id::text,note,created_at,updated_at FROM travel_journal_notes
		WHERE user_id=$1 AND NOT shared AND ($2::timestamptz IS NULL OR (created_at,id)<($2::timestamptz,$3::uuid))
		ORDER BY created_at DESC,id DESC LIMIT $4`, userID, before, cursor, limit+1)
	if err != nil {
		httpx.Error(w, 503, "travel notes unavailable")
		return
	}
	defer rows.Close()
	notes := []privateTravelNote{}
	for rows.Next() {
		var note privateTravelNote
		if err := rows.Scan(&note.ID, &note.Content, &note.CreatedAt, &note.UpdatedAt); err != nil {
			httpx.Error(w, 503, "travel notes unavailable")
			return
		}
		notes = append(notes, note)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "travel notes unavailable")
		return
	}
	var next *string
	if len(notes) > limit {
		notes = notes[:limit]
		last := notes[len(notes)-1]
		value := last.CreatedAt.UTC().Format(time.RFC3339Nano) + "/" + last.ID
		next = &value
	}
	httpx.JSON(w, 200, map[string]any{"notes": notes, "nextCursor": next})
}

func (s *server) putTravelNote(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-write", 30)
	if !ok {
		return
	}
	id, err := uuid.Parse(r.PathValue("id"))
	if err != nil || id == uuid.Nil {
		httpx.Error(w, 400, "invalid note id")
		return
	}
	var body struct {
		Content string `json:"content"`
	}
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 32<<10))
	d.DisallowUnknownFields()
	if d.Decode(&body) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return
	}
	body.Content = strings.TrimSpace(body.Content)
	if !validTravelNote(body.Content) {
		httpx.Error(w, 400, "invalid note")
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	note := privateTravelNote{ID: id.String()}
	version := r.URL.Query().Get("version")
	if version == "new" {
		err = s.db.QueryRow(ctx, `INSERT INTO travel_journal_notes(user_id,id,day,note,shared) VALUES($1,$2::uuid,(NOW() AT TIME ZONE 'UTC')::date,$3,false)
			ON CONFLICT(user_id,id) DO NOTHING RETURNING note,created_at,updated_at`, userID, note.ID, body.Content).
			Scan(&note.Content, &note.CreatedAt, &note.UpdatedAt)
	} else {
		at, parseErr := time.Parse(time.RFC3339Nano, version)
		if parseErr != nil {
			httpx.Error(w, 400, "note version required")
			return
		}
		err = s.db.QueryRow(ctx, `UPDATE travel_journal_notes SET note=$3,
			updated_at=CASE WHEN note=$3 THEN updated_at ELSE GREATEST(updated_at+interval '1 microsecond',clock_timestamp()) END
			WHERE user_id=$1 AND id=$2::uuid AND NOT shared AND updated_at=$4
			RETURNING note,created_at,updated_at`, userID, note.ID, body.Content, at).
			Scan(&note.Content, &note.CreatedAt, &note.UpdatedAt)
	}
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "travel note version conflict")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "travel note unavailable")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeJournal, userID)
	httpx.JSON(w, 200, note)
}

func (s *server) deleteTravelNote(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-write", 30)
	if !ok {
		return
	}
	id, err := uuid.Parse(r.PathValue("id"))
	if err != nil || id == uuid.Nil {
		httpx.Error(w, 400, "invalid note id")
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	at, err := time.Parse(time.RFC3339Nano, r.URL.Query().Get("version"))
	if err != nil {
		httpx.Error(w, 400, "note version required")
		return
	}
	tag, err := s.db.Exec(ctx, `DELETE FROM travel_journal_notes WHERE user_id=$1 AND id=$2::uuid AND NOT shared AND updated_at=$3`, userID, id.String(), at)
	if err != nil {
		httpx.Error(w, 503, "travel note unavailable")
		return
	}
	if tag.RowsAffected() == 0 {
		var exists bool
		err = s.db.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM travel_journal_notes WHERE user_id=$1 AND id=$2::uuid)`, userID, id.String()).Scan(&exists)
		if err != nil {
			httpx.Error(w, 503, "travel note unavailable")
			return
		}
		if exists {
			httpx.Error(w, 409, "travel note version conflict")
			return
		}
	}
	if tag.RowsAffected() > 0 {
		s.publishTravelUpdate(r.Context(), travelScopeJournal, userID)
	}
	w.WriteHeader(204)
}

func (s *server) listTravelWishes(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-read", 60)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	// Country and province codes form a finite, validated catalogue.
	rows, err := s.db.Query(ctx, `SELECT code FROM travel_wishes WHERE user_id=$1 ORDER BY code`, userID)
	if err != nil {
		httpx.Error(w, 503, "travel wishes unavailable")
		return
	}
	defer rows.Close()
	codes := []string{}
	for rows.Next() {
		var code string
		if err := rows.Scan(&code); err != nil {
			httpx.Error(w, 503, "travel wishes unavailable")
			return
		}
		codes = append(codes, code)
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "travel wishes unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"codes": codes})
}

func (s *server) changeTravelWish(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-write", 30)
	if !ok {
		return
	}
	code := r.PathValue("code")
	if !validTravelWish(code) {
		httpx.Error(w, 400, "invalid place code")
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	query := `INSERT INTO travel_wishes(user_id,code) VALUES($1,$2) ON CONFLICT DO NOTHING`
	if r.Method == http.MethodDelete {
		query = `DELETE FROM travel_wishes WHERE user_id=$1 AND code=$2`
	}
	tag, err := s.db.Exec(ctx, query, userID, code)
	if err != nil {
		httpx.Error(w, 503, "travel wish unavailable")
		return
	}
	if tag.RowsAffected() > 0 {
		s.publishTravelUpdate(r.Context(), travelScopeWishes, userID)
	}
	w.WriteHeader(204)
}

func travelPageParams(w http.ResponseWriter, r *http.Request) (int, *time.Time, *string, bool) {
	limit := 20
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return 0, nil, nil, false
		}
		limit = n
	}
	var before *time.Time
	var cursor *string
	if raw := r.URL.Query().Get("after"); raw != "" {
		at, id, valid := travelNoteCursor(raw)
		if !valid {
			httpx.Error(w, 400, "invalid cursor")
			return 0, nil, nil, false
		}
		before = &at
		value := id.String()
		cursor = &value
	}
	return limit, before, cursor, true
}
