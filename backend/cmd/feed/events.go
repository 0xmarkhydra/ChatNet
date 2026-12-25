package main

import (
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type socialEvent struct {
	ID              int64      `json:"id"`
	CreatorID       int64      `json:"creatorId"`
	Title           string     `json:"title"`
	Description     string     `json:"description"`
	Location        string     `json:"location"`
	StartsAt        time.Time  `json:"startsAt"`
	EndsAt          *time.Time `json:"endsAt,omitempty"`
	CoverURL        string     `json:"coverUrl"`
	City            string     `json:"city"`
	Status          string     `json:"status"`
	CancelledAt     *time.Time `json:"cancelledAt,omitempty"`
	ConversationID  *int64     `json:"conversationId,omitempty"`
	GoingCount      int        `json:"goingCount"`
	InterestedCount int        `json:"interestedCount"`
	MyRSVP          string     `json:"myRsvp,omitempty"`
	CreatedAt       time.Time  `json:"createdAt"`
}

type socialEventInput struct {
	Title          *string         `json:"title"`
	Description    *string         `json:"description"`
	Location       *string         `json:"location"`
	StartsAt       *time.Time      `json:"startsAt"`
	EndsAt         json.RawMessage `json:"endsAt"`
	CoverURL       *string         `json:"coverUrl"`
	City           *string         `json:"city"`
	ConversationID json.RawMessage `json:"conversationId"`
}

func (in socialEventInput) apply(ev *socialEvent) bool {
	for _, pair := range []struct {
		src *string
		dst *string
	}{
		{in.Title, &ev.Title}, {in.Description, &ev.Description}, {in.Location, &ev.Location},
		{in.CoverURL, &ev.CoverURL}, {in.City, &ev.City},
	} {
		if pair.src != nil {
			*pair.dst = strings.TrimSpace(*pair.src)
		}
	}
	if in.StartsAt != nil {
		ev.StartsAt = *in.StartsAt
	}
	if in.EndsAt != nil && json.Unmarshal(in.EndsAt, &ev.EndsAt) != nil {
		return false
	}
	if in.ConversationID != nil && json.Unmarshal(in.ConversationID, &ev.ConversationID) != nil {
		return false
	}
	if ev.Title == "" || len([]rune(ev.Title)) > 160 || ev.StartsAt.IsZero() || (ev.EndsAt != nil && !ev.EndsAt.After(ev.StartsAt)) || len([]rune(ev.City)) > 120 || (ev.ConversationID != nil && *ev.ConversationID <= 0) {
		return false
	}
	if ev.CoverURL != "" {
		u, err := url.Parse(ev.CoverURL)
		if err != nil || u.Scheme != "https" || u.Hostname() == "" || u.User != nil || len(ev.CoverURL) > 2048 {
			return false
		}
	}
	return true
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
	mux.Handle("GET /api/feed/events/{id}", wrap(s.getSocialEvent))
	mux.Handle("PATCH /api/feed/events/{id}", wrap(s.updateSocialEvent))
	mux.Handle("DELETE /api/feed/events/{id}", wrap(s.cancelSocialEvent))
	mux.Handle("POST /api/feed/events/{id}/rsvp", wrap(s.rsvpSocialEvent))
}

const eventSelect = `
	SELECT e.id,e.creator_id,e.title,e.description,e.location,e.starts_at,e.ends_at,e.cover_url,e.city,e.status,e.cancelled_at,e.conversation_id,e.created_at,
	(SELECT COUNT(*) FROM social_event_rsvps r WHERE r.event_id=e.id AND r.status='going'),
	(SELECT COUNT(*) FROM social_event_rsvps r WHERE r.event_id=e.id AND r.status='interested'),
	COALESCE((SELECT r.status FROM social_event_rsvps r WHERE r.event_id=e.id AND r.user_id=$1),'')
	FROM social_events e WHERE NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
	(b.blocker_id=$1 AND b.blocked_id=e.creator_id) OR (b.blocked_id=$1 AND b.blocker_id=e.creator_id))`

func scanSocialEvent(row pgx.Row) (ev socialEvent, err error) {
	err = row.Scan(&ev.ID, &ev.CreatorID, &ev.Title, &ev.Description, &ev.Location, &ev.StartsAt, &ev.EndsAt, &ev.CoverURL, &ev.City, &ev.Status, &ev.CancelledAt, &ev.ConversationID, &ev.CreatedAt, &ev.GoingCount, &ev.InterestedCount, &ev.MyRSVP)
	return
}

func eventError(w http.ResponseWriter, err error) {
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusNotFound, "event or group not found")
		return
	}
	httpx.Error(w, http.StatusServiceUnavailable, "cannot access event")
}

