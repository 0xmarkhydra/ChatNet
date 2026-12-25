package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type travelImportNote struct {
	ID      string `json:"id"`
	Content string `json:"content"`
}
type travelImportInput struct {
	Notes []travelImportNote `json:"notes"`
	Codes []string           `json:"codes"`
}

func (input *travelImportInput) valid() bool {
	if len(input.Notes) > 100 || len(input.Codes) > 300 || len(input.Notes)+len(input.Codes) == 0 {
		return false
	}
	seen := map[string]bool{}
	for i := range input.Notes {
		note := &input.Notes[i]
		id, err := uuid.Parse(note.ID)
		note.Content = strings.TrimSpace(note.Content)
		if err != nil || id == uuid.Nil || !validTravelNote(note.Content) || seen[id.String()] {
			return false
		}
		note.ID = id.String()
		seen[note.ID] = true
	}
	for _, code := range input.Codes {
		if !validTravelWish(code) || seen[code] {
			return false
		}
		seen[code] = true
	}
	return true
}

// Import is explicit, atomic and insert-only. A receipt prevents delayed retries
// from recreating items the owner subsequently deleted or overwriting edits.
func (s *server) importTravelLocal(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-write", 30)
	if !ok {
		return
	}
	id, err := uuid.Parse(r.PathValue("id"))
	if err != nil || id == uuid.Nil {
		httpx.Error(w, 400, "invalid import id")
		return
	}
	var input travelImportInput
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2<<20))
	d.DisallowUnknownFields()
	if d.Decode(&input) != nil || d.Decode(new(any)) != io.EOF || !input.valid() {
		httpx.Error(w, 400, "invalid travel import")
		return
	}
	payload, _ := json.Marshal(input)
	hash := sha256.Sum256(payload)
	ctx, cancel := context.WithTimeout(r.Context(), 10*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "travel import unavailable")
		return
	}
	defer tx.Rollback(ctx)
	tag, err := tx.Exec(ctx, `INSERT INTO travel_import_receipts(user_id,id,payload_hash) VALUES($1,$2::uuid,$3) ON CONFLICT DO NOTHING`, userID, id.String(), hash[:])
	if err != nil {
		httpx.Error(w, 503, "travel import unavailable")
		return
	}
	if tag.RowsAffected() == 0 {
		var same bool
		err = tx.QueryRow(ctx, `SELECT payload_hash=$3 FROM travel_import_receipts WHERE user_id=$1 AND id=$2::uuid`, userID, id.String(), hash[:]).Scan(&same)
		if err != nil {
			httpx.Error(w, 503, "travel import unavailable")
			return
		}
		if !same {
			httpx.Error(w, 409, "travel import id conflict")
			return
		}
		w.WriteHeader(204)
		return
	}
	if len(input.Notes) > 0 {
		ids, notes := make([]string, len(input.Notes)), make([]string, len(input.Notes))
		for i, note := range input.Notes {
			ids[i], notes[i] = note.ID, note.Content
		}
		tag, err = tx.Exec(ctx, `INSERT INTO travel_journal_notes(user_id,id,day,note,shared,created_at,updated_at)
SELECT $1,v.id::uuid,(NOW() AT TIME ZONE 'UTC')::date,v.note,false,
       NOW()-((v.ordinality-1)::int*interval '1 microsecond'),
       NOW()-((v.ordinality-1)::int*interval '1 microsecond')
FROM unnest($2::text[],$3::text[]) WITH ORDINALITY AS v(id,note,ordinality)
ON CONFLICT DO NOTHING`, userID, ids, notes)
		if err != nil {
			httpx.Error(w, 503, "travel import unavailable")
			return
		}
		if tag.RowsAffected() != int64(len(input.Notes)) {
			httpx.Error(w, 409, "travel note id conflict")
			return
		}
	}
	if len(input.Codes) > 0 {
		if _, err = tx.Exec(ctx, `INSERT INTO travel_wishes(user_id,code)
SELECT $1,code FROM unnest($2::text[]) AS v(code)
ON CONFLICT DO NOTHING`, userID, input.Codes); err != nil {
			httpx.Error(w, 503, "travel import unavailable")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "travel import unavailable")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopePrivate, userID)
	w.WriteHeader(204)
}

func (s *server) getTravelNote(w http.ResponseWriter, r *http.Request) {
	userID, ok := s.travelPrivateUser(w, r, "travel-private-read", 60)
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
	var note privateTravelNote
	var shared bool
	err = s.db.QueryRow(ctx, `SELECT id::text,note,created_at,updated_at,shared FROM travel_journal_notes WHERE user_id=$1 AND id=$2::uuid`, userID, id.String()).Scan(&note.ID, &note.Content, &note.CreatedAt, &note.UpdatedAt, &shared)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "travel note not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "travel note unavailable")
		return
	}
	if shared {
		httpx.Error(w, 409, "travel note is now shared")
		return
	}
	httpx.JSON(w, 200, note)
}
