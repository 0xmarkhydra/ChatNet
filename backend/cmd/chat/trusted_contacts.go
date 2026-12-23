package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const maxTrustedContacts = 3

type trustedContact struct {
	OwnerID                  int64      `json:"ownerId"`
	ContactID                int64      `json:"contactId"`
	Status                   string     `json:"status"`
	RequestedSafety          bool       `json:"requestedSafety"`
	RequestedLocation        bool       `json:"requestedLocation"`
	ReceiveSafety            bool       `json:"receiveSafety"`
	ReceiveEmergencyLocation bool       `json:"receiveEmergencyLocation"`
	Version                  int64      `json:"version"`
	CreatedAt                time.Time  `json:"createdAt"`
	AcceptedAt               *time.Time `json:"acceptedAt,omitempty"`
	Username                 string     `json:"username,omitempty"`
	DisplayName              string     `json:"displayName,omitempty"`
}
type trustedPermissions struct {
	ReceiveSafety            *bool `json:"receiveSafety"`
	ReceiveEmergencyLocation *bool `json:"receiveEmergencyLocation"`
	Version                  int64 `json:"version,omitempty"`
}

const trustedSelect = `SELECT t.owner_id,t.contact_id,t.status,t.requested_safety,t.requested_location,t.receive_safety,t.receive_location,t.version,t.created_at,t.accepted_at FROM trusted_contacts t`
const trustedUnblockedSQL = `NOT EXISTS(SELECT 1 FROM user_blocks b WHERE
 (b.blocker_id=t.owner_id AND b.blocked_id=t.contact_id) OR (b.blocker_id=t.contact_id AND b.blocked_id=t.owner_id))`

func (s *server) registerTrustedContacts(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	mux.Handle("GET /api/users/trusted-contacts", wrap(s.listTrustedContacts))
	mux.Handle("PUT /api/users/{id}/trusted-contact", wrap(s.inviteTrustedContact))
	mux.Handle("POST /api/users/{id}/trusted-contact/accept", wrap(s.acceptTrustedContact))
	mux.Handle("POST /api/users/{id}/trusted-contact/decline", wrap(func(w http.ResponseWriter, r *http.Request) { s.removeTrustedContact(w, r, true) }))
	mux.Handle("DELETE /api/users/{id}/trusted-contact/invitation", wrap(func(w http.ResponseWriter, r *http.Request) { s.removeTrustedContact(w, r, true) }))
	mux.Handle("DELETE /api/users/{id}/trusted-contact", wrap(func(w http.ResponseWriter, r *http.Request) { s.removeTrustedContact(w, r, false) }))
}

func readTrustedPermissions(w http.ResponseWriter, r *http.Request) (trustedPermissions, bool) {
	var in trustedPermissions
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 1024))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || in.ReceiveSafety == nil || in.ReceiveEmergencyLocation == nil || (!*in.ReceiveSafety && !*in.ReceiveEmergencyLocation) {
		httpx.Error(w, 400, "invalid trusted contact permissions")
		return in, false
	}
	return in, true
}
func eligibleTrustedPair(ctx context.Context, tx pgx.Tx, a, b int64) (bool, error) {
	low, high := orderedUserPair(a, b)
	var found int64
	err := tx.QueryRow(ctx, `SELECT f.user_low FROM friend_connections f WHERE f.user_low=$1 AND f.user_high=$2 AND f.status='accepted'
 AND NOT EXISTS(SELECT 1 FROM user_blocks WHERE (blocker_id=$1 AND blocked_id=$2) OR (blocker_id=$2 AND blocked_id=$1)) FOR SHARE OF f`, low, high).Scan(&found)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	return err == nil, err
}
func readTrustedContact(ctx context.Context, tx pgx.Tx, owner, contact int64) (trustedContact, error) {
	var c trustedContact
	err := tx.QueryRow(ctx, trustedSelect+" WHERE t.owner_id=$1 AND t.contact_id=$2 FOR UPDATE", owner, contact).Scan(&c.OwnerID, &c.ContactID, &c.Status, &c.RequestedSafety, &c.RequestedLocation, &c.ReceiveSafety, &c.ReceiveEmergencyLocation, &c.Version, &c.CreatedAt, &c.AcceptedAt)
	return c, err
}