func eventID(w http.ResponseWriter, r *http.Request) (int64, bool) {
	id, err := strconv.ParseInt(r.PathValue("id"), 10, 64)
	if err != nil || id <= 0 {
		httpx.Error(w, http.StatusBadRequest, "invalid event id")
		return 0, false
	}
	return id, true
}

func eventCursor(ev socialEvent) string {
	return base64.RawURLEncoding.EncodeToString([]byte(ev.StartsAt.Format(time.RFC3339Nano) + "|" + strconv.FormatInt(ev.ID, 10)))
}

func (s *server) listSocialEvents(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	q := r.URL.Query()
	paged := q.Has("limit") || q.Has("city") || q.Has("cursor")
	limit := 100
	if paged {
		limit = 30
	}
	if q.Has("limit") {
		n, err := strconv.Atoi(q.Get("limit"))
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	var after *time.Time
	var afterID int64
	if q.Has("cursor") {
		raw, err := base64.RawURLEncoding.DecodeString(q.Get("cursor"))
		timestamp, id, ok := strings.Cut(string(raw), "|")
		parsed, e := time.Parse(time.RFC3339Nano, timestamp)
		afterID, _ = strconv.ParseInt(id, 10, 64)
		if err != nil || !ok || e != nil || afterID <= 0 {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		after = &parsed
	}
	rows, err := s.db.Query(r.Context(), eventSelect+` AND e.status='scheduled' AND e.starts_at>=NOW()
		AND ($2='' OR lower(e.city)=lower($2)) AND ($3::timestamptz IS NULL OR (e.starts_at,e.id)>($3,$4))
		ORDER BY e.starts_at,e.id LIMIT $5`, claims.UserID, strings.TrimSpace(q.Get("city")), after, afterID, limit+1)
	if err != nil {
		eventError(w, err)
		return
	}
	defer rows.Close()
	items := []socialEvent{}
	for rows.Next() {
		ev, err := scanSocialEvent(rows)
		if err != nil {
			eventError(w, err)
			return
		}
		items = append(items, ev)
	}
	if err = rows.Err(); err != nil {
		eventError(w, err)
		return
	}
	var next *string
	if len(items) > limit {
		items = items[:limit]
		c := eventCursor(items[len(items)-1])
		next = &c
	}
	if !paged {
		httpx.JSON(w, 200, items)
		return
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextCursor": next})
}

func checkEventGroup(ctx context.Context, tx pgx.Tx, userID int64, groupID *int64) error {
	if groupID == nil {
		return nil
	}
	var id int64
	return tx.QueryRow(ctx, `SELECT cm.user_id FROM conversation_members cm JOIN conversations c ON c.id=cm.conversation_id
		WHERE cm.user_id=$1 AND cm.conversation_id=$2 AND c.type='group' FOR SHARE OF cm`, userID, *groupID).Scan(&id)
}

func (s *server) createSocialEvent(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	var in socialEventInput
	var ev socialEvent
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&in) != nil || !in.apply(&ev) {
		httpx.Error(w, 400, "invalid event fields")
		return
	}
	if !s.allowFeedWrite(w, r, "event-create", 10, time.Hour) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		eventError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	if err = checkEventGroup(ctx, tx, claims.UserID, ev.ConversationID); err != nil {
		eventError(w, err)
		return
	}
	err = tx.QueryRow(ctx, `INSERT INTO social_events(creator_id,title,description,location,starts_at,ends_at,cover_url,city,conversation_id)
	VALUES($1,$2,$3,$4,$5,$6,$7,$8,$9) RETURNING id`, claims.UserID, ev.Title, ev.Description, ev.Location, ev.StartsAt, ev.EndsAt, ev.CoverURL, ev.City, ev.ConversationID).Scan(&ev.ID)
	if err != nil {
		eventError(w, err)
		return
	}
	if _, err = tx.Exec(ctx, `INSERT INTO social_event_rsvps(event_id,user_id,status) VALUES($1,$2,'going')`, ev.ID, claims.UserID); err != nil {
		eventError(w, err)
		return
	}
	ev, err = scanSocialEvent(tx.QueryRow(ctx, eventSelect+" AND e.id=$2", claims.UserID, ev.ID))
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		eventError(w, err)
		return
	}
	httpx.JSON(w, 201, ev)
}

func (s *server) getSocialEvent(w http.ResponseWriter, r *http.Request) {
	id, ok := eventID(w, r)
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	ev, err := scanSocialEvent(s.db.QueryRow(r.Context(), eventSelect+" AND e.id=$2", claims.UserID, id))
	if err != nil {
		eventError(w, err)
		return
	}
	httpx.JSON(w, 200, ev)
}

func (s *server) updateSocialEvent(w http.ResponseWriter, r *http.Request) {
	id, ok := eventID(w, r)
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	var in socialEventInput
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 8192)).Decode(&in) != nil {
		httpx.Error(w, 400, "invalid request body")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		eventError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	ev, err := scanSocialEvent(tx.QueryRow(ctx, eventSelect+" AND e.id=$2 AND e.creator_id=$1 FOR UPDATE OF e", claims.UserID, id))
	if err != nil {
		eventError(w, err)
		return
	}
	if ev.Status == "cancelled" {
		httpx.Error(w, 409, "event cancelled")
		return
	}
	oldStart, oldLocation, oldCity := ev.StartsAt, ev.Location, ev.City
	var oldEnd time.Time
	if ev.EndsAt != nil {
		oldEnd = *ev.EndsAt
	}
	if !in.apply(&ev) {
		httpx.Error(w, 400, "invalid event fields")
		return
	}
	if in.ConversationID != nil {
		if err = checkEventGroup(ctx, tx, claims.UserID, ev.ConversationID); err != nil {
			eventError(w, err)
			return
		}
	}
	_, err = tx.Exec(ctx, `UPDATE social_events SET title=$2,description=$3,location=$4,starts_at=$5,ends_at=$6,cover_url=$7,city=$8,conversation_id=$9,
	reminder_version=reminder_version+CASE WHEN starts_at<>$5 THEN 1 ELSE 0 END WHERE id=$1`, id, ev.Title, ev.Description, ev.Location, ev.StartsAt, ev.EndsAt, ev.CoverURL, ev.City, ev.ConversationID)
	if err == nil {
		ev, err = scanSocialEvent(tx.QueryRow(ctx, eventSelect+" AND e.id=$2", claims.UserID, id))
	}
	var notices []int64
	if err == nil {
		var newEnd time.Time
		if ev.EndsAt != nil {
			newEnd = *ev.EndsAt
		}
		if !oldStart.Equal(ev.StartsAt) || !oldEnd.Equal(newEnd) || oldLocation != ev.Location || oldCity != ev.City {
			notices, err = insertEventNotifications(ctx, tx, id, "event_changed")
		}
	}
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		eventError(w, err)
		return
	}
	s.publishEventNotifications(ctx, id, "event_changed", notices)
	httpx.JSON(w, 200, ev)
}

