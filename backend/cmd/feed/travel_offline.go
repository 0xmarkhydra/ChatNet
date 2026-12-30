package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"fmt"
	"net/http"
	"net/url"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const offlineMaxItems = 10000
const offlineMaxAge = 3600

type offlineFile struct {
	Resource    string `json:"resource"`
	ResourceID  string `json:"resourceId"`
	Name        string `json:"name"`
	ContentType string `json:"contentType"`
	SizeBytes   int64  `json:"sizeBytes"`
	MetadataURL string `json:"metadataUrl"`
}

type offlinePlace struct {
	placeLabel
	Latitude  float64 `json:"latitude"`
	Longitude float64 `json:"longitude"`
}

type travelOfflinePackage struct {
	ViewerID      int64            `json:"viewerId"`
	OwnerID       int64            `json:"ownerId"`
	MaxAgeSeconds int              `json:"maxAgeSeconds"`
	Trip          map[string]any   `json:"trip"`
	Stages        []travelStage    `json:"stages"`
	CanEdit       bool             `json:"canEdit"`
	Places        []offlinePlace   `json:"places"`
	Documents     []travelDocument `json:"documents"`
	Packing       packingList      `json:"packing"`
	Expenses      []travelExpense  `json:"expenses"`
	Budgets       []travelBudget   `json:"budgets"`
	Emergency     emergencyCatalog `json:"emergency"`
	Files         []offlineFile    `json:"files"`
}

func (s *server) readOfflinePackage(ctx context.Context, tx pgx.Tx, r *http.Request, owner, viewer int64, trip string) (travelOfflinePackage, error) {
	p := travelOfflinePackage{ViewerID: viewer, OwnerID: owner, MaxAgeSeconds: offlineMaxAge, Stages: []travelStage{}, Places: []offlinePlace{}, Documents: []travelDocument{}, Expenses: []travelExpense{}, Budgets: []travelBudget{}, Files: []offlineFile{}}
	var t travelTrip
	var cover []byte
	var details bool
	var ownerName string
	var updatedAt time.Time
	if err := tx.QueryRow(ctx, `SELECT t.id::text,t.title,t.destination,t.start_date::text,t.end_date::text,t.shared,
 t.current_trip AND t.end_date >= (NOW() AT TIME ZONE 'UTC')::date,
 t.looking_for_companion AND t.current_trip AND t.end_date >= (NOW() AT TIME ZONE 'UTC')::date,t.cover,u.username,t.updated_at,
 ($3=t.user_id OR (t.shared AND COALESCE(ps.visibility,'counts')='details'))
 FROM travel_trips t JOIN users u ON u.id=t.user_id LEFT JOIN travel_passport_settings ps ON ps.user_id=t.user_id WHERE t.user_id=$1 AND t.id=$2::uuid`, owner, trip, viewer).Scan(&t.ID, &t.Title, &t.Destination, &t.StartDate, &t.EndDate, &t.Shared, &t.Current, &t.LookingForCompanion, &cover, &ownerName, &updatedAt, &details); err != nil {
		return p, err
	}
	p.Trip = map[string]any{"id": t.ID, "title": t.Title}
	base := "/api/feed/travel/me/trips/" + trip
	if username := r.PathValue("username"); username != "" {
		base = "/api/feed/travel/shared/" + url.PathEscape(username) + "/" + trip
	}
	if details {
		p.Trip["updatedAt"] = updatedAt
		p.Trip["destination"] = t.Destination
		p.Trip["startDate"] = t.StartDate
		p.Trip["endDate"] = t.EndDate
		p.Trip["shared"] = t.Shared
		p.Trip["current"] = t.Current
		p.Trip["lookingForCompanion"] = t.LookingForCompanion
		var c storedTripCover
		if json.Unmarshal(cover, &c) == nil {
			if c.Image == nil && (c.Preset == "coast" || c.Preset == "heritage" || c.Preset == "highlands") {
				p.Trip["cover"] = map[string]string{"preset": c.Preset}
			}
			if c.Preset == "" && c.Image != nil && c.Image.Kind == "image" && s.storage != nil && s.storage.Owns(c.Image.StorageRef, "feed", owner) {
				p.Files = append(p.Files, offlineFile{"cover", trip, c.Image.Name, c.Image.ContentType, c.Image.SizeBytes, "/api/feed/travel/passports/" + url.PathEscape(ownerName) + "/trips"})
			}
		}
	}
	var err error
	p.CanEdit, err = stageCanEdit(ctx, tx, owner, viewer, trip)
	if err != nil {
		return p, err
	}
	rows, err := tx.Query(ctx, stageSelectSQL+" WHERE i.user_id=$1 AND i.trip_id=$3::uuid AND i.deleted_at IS NULL ORDER BY i.day,i.position,i.starts_at NULLS LAST,i.id LIMIT 10001", owner, viewer, trip)
	if err != nil {
		return p, err
	}
	for rows.Next() {
		v, e := scanStageRecord(rows)
		if e != nil {
			rows.Close()
			return p, e
		}
		for i := range v.stage.Photos {
			a := &v.stage.Photos[i]
			a.URL = ""
			p.Files = append(p.Files, offlineFile{"stage", v.stage.ID, a.Name, a.ContentType, a.SizeBytes, base + "/stages"})
		}
		p.Stages = append(p.Stages, v.stage)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return p, err
	}
	if len(p.Stages) > offlineMaxItems {
		return p, errOfflineTooLarge
	}
	// Resolve distinct trip keys before looking up the catalog, keeping saved stops owner-only.
	rows, err = tx.Query(ctx, `SELECT l.id,l.name,l.latitude,l.longitude FROM (
 SELECT i.place_id FROM travel_trip_stages i WHERE i.user_id=$1 AND i.trip_id=$2::uuid AND i.deleted_at IS NULL AND i.place_id IS NOT NULL
 UNION
 SELECT x.place_id FROM travel_trip_places x WHERE $1=$3 AND x.user_id=$1 AND x.trip_id=$2::uuid
 ) selected
 JOIN LATERAL (SELECT id,name,latitude,longitude FROM places WHERE id=selected.place_id LIMIT 1) l ON TRUE ORDER BY l.id LIMIT 10001`, owner, trip, viewer)
	if err != nil {
		return p, err
	}
	for rows.Next() {
		var v offlinePlace
		if err = rows.Scan(&v.ID, &v.Name, &v.Latitude, &v.Longitude); err != nil {
			rows.Close()
			return p, err
		}
		p.Places = append(p.Places, v)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return p, err
	}
	if len(p.Places) > offlineMaxItems {
		return p, errOfflineTooLarge
	}
	rows, err = tx.Query(ctx, travelDocumentSelect+" WHERE d.user_id=$1 AND d.trip_id=$2::uuid AND "+travelDocumentVisible+" ORDER BY d.updated_at DESC,d.id LIMIT 10001", owner, trip, viewer)
	if err != nil {
		return p, err
	}
	for rows.Next() {
		d, e := scanTravelDocument(rows)
		if e != nil {
			rows.Close()
			return p, e
		}
		if d.Attachment != nil {
			p.Files = append(p.Files, offlineFile{"document", d.ID, d.Attachment.Name, d.Attachment.ContentType, d.Attachment.SizeBytes, base + "/documents/" + d.ID})
		}
		p.Documents = append(p.Documents, d)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return p, err
	}
	if len(p.Documents) > offlineMaxItems {
		return p, errOfflineTooLarge
	}
	p.Packing, err = readPacking(ctx, tx, owner, viewer, trip)
	if err != nil {
		return p, err
	}
	rows, err = tx.Query(ctx, expenseSelectSQL+" WHERE e.user_id=$1 AND e.trip_id=$2::uuid AND e.deleted_at IS NULL ORDER BY e.day DESC,e.id DESC LIMIT 10001", owner, trip)
	if err != nil {
		return p, err
	}
	for rows.Next() {
		e, err := scanTravelExpense(rows)
		if err != nil {
			rows.Close()
			return p, err
		}
		p.Expenses = append(p.Expenses, e)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return p, err
	}
	if len(p.Expenses) > offlineMaxItems {
		return p, errOfflineTooLarge
	}
	rows, err = tx.Query(ctx, "SELECT currency,amount_minor,version FROM travel_trip_budgets WHERE user_id=$1 AND trip_id=$2::uuid ORDER BY currency", owner, trip)
	if err != nil {
		return p, err
	}
	for rows.Next() {
		var b travelBudget
		if err = rows.Scan(&b.Currency, &b.AmountMinor, &b.Version); err != nil {
			rows.Close()
			return p, err
		}
		p.Budgets = append(p.Budgets, b)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return p, err
	}
	if err = json.Unmarshal(emergencyContactsData, &p.Emergency); err != nil {
		return p, err
	}
	if p.Emergency.Version == "" {
		return p, fmt.Errorf("missing emergency catalog version")
	}
	return p, nil
}

