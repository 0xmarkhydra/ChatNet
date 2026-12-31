package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"sort"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	traveldomain "chatnet/cmd/feed/internal/travel"
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

const travelMaxCheckins = 10000

type travelTrip struct {
	ID                  string           `json:"id"`
	Title               string           `json:"title"`
	Destination         string           `json:"destination"`
	StartDate           string           `json:"startDate"`
	EndDate             string           `json:"endDate"`
	Shared              bool             `json:"shared"`
	Current             bool             `json:"current"`
	LookingForCompanion bool             `json:"lookingForCompanion"`
	Cover               *travelTripCover `json:"cover,omitempty"`
}
type travelPassport struct {
	IsOwner          bool                 `json:"isOwner"`
	Visibility       string               `json:"visibility"`
	CatalogVersion   string               `json:"catalogVersion"`
	GeographyStatus  string               `json:"geographyStatus"`
	GeographyVersion string               `json:"geographyVersion,omitempty"`
	ProvincesVisited *int                 `json:"provincesVisited"`
	ProvincesTotal   *int                 `json:"provincesTotal"`
	CountriesCount   *int                 `json:"countriesCount"`
	Provinces        []traveldomain.Visit `json:"provinces"`
	Countries        []traveldomain.Visit `json:"countries"`
	TripsCount       *int                 `json:"tripsCount"`
	TripsThisMonth   *int                 `json:"tripsThisMonth"`
	Trips            []travelTrip         `json:"trips"`
	CurrentTrip      *travelTrip          `json:"currentTrip"`
	Badges           []string             `json:"badges"`
	BadgeLevels      []travelBadgeLevel   `json:"badgeLevels"`
	BadgeProgress    []traveldomain.Badge `json:"badgeProgress,omitempty"`
	Level            *traveldomain.Level  `json:"level,omitempty"`
	PinnedBadge      string               `json:"pinnedBadge,omitempty"`
	Appearance       *passportAppearance  `json:"appearance,omitempty"`
	Photos           []passportPhoto      `json:"photos,omitempty"`
}

func travelInt(n int) *int { return &n }

