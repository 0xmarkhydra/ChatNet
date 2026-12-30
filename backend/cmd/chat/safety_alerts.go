package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"sync"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

type safetyAlertInput struct {
	ClientID      string `json:"clientId"`
	Kind          string `json:"kind"`
	ShareLocation bool   `json:"shareLocation"`
	locationPoint
}
type safetyAlertRecipient struct {
	UserID         int64  `json:"userId"`
	NotificationID int64  `json:"notificationId"`
	InApp          bool   `json:"inApp"`
	LocationShared bool   `json:"locationShared"`
	PushStatus     string `json:"pushStatus"`
}
type safetyAlertResult struct {
	ID         int64                  `json:"id"`
	Kind       string                 `json:"kind"`
	Status     string                 `json:"status"`
	Recipients []safetyAlertRecipient `json:"recipients"`
}

func (s *server) registerSafetyAlerts(mux *http.ServeMux) {
	mux.Handle("POST /api/chat/safety-alerts", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.createSafetyAlert)))
	mux.Handle("GET /api/chat/safety-alerts/{id}", authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, http.HandlerFunc(s.getSafetyAlert)))
}

func (s *server) createSafetyAlert(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	var in safetyAlertInput
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 2048))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF || (in.ClientID == "" || !validClientID(in.ClientID)) || (in.Kind != "safe" && in.Kind != "help") ||
		(in.ShareLocation && !in.locationPoint.valid()) || (!in.ShareLocation && (in.Latitude != nil || in.Longitude != nil)) {
		httpx.Error(w, 400, "invalid safety alert")
		return
	}
	raw, _ := json.Marshal(in)
	hash := sha256.Sum256(raw)
	fingerprint := hex.EncodeToString(hash[:])
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "cannot save safety alert")
		return
	}
	defer tx.Rollback(ctx)
	var id int64
	err = tx.QueryRow(ctx, "INSERT INTO safety_alerts(sender_id,client_id,fingerprint,kind,latitude,longitude) VALUES($1,$2,$3,$4,$5,$6) ON CONFLICT(sender_id,client_id) DO NOTHING RETURNING id", claims.UserID, in.ClientID, fingerprint, in.Kind, in.Latitude, in.Longitude).Scan(&id)
	fresh := err == nil
	if errors.Is(err, pgx.ErrNoRows) {
		var stored string
		err = tx.QueryRow(ctx, "SELECT id,fingerprint FROM safety_alerts WHERE sender_id=$1 AND client_id=$2", claims.UserID, in.ClientID).Scan(&id, &stored)
		if err == nil && stored != fingerprint {
			httpx.Error(w, 409, "clientId already used for another alert")
			return
		}
	}
	if err != nil {
		httpx.Error(w, 503, "cannot save safety alert")
		return
	}
	if fresh {
		_, err = tx.Exec(ctx, `INSERT INTO safety_alert_recipients(alert_id,user_id,trusted_version,location_granted)
 SELECT $1,t.contact_id,t.version,(t.receive_location AND $3::boolean)
 FROM trusted_contacts t JOIN friend_connections f ON f.user_low=t.friend_low AND f.user_high=t.friend_high
 WHERE t.owner_id=$2 AND t.status='accepted' AND f.status='accepted' AND (t.receive_safety OR ($4='help' AND $3 AND t.receive_location)) AND `+trustedUnblockedSQL, id, claims.UserID, in.ShareLocation, in.Kind)
		if err == nil {
			_, err = tx.Exec(ctx, `UPDATE safety_alerts SET latitude=NULL,longitude=NULL WHERE id=$1 AND NOT EXISTS(SELECT 1 FROM safety_alert_recipients WHERE alert_id=$1 AND location_granted)`, id)
		}
	}
	if err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "cannot save safety alert")
		return
	}
	initial, err := s.safetyAlertStatus(ctx, id, in.Kind)
	if err != nil {
		httpx.Error(w, 503, "cannot load safety alert")
		return
	}
	if fresh {
		ids := []int64{}
		for _, x := range initial.Recipients {
			if x.InApp {
				ids = append(ids, x.UserID)
			}
		}
		s.publishConversationEvent(ctx, ids, realtimeEvent{Type: "feed.notification.updated"})
	}
	var wg sync.WaitGroup
	for _, x := range initial.Recipients {
		wg.Add(1)
		go func(x safetyAlertRecipient) { defer wg.Done(); s.dispatchSafetyAlert(ctx, id, in.Kind, x.UserID) }(x)
	}
	wg.Wait()
	result, err := s.safetyAlertStatus(ctx, id, in.Kind)
	if err != nil {
		httpx.Error(w, 503, "cannot load safety alert")
		return
	}
	code := 207
	if result.Status == "no_recipients" {
		code = 409
	} else if result.Status == "accepted" {
		code = 200
		if fresh {
			code = 201
		}
	}
	w.Header().Set("Cache-Control", "no-store")
	httpx.JSON(w, code, result)
}