func (s *server) listTrustedContacts(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	rows, err := s.db.Query(r.Context(), `SELECT t.owner_id,t.contact_id,t.status,t.requested_safety,t.requested_location,t.receive_safety,t.receive_location,t.version,t.created_at,t.accepted_at,u.username,u.display_name
 FROM trusted_contacts t JOIN users u ON u.id=CASE WHEN t.owner_id=$1 THEN t.contact_id ELSE t.owner_id END
 JOIN friend_connections f ON f.user_low=t.friend_low AND f.user_high=t.friend_high AND f.status='accepted'
 WHERE (t.owner_id=$1 OR t.contact_id=$1) AND `+trustedUnblockedSQL+` ORDER BY t.owner_id,t.contact_id`, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot load trusted contacts")
		return
	}
	defer rows.Close()
	outgoing, incoming := []trustedContact{}, []trustedContact{}
	for rows.Next() {
		var c trustedContact
		if err = rows.Scan(&c.OwnerID, &c.ContactID, &c.Status, &c.RequestedSafety, &c.RequestedLocation, &c.ReceiveSafety, &c.ReceiveEmergencyLocation, &c.Version, &c.CreatedAt, &c.AcceptedAt, &c.Username, &c.DisplayName); err != nil {
			httpx.Error(w, 503, "cannot load trusted contacts")
			return
		}
		if c.OwnerID == claims.UserID {
			outgoing = append(outgoing, c)
		} else {
			incoming = append(incoming, c)
		}
	}
	if rows.Err() != nil {
		httpx.Error(w, 503, "cannot load trusted contacts")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, map[string]any{"outgoing": outgoing, "incoming": incoming})
}