func travelBadges(provinces, countries, trips int) []string {
	out := []string{}
	if provinces > 0 || countries > 0 {
		out = append(out, "first_checkin")
	}
	if provinces >= 10 {
		out = append(out, "ten_provinces")
	}
	if provinces >= len(travelProvinces) {
		out = append(out, "all_vietnam")
	}
	if countries >= 3 {
		out = append(out, "three_countries")
	}
	if trips >= 5 {
		out = append(out, "five_shared_trips")
	}
	return out
}
func travelVisitList(m map[string]time.Time) []traveldomain.Visit {
	out := make([]traveldomain.Visit, 0, len(m))
	for code, t := range m {
		out = append(out, traveldomain.Visit{Code: code, FirstVisitedAt: t})
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].FirstVisitedAt.Equal(out[j].FirstVisitedAt) {
			return out[i].Code < out[j].Code
		}
		return out[i].FirstVisitedAt.Before(out[j].FirstVisitedAt)
	})
	return out
}
func travelRemember(m map[string]time.Time, code string, t time.Time) {
	if code == "" {
		return
	}
	if old, ok := m[code]; !ok || t.Before(old) {
		m[code] = t
	}
}
func validTravelCheckin(location *postLocation, created time.Time) bool {
	return validPostLocation(location, created) && *location.Accuracy <= 1000
}
func (s *server) travelCatalog(w http.ResponseWriter, r *http.Request) {
	httpx.JSON(w, 200, map[string]any{"version": travelCatalogVersion, "countryCode": "VN", "provinces": travelProvinces, "provincesTotal": len(travelProvinces), "tripCoverPresets": tripCoverPresets, "tripCoverUpload": s.storage != nil && s.storage.Configured()})
}
func (s *server) travelSummary(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	username := strings.ToLower(strings.TrimSpace(r.PathValue("username")))
	if username == "" || len(username) > 64 {
		httpx.Error(w, 404, "profile not found")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-summary", 60, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		httpx.Error(w, 503, "travel passport unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var userID int64
	var visibility string
	var pinned *string
	var appearanceRaw []byte
	var photosRaw []byte
	err = tx.QueryRow(ctx, `
 SELECT u.id,COALESCE(t.visibility,'counts'),t.pinned_badge,t.appearance_json,t.photos_json FROM users u
 LEFT JOIN travel_passport_settings t ON t.user_id=u.id
 WHERE u.username=$1 AND NOT EXISTS (SELECT 1 FROM user_blocks b
 WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))`, username, claims.UserID).Scan(&userID, &visibility, &pinned, &appearanceRaw, &photosRaw)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "profile not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "travel passport unavailable")
		return
	}
	owner := userID == claims.UserID
	out := travelPassport{IsOwner: owner, Visibility: visibility, CatalogVersion: travelCatalogVersion, GeographyStatus: "hidden"}
	if !owner && visibility == "private" {
		httpx.JSON(w, 200, out)
		return
	}
	out.Appearance = decodePassportAppearance(appearanceRaw)
	details := owner || visibility == "details"
	if details {
		out.ProvincesTotal = travelInt(len(travelProvinces))
		out.Photos = s.passportPhotosRead(userID, photosRaw)
	}
	var trips, month int
	err = tx.QueryRow(ctx, `SELECT count(*),count(*) FILTER (WHERE created_at>=date_trunc('month',NOW() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC')
 FROM travel_trips WHERE user_id=$1 AND shared`, userID).Scan(&trips, &month)
	if err != nil {
		httpx.Error(w, 503, "travel passport unavailable")
		return
	}
	out.TripsCount = travelInt(trips)
	out.TripsThisMonth = travelInt(month)
	if details {
		out.Trips = []travelTrip{}
		rows, err := tx.Query(ctx, `SELECT id::text,title,destination,start_date::text,end_date::text,shared,
 current_trip AND end_date >= (NOW() AT TIME ZONE 'UTC')::date,
 looking_for_companion AND current_trip AND end_date >= (NOW() AT TIME ZONE 'UTC')::date, cover
 FROM travel_trips WHERE user_id=$1 AND shared ORDER BY created_at DESC,id LIMIT 3`, userID)
		if err != nil {
			httpx.Error(w, 503, "travel passport unavailable")
			return
		}
		for rows.Next() {
			var t travelTrip
			var cover []byte
			if err := rows.Scan(&t.ID, &t.Title, &t.Destination, &t.StartDate, &t.EndDate, &t.Shared, &t.Current, &t.LookingForCompanion, &cover); err != nil {
				rows.Close()
				httpx.Error(w, 503, "travel passport unavailable")
				return
			}
			t.Cover = s.tripCoverRead(userID, cover)
			out.Trips = append(out.Trips, t)
		}
		err = rows.Err()
		rows.Close()
		if err != nil {
			httpx.Error(w, 503, "travel passport unavailable")
			return
		}
		var current travelTrip
		var cover []byte
		err = tx.QueryRow(ctx, `SELECT id::text,title,destination,start_date::text,end_date::text,shared,current_trip,looking_for_companion,cover
 FROM travel_trips WHERE user_id=$1 AND current_trip AND ($2 OR shared)
 AND (NOW() AT TIME ZONE 'UTC')::date BETWEEN start_date AND end_date`, userID, owner).Scan(&current.ID, &current.Title, &current.Destination, &current.StartDate, &current.EndDate, &current.Shared, &current.Current, &current.LookingForCompanion, &cover)
		if err == nil {
			current.Cover = s.tripCoverRead(userID, cover)
			out.CurrentTrip = &current
		} else if !errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 503, "travel passport unavailable")
			return
		}
	}
	out.GeographyStatus = "unavailable"
	if s.travelGeo != nil {
		out.GeographyVersion = s.travelGeo.Version
		rows, err := tx.Query(ctx, `SELECT p.id,p.publish_location,p.created_at,split_part(p.content, chr(10), 1),left(p.content, 2000),
 char_length(p.content)-char_length(split_part(p.content, chr(10), 1)),
 EXISTS(SELECT 1 FROM post_attachments a WHERE a.post_id=p.id AND a.kind='image') FROM posts p
 WHERE p.user_id=$1 AND p.moderation_removed_at IS NULL AND p.visibility='public' AND p.community_id IS NULL AND p.repost_of IS NULL
 AND (p.publish_location IS NOT NULL OR p.content LIKE '📍 %')
 AND (p.publish_location IS NOT NULL OR strpos(split_part(p.content, chr(10), 1), ' [map:') > 0) AND `+feedAccessSQL+` ORDER BY p.id DESC LIMIT $3`, userID, claims.UserID, travelMaxCheckins+1)
		if err != nil {
			httpx.Error(w, 503, "travel passport unavailable")
			return
		}
		provinces, countries := map[string]time.Time{}, map[string]time.Time{}
		count, unresolved := 0, 0
		// Exact coordinates only: repeated check-ins can reuse lookup without
		// rounding across administrative boundaries.
		resolved := make(map[travelPoint][2]string)
		tally := travelBadgeTally{}
		for rows.Next() {
			var raw []byte
			var created time.Time
			var firstLine string
			var checkin travelBadgeCheckin
			if err := rows.Scan(&checkin.postID, &raw, &created, &firstLine, &checkin.text, &checkin.storyLength, &checkin.photo); err != nil {
				rows.Close()
				httpx.Error(w, 503, "travel passport unavailable")
				return
			}
			count++
			if count > travelMaxCheckins {
				break
			}
			var loc postLocation
			if len(raw) > 0 && json.Unmarshal(raw, &loc) != nil {
				loc = postLocation{}
			}
			key, evidenceAt, ok := travelCheckinPoint(firstLine, &loc, created)
			if !ok {
				continue
			}
			codes, found := resolved[key]
			if !found {
				codes[0], codes[1] = s.travelGeo.resolve(key[1], key[0])
				resolved[key] = codes
			}
			country, province := codes[0], codes[1]
			if country == "" || (country == "VN" && province == "") {
				unresolved++
			}
			travelRemember(countries, country, evidenceAt)
			travelRemember(provinces, province, evidenceAt)
			if details {
				checkin.point, checkin.at, checkin.country, checkin.province = key, evidenceAt, country, province
				tally.add(checkin)
			}
		}
		err = rows.Err()
		rows.Close()
		if err != nil {
			httpx.Error(w, 503, "travel passport unavailable")
			return
		}
		if count <= travelMaxCheckins {
			out.GeographyStatus = "ready"
			if unresolved > 0 {
				out.GeographyStatus = "partial"
			}
			out.ProvincesVisited = travelInt(len(provinces))
			out.CountriesCount = travelInt(len(countries))
			if details {
				out.Provinces = travelVisitList(provinces)
				out.Countries = travelVisitList(countries)
				out.Badges = travelBadges(len(provinces), len(countries), trips)
				companions, err := travelCompanions(ctx, tx, userID)
				if err != nil {
					httpx.Error(w, 503, "travel passport unavailable")
					return
				}
				out.BadgeLevels = tally.levels(companions, owner)
			}
		} else {
			out.GeographyStatus = "limit_exceeded"
		}
	}
	if details && out.Badges == nil {
		out.Badges = travelBadges(0, 0, trips)
	}
	if details {
		// Food check-ins need no geography, so the badge counts even when
		// boundaries are unavailable.
		food, err := travelFoodPosts(ctx, tx, userID, claims.UserID)
		if err != nil {
			httpx.Error(w, 503, "travel passport unavailable")
			return
		}
		out.BadgeProgress = traveldomain.BadgeProgress(out.Provinces, out.Countries, food)
		level := traveldomain.LevelFor(out.BadgeProgress)
		out.Level = &level
		if pinned != nil {
			for _, b := range out.BadgeProgress {
				if b.ID == *pinned && b.Unlocked {
					out.PinnedBadge = b.ID
				}
			}
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "travel passport unavailable")
		return
	}
	httpx.JSON(w, 200, out)
}
func travelDecode(w http.ResponseWriter, r *http.Request, v any) bool {
	return travelDecodeLimit(w, r, v, 4096)
}