func (s *server) dispatchSafetyAlert(ctx context.Context, id int64, kind string, user int64) {
	// The row is also the durable in-app notification. Retries only reuse the
	// original recipient set and provider idempotency key, never create another row.
	var key string
	var notification int64
	var attempt time.Time
	err := s.db.QueryRow(ctx, `UPDATE safety_alert_recipients r SET push_status='sending',attempted_at=NOW()
 FROM safety_alerts a WHERE a.id=r.alert_id AND a.id=$1 AND r.user_id=$2
 AND a.created_at>NOW()-INTERVAL '15 minutes'
 AND EXISTS(SELECT 1 FROM visible_safety_alert_recipients v WHERE v.id=r.id)
 AND (r.push_status='pending' OR (r.push_status IN ('failed','unknown','unavailable','no_subscription','skipped') AND r.attempted_at<NOW()-INTERVAL '30 seconds')
 OR (r.push_status='sending' AND r.attempted_at<NOW()-INTERVAL '60 seconds')) RETURNING r.id,r.push_key::text,r.attempted_at`, id, user).Scan(&notification, &key, &attempt)
	if err != nil {
		return
	}
	status := s.push.SendSafetyForUser(ctx, s.db, user, kind, id, notification, key)
	save, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	// Only this attempt may complete; a stale attempt cannot overwrite a newer result.
	_, _ = s.db.Exec(save, `UPDATE safety_alert_recipients SET push_status=$3 WHERE alert_id=$1 AND user_id=$2 AND push_status='sending' AND attempted_at=$4`, id, user, status, attempt)
}

func (s *server) safetyAlertStatus(ctx context.Context, id int64, kind string) (safetyAlertResult, error) {
	result := safetyAlertResult{ID: id, Kind: kind, Status: "no_recipients", Recipients: []safetyAlertRecipient{}}
	rows, err := s.db.Query(ctx, `SELECT r.user_id,r.id,v.id IS NOT NULL,COALESCE(v.location_granted,FALSE),
 CASE WHEN v.id IS NULL THEN 'revoked' WHEN a.created_at<=NOW()-INTERVAL '15 minutes' AND r.push_status NOT IN ('accepted','partial') THEN 'expired' ELSE r.push_status END
 FROM safety_alert_recipients r JOIN safety_alerts a ON a.id=r.alert_id LEFT JOIN visible_safety_alert_recipients v ON v.id=r.id WHERE r.alert_id=$1 ORDER BY r.user_id`, id)
	if err != nil {
		return result, err
	}
	defer rows.Close()
	all := true
	visible := 0
	for rows.Next() {
		var x safetyAlertRecipient
		if err = rows.Scan(&x.UserID, &x.NotificationID, &x.InApp, &x.LocationShared, &x.PushStatus); err != nil {
			return result, err
		}
		if x.InApp {
			visible++
		}
		if !x.InApp || x.PushStatus != "accepted" {
			all = false
		}
		result.Recipients = append(result.Recipients, x)
	}
	if visible > 0 {
		result.Status = "partial"
		if all {
			result.Status = "accepted"
		}
	}
	return result, rows.Err()
}

func (s *server) getSafetyAlert(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	ctx := r.Context()
	id, ok := parseID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var owner int64
	var kind string
	err := s.db.QueryRow(ctx, "SELECT sender_id,kind FROM safety_alerts WHERE id=$1", id).Scan(&owner, &kind)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "alert not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load safety alert")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if owner == claims.UserID {
		result, err := s.safetyAlertStatus(ctx, id, kind)
		if err != nil {
			httpx.Error(w, 503, "cannot load safety alert")
			return
		}
		httpx.JSON(w, 200, result)
		return
	}
	var point locationPoint
	var created time.Time
	err = s.db.QueryRow(ctx, `SELECT CASE WHEN v.location_granted THEN a.latitude END,CASE WHEN v.location_granted THEN a.longitude END,a.created_at
 FROM visible_safety_alert_recipients v JOIN safety_alerts a ON a.id=v.alert_id WHERE a.id=$1 AND v.user_id=$2`, id, claims.UserID).Scan(&point.Latitude, &point.Longitude, &created)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "alert not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "cannot load safety alert")
		return
	}
	result := map[string]any{"id": id, "senderId": owner, "kind": kind, "createdAt": created}
	if point.valid() {
		result["coordinates"] = point
	}
	httpx.JSON(w, 200, result)
}
