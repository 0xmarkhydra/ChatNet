package main

import (
	"context"
	"errors"
	"log"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type trustedLocation struct {
	OwnerID      int64          `json:"ownerId"`
	Active       bool           `json:"active"`
	Coordinates  *locationPoint `json:"coordinates,omitempty"`
	RecipientIDs []int64        `json:"recipientIds,omitempty"`
	ExpiresAt    *time.Time     `json:"expiresAt,omitempty"`
	UpdatedAt    *time.Time     `json:"updatedAt,omitempty"`
}

const trustedLocationActive = `(l.expires_at>NOW() AND EXISTS(
 SELECT 1 FROM auth_sessions a WHERE a.user_id=l.owner_id AND a.session_id=l.session_id AND a.expires_at>NOW())
 AND NOT EXISTS(SELECT 1 FROM unnest(l.recipient_ids) AS x(contact_id) WHERE NOT EXISTS(
 SELECT 1 FROM trusted_contacts t JOIN friend_connections f ON f.user_low=t.friend_low AND f.user_high=t.friend_high
 WHERE t.owner_id=l.owner_id AND t.contact_id=x.contact_id AND t.status='accepted' AND t.receive_location AND f.status='accepted'
 AND ` + trustedUnblockedSQL + `)))`

func (s *server) registerTrustedLocations(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("POST /api/chat/trusted-location", wrap(s.startTrustedLocation))
	mux.Handle("GET /api/chat/trusted-location", wrap(s.getTrustedLocation))
	mux.Handle("GET /api/chat/trusted-location/{ownerId}", wrap(s.getTrustedLocation))
	mux.Handle("PUT /api/chat/trusted-location", wrap(s.updateTrustedLocation))
	mux.Handle("DELETE /api/chat/trusted-location", wrap(s.stopTrustedLocation))
}

func trustedLocationResult(row interface{ Scan(...any) error }, owner int64) (trustedLocation, error) {
	v := trustedLocation{OwnerID: owner, Active: true, Coordinates: &locationPoint{}}
	err := row.Scan(&v.Coordinates.Latitude, &v.Coordinates.Longitude, &v.RecipientIDs, &v.ExpiresAt, &v.UpdatedAt)
	return v, err
}
func trustedLocationUnavailable(w http.ResponseWriter) {
	httpx.Error(w, 503, "trusted location unavailable")
}

func (s *server) startTrustedLocation(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	var in struct {
		locationPoint
		DurationMinutes int `json:"durationMinutes"`
	}
	if !decodeLocation(w, r, &in) {
		return
	}
	if in.DurationMinutes == 0 {
		in.DurationMinutes = 120
	}
	if !in.locationPoint.valid() || in.DurationMinutes < 1 || in.DurationMinutes > 120 {
		httpx.Error(w, 400, "invalid location or duration")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		trustedLocationUnavailable(w)
		return
	}
	defer tx.Rollback(ctx)
	if !lockLocationSession(ctx, tx, c) {
		httpx.Error(w, 403, "active session required")
		return
	}
	// Lock the accepted contact and friendship rows before the location row.
	// Their revocation triggers delete the snapshot after any concurrent start.
	rows, err := tx.Query(ctx, `SELECT t.contact_id FROM trusted_contacts t JOIN friend_connections f ON f.user_low=t.friend_low AND f.user_high=t.friend_high
 WHERE t.owner_id=$1 AND t.status='accepted' AND t.receive_location AND f.status='accepted' AND `+trustedUnblockedSQL+` ORDER BY t.contact_id FOR SHARE OF t,f`, c.UserID)
	if err != nil {
		trustedLocationUnavailable(w)
		return
	}
	ids := []int64{}
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			rows.Close()
			trustedLocationUnavailable(w)
			return
		}
		ids = append(ids, id)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		trustedLocationUnavailable(w)
		return
	}
	if len(ids) == 0 || len(ids) > maxTrustedContacts {
		httpx.Error(w, 403, "no eligible trusted location recipients")
		return
	}
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:trusted-location:' || $1::bigint::text,0))`, c.UserID); err != nil {
		trustedLocationUnavailable(w)
		return
	}
	if _, err = tx.Exec(ctx, "DELETE FROM trusted_live_locations l WHERE l.owner_id=$1 AND NOT "+trustedLocationActive, c.UserID); err != nil {
		trustedLocationUnavailable(w)
		return
	}
	v, err := trustedLocationResult(tx.QueryRow(ctx, `INSERT INTO trusted_live_locations(owner_id,session_id,recipient_ids,latitude,longitude,expires_at)
 VALUES($1,$2::uuid,$3,$4,$5,NOW()+make_interval(mins=>$6)) ON CONFLICT(owner_id) DO NOTHING
 RETURNING latitude,longitude,recipient_ids,expires_at,updated_at`, c.UserID, c.SessionID, ids, *in.Latitude, *in.Longitude, in.DurationMinutes), c.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 409, "trusted location already active")
		return
	}
	if err != nil || tx.Commit(ctx) != nil {
		trustedLocationUnavailable(w)
		return
	}
	httpx.JSON(w, 201, v)
}