var errOfflineTooLarge = fmt.Errorf("offline package too large")

func (s *server) travelOffline(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-offline", 20, time.Minute) {
		return
	}
	if _, ok = travelResourceID(w, r.PathValue("id")); !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 15*time.Second)
	defer cancel()
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead})
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, c.UserID)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	p, err := s.readOfflinePackage(ctx, tx, r, owner, c.UserID, trip)
	if err == errOfflineTooLarge {
		httpx.Error(w, 413, "offline package too large")
		return
	}
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		expenseAccessError(w, err)
		return
	}
	body, err := json.Marshal(p)
	if err != nil {
		httpx.Error(w, 503, "offline package unavailable")
		return
	}
	etag := fmt.Sprintf("\"%x\"", sha256.Sum256(body))
	w.Header().Set("ETag", etag)
	w.Header().Set("X-Offline-Expires-At", time.Now().UTC().Add(time.Duration(offlineMaxAge)*time.Second).Format(time.RFC3339))
	w.Header().Set("Vary", "Authorization")
	for _, candidate := range strings.Split(r.Header.Get("If-None-Match"), ",") {
		if strings.TrimPrefix(strings.TrimSpace(candidate), "W/") == etag || strings.TrimSpace(candidate) == "*" {
			w.WriteHeader(304)
			return
		}
	}
	w.Header().Set("Content-Type", "application/json")
	w.WriteHeader(200)
	_, _ = w.Write(body)
}