func (s *server) cancelSocialEvent(w http.ResponseWriter, r *http.Request) {
	id, ok := eventID(w, r)
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		eventError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	ev, err := scanSocialEvent(tx.QueryRow(ctx, eventSelect+" AND e.id=$2 AND e.creator_id=$1 FOR UPDATE OF e", claims.UserID, id))
	if err != nil {
		eventError(w, err)
		return
	}
	var notices []int64
	if ev.Status != "cancelled" {
		_, err = tx.Exec(ctx, "UPDATE social_events SET status='cancelled',cancelled_at=NOW() WHERE id=$1", id)
		if err == nil {
			ev, err = scanSocialEvent(tx.QueryRow(ctx, eventSelect+" AND e.id=$2", claims.UserID, id))
		}
		if err == nil {
			notices, err = insertEventNotifications(ctx, tx, id, "event_cancelled")
		}
	}
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		eventError(w, err)
		return
	}
	s.publishEventNotifications(ctx, id, "event_cancelled", notices)
	httpx.JSON(w, 200, ev)
}

func (s *server) rsvpSocialEvent(w http.ResponseWriter, r *http.Request) {
	id, ok := eventID(w, r)
	if !ok {
		return
	}
	claims, _ := authx.ClaimsFromContext(r.Context())
	var input struct {
		Status string `json:"status"`
	}
	if json.NewDecoder(http.MaxBytesReader(w, r.Body, 256)).Decode(&input) != nil || !validRSVPStatus(input.Status) {
		httpx.Error(w, 400, "invalid rsvp status")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		eventError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	ev, err := scanSocialEvent(tx.QueryRow(ctx, eventSelect+" AND e.id=$2 FOR UPDATE OF e", claims.UserID, id))
	if err != nil {
		eventError(w, err)
		return
	}
	if ev.Status == "cancelled" {
		httpx.Error(w, 409, "event cancelled")
		return
	}
	_, err = tx.Exec(ctx, `INSERT INTO social_event_rsvps(event_id,user_id,status,updated_at) VALUES($1,$2,$3,NOW())
	ON CONFLICT(event_id,user_id) DO UPDATE SET status=EXCLUDED.status,updated_at=NOW()`, id, claims.UserID, input.Status)
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		eventError(w, err)
		return
	}
	httpx.JSON(w, 200, map[string]any{"eventId": id, "status": input.Status})
}
