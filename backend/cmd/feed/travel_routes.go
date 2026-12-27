package main

import (
	"context"
	"errors"
	"net/http"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

func (s *server) mountTravelPassport(mux *http.ServeMux) {
	s.mountTravelExpenses(mux)
	s.mountTravelSettlements(mux)
	s.mountTravelDocuments(mux)
	s.mountTravelPacking(mux)
	mount := func(pattern string, h http.HandlerFunc) {
		mux.Handle(pattern, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
	mount("GET /api/feed/travel/companions", s.travelCompanions)
	mount("GET /api/feed/travel/catalog", s.travelCatalog)
	mount("GET /api/feed/travel/emergency/{country}", s.travelEmergencyContacts)
	mount("GET /api/feed/travel/me/trips/{id}/offline-package", s.travelOffline)
	mount("GET /api/feed/travel/shared/{username}/{id}/offline-package", s.travelOffline)
	mount("GET /api/feed/travel/passports/{username}/journal", s.travelNotes)
	mount("PUT /api/feed/travel/me/journal/{id}", s.travelNoteWrite)
	mount("DELETE /api/feed/travel/me/journal/{id}", s.travelNoteWrite)
	mount("GET /api/feed/travel/me/trips/{id}/recaps", s.travelRecaps)
	mount("GET /api/feed/travel/me/trips/{id}/members", s.travelMembers)
	mount("PUT /api/feed/travel/me/trips/{id}/members/{username}", s.travelMemberWrite)
	mount("DELETE /api/feed/travel/me/trips/{id}/members/{username}", s.travelMemberWrite)
	mount("PUT /api/feed/travel/me/trips/{id}/members/{username}/editor", s.travelStageEditorWrite)
	mount("GET /api/feed/travel/me/invitations", s.travelInvitations)
	mount("PUT /api/feed/travel/me/invitations/{username}/{id}", s.travelInvitationWrite)
	mount("DELETE /api/feed/travel/me/invitations/{username}/{id}", s.travelInvitationWrite)
	mount("GET /api/feed/travel/me/social", s.travelSocialRead)
	mount("PUT /api/feed/travel/me/social/join-requests/{id}/{username}", s.travelJoinAnswer)
	mount("PUT /api/feed/travel/me/social/poll", s.travelPollWrite)
	mount("DELETE /api/feed/travel/me/social/poll", s.travelPollWrite)
	mount("PUT /api/feed/travel/me/social/draft", s.travelPollDecide)
	mount("GET /api/feed/travel/passports/{username}/social", s.travelSocialRead)
	mount("PUT /api/feed/travel/passports/{username}/social/join", s.travelJoinWrite)
	mount("PUT /api/feed/travel/passports/{username}/social/vote", s.travelPollVote)
	mount("GET /api/feed/travel/shared/{username}/{id}/stages", s.travelSharedStages)
	mount("PUT /api/feed/travel/shared/{username}/{id}/stages/{item}", s.travelSharedStageWrite)
	mount("DELETE /api/feed/travel/shared/{username}/{id}/stages/{item}", s.travelSharedStageWrite)
	mount("PUT /api/feed/travel/shared/{username}/{id}/stages/order", s.reorderTravelStages)
	mount("GET /api/feed/travel/passports/{username}", s.travelSummary)
	mount("GET /api/feed/travel/passports/{username}/trips", s.listTravelTrips)
	mount("GET /api/feed/travel/me/trips", s.listMyTravelTrips)
	mount("PUT /api/feed/travel/me/settings", s.updateTravelVisibility)
	mount("PUT /api/feed/travel/me/appearance", s.updateTravelAppearance)
	mount("PUT /api/feed/travel/me/photos/{slot}", s.upsertTravelPhoto)
	mount("DELETE /api/feed/travel/me/photos/{slot}", s.deleteTravelPhoto)
	mount("PUT /api/feed/travel/me/pinned-badge", s.updateTravelPinnedBadge)
	mount("PUT /api/feed/travel/me/trips/{id}", s.putTravelTrip)
	mount("DELETE /api/feed/travel/me/trips/{id}", s.deleteTravelTrip)
	mount("PUT /api/feed/travel/me/trips/{id}/places/{place}", s.changeTripPlace)
	mount("DELETE /api/feed/travel/me/trips/{id}/places/{place}", s.changeTripPlace)
	mount("GET /api/feed/travel/me/memories", s.listTravelMemories)
	mount("POST /api/feed/travel/me/memories", s.saveTravelMemories)
	mount("DELETE /api/feed/travel/me/memories/{id}", s.deleteTravelMemory)
	mount("GET /api/feed/travel/me/notes", s.listTravelNotes)
	mount("GET /api/feed/travel/me/notes/{id}", s.getTravelNote)
	mount("PUT /api/feed/travel/me/import/{id}", s.importTravelLocal)
	mount("PUT /api/feed/travel/me/notes/{id}", s.putTravelNote)
	mount("DELETE /api/feed/travel/me/notes/{id}", s.deleteTravelNote)
	mount("GET /api/feed/travel/me/wishes", s.listTravelWishes)
	mount("PUT /api/feed/travel/me/wishes/{code}", s.changeTravelWish)
	mount("DELETE /api/feed/travel/me/wishes/{code}", s.changeTravelWish)
	mount("GET /api/feed/travel/me/checkins", s.listTravelCheckins)
	mount("GET /api/feed/travel/me/visited", s.travelVisited)
	mount("GET /api/feed/travel/me/annual", s.travelAnnual)
	mount("GET /api/feed/travel/passports/{username}/collections", s.travelCollections)
	mount("GET /api/feed/travel/me/collections", s.myTravelCollections)
	mount("GET /api/feed/travel/passports/{username}/collections/{id}/items", s.travelCollectionItems)
	mount("PUT /api/feed/travel/me/collections/{id}", s.travelCollectionWrite)
	mount("DELETE /api/feed/travel/me/collections/{id}", s.travelCollectionWrite)
	mount("PUT /api/feed/travel/me/collections/{id}/items/{item}", s.travelCollectionItemWrite)
	mount("DELETE /api/feed/travel/me/collections/{id}/items/{item}", s.travelCollectionItemWrite)
	mount("GET /api/feed/travel/me/trips/{id}/stages", s.travelStages)
	mount("PUT /api/feed/travel/me/trips/{id}/stages/{item}", s.travelStageWrite)
	mount("DELETE /api/feed/travel/me/trips/{id}/stages/{item}", s.travelStageWrite)
	mount("PUT /api/feed/travel/me/trips/{id}/stages/order", s.reorderTravelStages)
}

func (s *server) listTravelTrips(w http.ResponseWriter, r *http.Request) {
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
	query, year, valid := travelReadFilters(r)
	if !valid {
		httpx.Error(w, 400, "invalid travel filters")
		return
	}
	limit := 20
	if raw := r.URL.Query().Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	var after *string
	if raw := r.URL.Query().Get("after"); raw != "" {
		id, err := uuid.Parse(raw)
		if err != nil {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		v := id.String()
		after = &v
	}
	if !s.allowFeedWrite(w, r, "travel-trips-list", 60, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		httpx.Error(w, 503, "travel trips unavailable")
		return
	}
	defer tx.Rollback(ctx)
	var userID int64
	var visibility string
	err = tx.QueryRow(ctx, `SELECT u.id,COALESCE(t.visibility,'counts') FROM users u LEFT JOIN travel_passport_settings t ON t.user_id=u.id
 WHERE u.username=$1 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))`, username, claims.UserID).Scan(&userID, &visibility)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "profile not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "travel trips unavailable")
		return
	}
	owner := claims.UserID == userID
	if !owner && visibility != "details" {
		httpx.Error(w, 404, "travel trips not available")
		return
	}
	rows, err := tx.Query(ctx, `SELECT id::text,title,destination,start_date::text,end_date::text,shared,
 current_trip AND end_date >= (NOW() AT TIME ZONE 'UTC')::date,
 looking_for_companion AND current_trip AND end_date >= (NOW() AT TIME ZONE 'UTC')::date, cover,
 CASE WHEN $2 THEN (SELECT jsonb_agg(jsonb_build_object('id',l.id,'name',l.name) ORDER BY x.added_at,l.id)
 FROM travel_trip_places x JOIN places l ON l.id=x.place_id
 WHERE x.user_id=travel_trips.user_id AND x.trip_id=travel_trips.id) END
 FROM travel_trips WHERE user_id=$1 AND ($2 OR shared) AND ($3::uuid IS NULL OR id>$3::uuid)
 AND ($5='' OR strpos(`+searchx.FoldSQL("title || ' ' || destination")+`,`+searchx.FoldSQL("$5")+`)>0)
 AND ($6::int=0 OR extract(year FROM start_date)=$6) ORDER BY id LIMIT $4`, userID, owner, after, limit+1, query, year)
	if err != nil {
		httpx.Error(w, 503, "travel trips unavailable")
		return
	}
	type listedTrip struct {
		travelTrip
		Stops []placeLabel `json:"stops,omitempty"`
	}
	items := []listedTrip{}
	for rows.Next() {
		var t listedTrip
		var cover []byte
		if err := rows.Scan(&t.ID, &t.Title, &t.Destination, &t.StartDate, &t.EndDate, &t.Shared, &t.Current, &t.LookingForCompanion, &cover, &t.Stops); err != nil {
			rows.Close()
			httpx.Error(w, 503, "travel trips unavailable")
			return
		}
		t.Cover = s.tripCoverRead(userID, cover)
		items = append(items, t)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		httpx.Error(w, 503, "travel trips unavailable")
		return
	}
	var next *string
	if len(items) > limit {
		items = items[:limit]
		v := items[len(items)-1].ID
		next = &v
	}
	if err = tx.Commit(ctx); err != nil {
		httpx.Error(w, 503, "travel trips unavailable")
		return
	}
	httpx.JSON(w, 200, map[string]any{"trips": items, "nextCursor": next})
}

// A duplicate PUT is a no-op; the composite foreign key binds each stop to its owner.
const addTripPlaceSQL = `INSERT INTO travel_trip_places(user_id,trip_id,place_id)
 SELECT t.user_id,t.id,l.id FROM travel_trips t JOIN places l ON l.id=$3
 WHERE t.user_id=$1 AND t.id=$2::uuid ON CONFLICT DO NOTHING`

func (s *server) changeTripPlace(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	id, err := uuid.Parse(r.PathValue("id"))
	place := r.PathValue("place")
	if err != nil || id == uuid.Nil || place == "" || len(place) > 48 {
		httpx.Error(w, 400, "invalid trip or place")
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
	var found bool
	err = tx.QueryRow(ctx, `SELECT true FROM travel_trips t JOIN places l ON l.id=$3
 WHERE t.user_id=$1 AND t.id=$2::uuid FOR UPDATE OF t`, claims.UserID, id.String(), place).Scan(&found)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip or place not found")
		return
	}
	if err != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	statement := addTripPlaceSQL
	if r.Method == http.MethodDelete {
		statement = "DELETE FROM travel_trip_places WHERE user_id=$1 AND trip_id=$2::uuid AND place_id=$3"
	}
	if _, err = tx.Exec(ctx, statement, claims.UserID, id.String(), place); err != nil || tx.Commit(ctx) != nil {
		httpx.Error(w, 503, "travel trip unavailable")
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