func (s *server) inviteTrustedContact(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	contact, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if contact == claims.UserID {
		httpx.Error(w, 400, "cannot invite yourself")
		return
	}
	in, ok := readTrustedPermissions(w, r)
	if !ok {
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot invite trusted contact")
		return
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended('chatnet:trusted-owner:' || $1::bigint::text,0))`, claims.UserID); err != nil {
		httpx.Error(w, 503, "cannot invite trusted contact")
		return
	}
	if err = lockFollowPair(ctx, tx, claims.UserID, contact); err != nil {
		httpx.Error(w, 503, "cannot invite trusted contact")
		return
	}
	allowed, err := eligibleTrustedPair(ctx, tx, claims.UserID, contact)
	if err != nil {
		httpx.Error(w, 503, "cannot verify friendship")
		return
	}
	if !allowed {
		httpx.Error(w, 403, "trusted contact unavailable")
		return
	}
	existing, err := readTrustedContact(ctx, tx, claims.UserID, contact)
	status := 200
	changed := false
	if errors.Is(err, pgx.ErrNoRows) {
		var count int
		if err = tx.QueryRow(ctx, "SELECT count(*) FROM trusted_contacts WHERE owner_id=$1", claims.UserID).Scan(&count); err != nil {
			httpx.Error(w, 503, "cannot invite trusted contact")
			return
		}
		if count >= maxTrustedContacts {
			httpx.Error(w, 409, "trusted contact limit reached")
			return
		}
		low, high := orderedUserPair(claims.UserID, contact)
		_, err = tx.Exec(ctx, "INSERT INTO trusted_contacts(owner_id,contact_id,friend_low,friend_high,requested_safety,requested_location) VALUES($1,$2,$3,$4,$5,$6)", claims.UserID, contact, low, high, *in.ReceiveSafety, *in.ReceiveEmergencyLocation)
		status = 201
		changed = true
	} else if err == nil && (existing.RequestedSafety != *in.ReceiveSafety || existing.RequestedLocation != *in.ReceiveEmergencyLocation) {
		_, err = tx.Exec(ctx, `UPDATE trusted_contacts SET requested_safety=$3,requested_location=$4,status='pending',receive_safety=FALSE,receive_location=FALSE,accepted_at=NULL,version=nextval('trusted_contact_version_seq')
 WHERE owner_id=$1 AND contact_id=$2`, claims.UserID, contact, *in.ReceiveSafety, *in.ReceiveEmergencyLocation)
		changed = true
	}
	if err != nil {
		httpx.Error(w, 503, "cannot invite trusted contact")
		return
	}
	c, err := readTrustedContact(ctx, tx, claims.UserID, contact)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot invite trusted contact")
		return
	}
	if changed {
		s.publishConversationEvent(ctx, []int64{claims.UserID, contact}, realtimeEvent{Type: "trusted-contact.updated"})
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, status, c)
}

func (s *server) acceptTrustedContact(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	owner, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	in, ok := readTrustedPermissions(w, r)
	if !ok {
		return
	}
	if in.Version < 1 {
		httpx.Error(w, 400, "invitation version required")
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot accept trusted contact")
		return
	}
	defer tx.Rollback(ctx)
	if err = lockFollowPair(ctx, tx, owner, claims.UserID); err != nil {
		httpx.Error(w, 503, "cannot accept trusted contact")
		return
	}
	allowed, err := eligibleTrustedPair(ctx, tx, owner, claims.UserID)
	if err != nil {
		httpx.Error(w, 503, "cannot verify friendship")
		return
	}
	if !allowed {
		httpx.Error(w, 404, "invitation not found")
		return
	}
	c, err := readTrustedContact(ctx, tx, owner, claims.UserID)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "invitation not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot accept trusted contact")
		return
	}
	if c.Version != in.Version || (*in.ReceiveSafety && !c.RequestedSafety) || (*in.ReceiveEmergencyLocation && !c.RequestedLocation) {
		httpx.Error(w, 409, "invitation changed")
		return
	}
	if c.Status == "accepted" {
		if c.ReceiveSafety != *in.ReceiveSafety || c.ReceiveEmergencyLocation != *in.ReceiveEmergencyLocation {
			httpx.Error(w, 409, "invitation already accepted")
			return
		}
		httpx.JSON(w, 200, c)
		return
	}
	_, err = tx.Exec(ctx, "UPDATE trusted_contacts SET status='accepted',receive_safety=$3,receive_location=$4,accepted_at=NOW() WHERE owner_id=$1 AND contact_id=$2", owner, claims.UserID, *in.ReceiveSafety, *in.ReceiveEmergencyLocation)
	if err != nil {
		httpx.Error(w, 503, "cannot accept trusted contact")
		return
	}
	c, err = readTrustedContact(ctx, tx, owner, claims.UserID)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot accept trusted contact")
		return
	}
	s.publishConversationEvent(ctx, []int64{owner, claims.UserID}, realtimeEvent{Type: "trusted-contact.updated"})
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, 200, c)
}

func (s *server) removeTrustedContact(w http.ResponseWriter, r *http.Request, incoming bool) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	target, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	owner, contact := claims.UserID, target
	if incoming {
		owner, contact = target, claims.UserID
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot remove trusted contact")
		return
	}
	defer tx.Rollback(ctx)
	if err = lockFollowPair(ctx, tx, owner, contact); err != nil {
		httpx.Error(w, 503, "cannot remove trusted contact")
		return
	}
	tag, err := tx.Exec(ctx, "DELETE FROM trusted_contacts WHERE owner_id=$1 AND contact_id=$2", owner, contact)
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot remove trusted contact")
		return
	}
	if tag.RowsAffected() > 0 {
		s.publishConversationEvent(ctx, []int64{owner, contact}, realtimeEvent{Type: "trusted-contact.updated"})
	}
	w.WriteHeader(204)
}

// Safety features must call this for every delivery, never cache consent.
func (s *server) trustedSafetyRecipients(ctx context.Context, owner int64, withEmergencyLocation bool) ([]int64, error) {
	rows, err := s.db.Query(ctx, `SELECT t.contact_id FROM trusted_contacts t JOIN friend_connections f ON f.user_low=t.friend_low AND f.user_high=t.friend_high
 WHERE t.owner_id=$1 AND t.status='accepted' AND f.status='accepted' AND (CASE WHEN $2::boolean THEN t.receive_location ELSE t.receive_safety END) AND `+trustedUnblockedSQL+` ORDER BY t.contact_id`, owner, withEmergencyLocation)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	result := []int64{}
	for rows.Next() {
		var id int64
		if err = rows.Scan(&id); err != nil {
			return nil, err
		}
		result = append(result, id)
	}
	return result, rows.Err()
}
