package main

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
)

type socialEvent struct {
	ID              int64     `json:"id"`
	CreatorID       int64     `json:"creatorId"`
	Title           string    `json:"title"`
	Description     string    `json:"description"`
	Location        string    `json:"location"`
	StartsAt        time.Time `json:"startsAt"`
	ConversationID  *int64    `json:"conversationId,omitempty"`
	GoingCount      int       `json:"goingCount"`
	InterestedCount int       `json:"interestedCount"`
	MyRSVP          string    `json:"myRsvp,omitempty"`
	CreatedAt       time.Time `json:"createdAt"`
}

func validRSVPStatus(status string) bool {
	return status == "going" || status == "interested" || status == "declined"
}

func (s *server) registerSocialEvents(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("GET /api/feed/events", wrap(s.listSocialEvents))
	mux.Handle("POST /api/feed/events", wrap(s.createSocialEvent))
	mux.Handle("POST /api/feed/events/{id}/rsvp", wrap(s.rsvpSocialEvent))
}

func (s *server) listSocialEvents(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), `
		SELECT e.id, e.creator_id, e.title, e.description, e.location, e.starts_at, e.conversation_id, e.created_at,
		       COALESCE((SELECT COUNT(*) FROM social_event_rsvps r WHERE r.event_id=e.id AND r.status='going'), 0),
		       COALESCE((SELECT COUNT(*) FROM social_event_rsvps r WHERE r.event_id=e.id AND r.status='interested'), 0),
		       COALESCE((SELECT r.status FROM social_event_rsvps r WHERE r.event_id=e.id AND r.user_id=$1), '')
		FROM social_events e
		ORDER BY e.starts_at ASC, e.id DESC
		LIMIT 100
	`, claims.UserID)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot load events")
		return
	}
	defer rows.Close()
	items := []socialEvent{}
	for rows.Next() {
		var ev socialEvent
		if err := rows.Scan(
			&ev.ID, &ev.CreatorID, &ev.Title, &ev.Description, &ev.Location,
			&ev.StartsAt, &ev.ConversationID, &ev.CreatedAt,
			&ev.GoingCount, &ev.InterestedCount, &ev.MyRSVP,
		); err != nil {
			httpx.Error(w, http.StatusInternalServerError, "cannot scan event")
			return
		}
		items = append(items, ev)
	}
	httpx.JSON(w, http.StatusOK, items)
}

func (s *server) createSocialEvent(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var input struct {
		Title          string `json:"title"`
		Description    string `json:"description"`
		Location       string `json:"location"`
		StartsAt       string `json:"startsAt"`
		ConversationID *int64 `json:"conversationId"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 4096)).Decode(&input); err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid request body")
		return
	}
	input.Title = strings.TrimSpace(input.Title)
	startsAt, err := time.Parse(time.RFC3339, strings.TrimSpace(input.StartsAt))
	if input.Title == "" || len([]rune(input.Title)) > 160 || err != nil {
		httpx.Error(w, http.StatusBadRequest, "invalid event title or startsAt")
		return
	}
	var ev socialEvent
	err = s.db.QueryRow(r.Context(), `
		INSERT INTO social_events (creator_id, title, description, location, starts_at, conversation_id)
		VALUES ($1, $2, $3, $4, $5, $6)
		RETURNING id, creator_id, title, description, location, starts_at, conversation_id, created_at
	`, claims.UserID, input.Title, strings.TrimSpace(input.Description), strings.TrimSpace(input.Location), startsAt, input.ConversationID).
		Scan(&ev.ID, &ev.CreatorID, &ev.Title, &ev.Description, &ev.Location, &ev.StartsAt, &ev.ConversationID, &ev.CreatedAt)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot create event")
		return
	}
	_, _ = s.db.Exec(r.Context(), `
		INSERT INTO social_event_rsvps (event_id, user_id, status) VALUES ($1, $2, 'going')
		ON CONFLICT (event_id, user_id) DO NOTHING
	`, ev.ID, claims.UserID)
	ev.GoingCount = 1
	ev.MyRSVP = "going"
	httpx.JSON(w, http.StatusCreated, ev)
}

func (s *server) rsvpSocialEvent(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || id <= 0 {
		httpx.Error(w, http.StatusBadRequest, "invalid event id")
		return
	}
	var input struct {
		Status string `json:"status"`
	}
	if err := json.NewDecoder(http.MaxBytesReader(w, r.Body, 256)).Decode(&input); err != nil || !validRSVPStatus(input.Status) {
		httpx.Error(w, http.StatusBadRequest, "invalid rsvp status")
		return
	}
	_, err = s.db.Exec(r.Context(), `
		INSERT INTO social_event_rsvps (event_id, user_id, status, updated_at)
		VALUES ($1, $2, $3, NOW())
		ON CONFLICT (event_id, user_id) DO UPDATE SET status=EXCLUDED.status, updated_at=NOW()
	`, id, claims.UserID, input.Status)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot save rsvp")
		return
	}
	httpx.JSON(w, http.StatusOK, map[string]any{"eventId": id, "status": input.Status})
}