func (s *server) getTrustedLocation(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	owner := c.UserID
	if raw := r.PathValue("ownerId"); raw != "" {
		var ok bool
		owner, ok = parseID(w, raw)
		if !ok {
			return
		}
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		trustedLocationUnavailable(w)
		return
	}
	defer tx.Rollback(ctx)
	if !lockLocationSession(ctx, tx, c) {
		httpx.Error(w, 403, "active session required")
		return
	}
	v, err := trustedLocationResult(tx.QueryRow(ctx, `SELECT latitude,longitude,recipient_ids,expires_at,updated_at FROM trusted_live_locations l
 WHERE l.owner_id=$1 AND ($1=$2 OR $2=ANY(l.recipient_ids)) AND `+trustedLocationActive, owner, c.UserID), owner)
	if errors.Is(err, pgx.ErrNoRows) {
		if owner == c.UserID {
			httpx.JSON(w, 200, trustedLocation{OwnerID: owner})
			return
		}
		httpx.Error(w, 404, "trusted location not found")
		return
	}
	if err != nil || tx.Commit(ctx) != nil {
		trustedLocationUnavailable(w)
		return
	}
	if owner != c.UserID {
		v.RecipientIDs = nil
	}
	httpx.JSON(w, 200, v)
}

func (s *server) updateTrustedLocation(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	var p locationPoint
	if !decodeLocation(w, r, &p) {
		return
	}
	if !p.valid() {
		httpx.Error(w, 400, "invalid location")
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		trustedLocationUnavailable(w)
		return
	}
	defer tx.Rollback(ctx)
	if !lockLocationSession(ctx, tx, c) {
		httpx.Error(w, 403, "active session required")
		return
	}
	if _, err = tx.Exec(ctx, "DELETE FROM trusted_live_locations l WHERE l.owner_id=$1 AND NOT "+trustedLocationActive, c.UserID); err != nil {
		trustedLocationUnavailable(w)
		return
	}
	var rapid bool
	err = tx.QueryRow(ctx, `SELECT updated_at>NOW()-interval '5 seconds' FROM trusted_live_locations l WHERE l.owner_id=$1 AND l.session_id=$2::uuid AND `+trustedLocationActive+` FOR UPDATE OF l`, c.UserID, c.SessionID).Scan(&rapid)
	if errors.Is(err, pgx.ErrNoRows) {
		if tx.Commit(ctx) != nil {
			trustedLocationUnavailable(w)
			return
		}
		httpx.Error(w, 409, "trusted location ended")
		return
	}
	if err != nil {
		trustedLocationUnavailable(w)
		return
	}
	if rapid {
		w.Header().Set("Retry-After", "5")
		httpx.Error(w, 429, "location updated too quickly")
		return
	}
	tag, err := tx.Exec(ctx, `UPDATE trusted_live_locations l SET latitude=$3,longitude=$4,updated_at=NOW()
 WHERE l.owner_id=$1 AND l.session_id=$2::uuid AND `+trustedLocationActive, c.UserID, c.SessionID, *p.Latitude, *p.Longitude)
	if err != nil || tx.Commit(ctx) != nil {
		trustedLocationUnavailable(w)
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 409, "trusted location ended")
		return
	}
	w.WriteHeader(204)
}

func (s *server) stopTrustedLocation(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, _ := authx.ClaimsFromContext(r.Context())
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		trustedLocationUnavailable(w)
		return
	}
	defer tx.Rollback(r.Context())
	if !lockLocationSession(r.Context(), tx, c) {
		httpx.Error(w, 403, "active session required")
		return
	}
	if _, err = tx.Exec(r.Context(), `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:trusted-location:' || $1::bigint::text,0))`, c.UserID); err != nil {
		trustedLocationUnavailable(w)
		return
	}
	if _, err = tx.Exec(r.Context(), "DELETE FROM trusted_live_locations WHERE owner_id=$1", c.UserID); err != nil || tx.Commit(r.Context()) != nil {
		trustedLocationUnavailable(w)
		return
	}
	w.WriteHeader(204)
}

func (s *server) expireTrustedLocations(ctx context.Context) error {
	// Avoid a lock-order conflict with migrations that take DDL locks first.
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return err
	}
	defer tx.Rollback(ctx)
	var acquired bool
	if err = tx.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock_shared(hashtextextended($1,0))", "chatnet:schema-migrations").Scan(&acquired); err != nil {
		return err
	}
	if !acquired {
		return nil
	} // retry on the next tick
	if _, err = tx.Exec(ctx, "DELETE FROM trusted_live_locations l WHERE NOT "+trustedLocationActive); err != nil {
		return err
	}
	return tx.Commit(ctx)
}
func (s *server) runTrustedLocations(ctx context.Context) {
	tick := time.NewTicker(5 * time.Second)
	defer tick.Stop()
	for {
		if err := s.expireTrustedLocations(ctx); err != nil {
			log.Printf("trusted location cleanup failed: %T", err)
		}
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
	}
}