func travelDecodeLimit(w http.ResponseWriter, r *http.Request, v any, limit int64) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, limit))
	d.DisallowUnknownFields()
	if d.Decode(v) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return false
	}
	return true
}
func (s *server) updateTravelVisibility(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	var body struct {
		Visibility string `json:"visibility"`
	}
	if !travelDecode(w, r, &body) {
		return
	}
	if body.Visibility != "private" && body.Visibility != "counts" && body.Visibility != "details" {
		httpx.Error(w, 400, "invalid visibility")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-settings", 30, time.Minute) {
		return
	}
	_, err := s.db.Exec(r.Context(), `INSERT INTO travel_passport_settings(user_id,visibility) VALUES($1,$2) ON CONFLICT(user_id) DO UPDATE SET visibility=EXCLUDED.visibility`, claims.UserID, body.Visibility)
	if err != nil {
		httpx.Error(w, 503, "travel settings unavailable")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeTrips, claims.UserID)
	httpx.JSON(w, 200, body)
}
func validTravelText(v string, max int) bool {
	return utf8.ValidString(v) && utf8.RuneCountInString(v) > 0 && utf8.RuneCountInString(v) <= max && strings.IndexFunc(v, unicode.IsControl) < 0
}
func validTravelTrip(t travelTrip) bool {
	a, e1 := time.Parse("2006-01-02", t.StartDate)
	b, e2 := time.Parse("2006-01-02", t.EndDate)
	return validTravelText(t.Title, 120) && validTravelText(t.Destination, 160) && e1 == nil && e2 == nil && a.Year() >= 1900 && b.Year() <= 2100 && !b.Before(a) && (!t.LookingForCompanion || t.Current)
}
func (s *server) putTravelTrip(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	id, err := uuid.Parse(r.PathValue("id"))
	if err != nil || id == uuid.Nil {
		httpx.Error(w, 400, "invalid trip id")
		return
	}
	var in travelTripWrite
	if !travelDecode(w, r, &in) {
		return
	}
	t := in.travelTrip
	if t.ID != "" && t.ID != id.String() {
		httpx.Error(w, 400, "trip id mismatch")
		return
	}
	t.ID = id.String()
	t.Title = strings.TrimSpace(t.Title)
	t.Destination = strings.TrimSpace(t.Destination)
	if !validTravelTrip(t) {
		httpx.Error(w, 400, "invalid trip")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-trip", 30, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	cover, updateCover, err := s.tripCoverWrite(ctx, claims.UserID, in)
	if err != nil {
		httpx.Error(w, 400, "invalid trip cover")
		return
	}
	var stored []byte
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	defer tx.Rollback(ctx)
	// Release an expired current trip atomically with the next write.
	if t.Current {
		if _, err = tx.Exec(ctx, `UPDATE travel_trips SET current_trip=FALSE,looking_for_companion=FALSE,updated_at=NOW()
 WHERE user_id=$1 AND current_trip AND end_date < (NOW() AT TIME ZONE 'UTC')::date`, claims.UserID); err != nil {
			httpx.Error(w, 503, "travel trip unavailable")
			return
		}
	}
	err = tx.QueryRow(ctx, `INSERT INTO travel_trips(user_id,id,title,destination,start_date,end_date,shared,current_trip,looking_for_companion,cover)
 VALUES($1,$2::uuid,$3,$4,$5::date,$6::date,$7,$8 AND $6::date >= (NOW() AT TIME ZONE 'UTC')::date,$9 AND $6::date >= (NOW() AT TIME ZONE 'UTC')::date,$10::jsonb)
 ON CONFLICT(user_id,id) DO UPDATE SET title=EXCLUDED.title,destination=EXCLUDED.destination,start_date=EXCLUDED.start_date,end_date=EXCLUDED.end_date,shared=EXCLUDED.shared,current_trip=EXCLUDED.current_trip,looking_for_companion=EXCLUDED.looking_for_companion,cover=CASE WHEN $11 THEN EXCLUDED.cover ELSE travel_trips.cover END,updated_at=NOW()
 RETURNING current_trip,looking_for_companion,cover`,
		claims.UserID, t.ID, t.Title, t.Destination, t.StartDate, t.EndDate, t.Shared, t.Current, t.LookingForCompanion, cover, updateCover).Scan(&t.Current, &t.LookingForCompanion, &stored)
	if err != nil {
		var pgErr *pgconn.PgError
		if errors.As(err, &pgErr) && pgErr.Code == "23505" {
			httpx.Error(w, 409, "another current trip exists")
			return
		}
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	if r.URL.Query().Has("place") {
		place := r.URL.Query().Get("place")
		if place == "" || len(place) > 48 {
			httpx.Error(w, 400, "invalid place")
			return
		}
		if _, err = tx.Exec(ctx, addTripPlaceSQL, claims.UserID, t.ID, place); err != nil {
			httpx.Error(w, 503, "travel trip unavailable")
			return
		}
		var linked bool
		if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM travel_trip_places WHERE user_id=$1 AND trip_id=$2::uuid AND place_id=$3)", claims.UserID, t.ID, place).Scan(&linked); err != nil {
			httpx.Error(w, 503, "travel trip unavailable")
			return
		}
		if !linked {
			httpx.Error(w, 404, "place not found")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	s.publishTravelTripUpdate(r.Context(), travelScopeTrips, claims.UserID, t.ID, false)
	t.Cover = s.tripCoverRead(claims.UserID, stored)
	httpx.JSON(w, 200, t)
}
func (s *server) deleteTravelTrip(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	id, err := uuid.Parse(r.PathValue("id"))
	if err != nil || id == uuid.Nil {
		httpx.Error(w, 400, "invalid trip id")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-trip", 30, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	defer tx.Rollback(ctx)
	// Serialize with invitations and capture recipients before cascading deletion.
	var locked int
	err = tx.QueryRow(ctx, `SELECT 1 FROM travel_trips WHERE user_id=$1 AND id=$2::uuid FOR UPDATE`, claims.UserID, id.String()).Scan(&locked)
	if errors.Is(err, pgx.ErrNoRows) {
		w.WriteHeader(204)
		return
	}
	if err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	recipients, err := travelTripRecipients(ctx, tx, claims.UserID, id.String(), false)
	if err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	if _, err = tx.Exec(ctx, `DELETE FROM travel_trips WHERE user_id=$1 AND id=$2::uuid`, claims.UserID, id.String()); err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeTrips, recipients...)
	w.WriteHeader(204)
}
