package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
)

type myTravelTrip struct {
	ID                  string           `json:"id"`
	Title               string           `json:"title"`
	Destination         string           `json:"destination"`
	StartDate           *string          `json:"startDate"`
	EndDate             *string          `json:"endDate"`
	Shared              bool             `json:"shared"`
	Current             bool             `json:"current"`
	LookingForCompanion bool             `json:"lookingForCompanion"`
	Cover               *travelTripCover `json:"cover,omitempty"`
	OwnerID             int64            `json:"ownerId"`
	OwnerUsername       string           `json:"ownerUsername"`
	OwnerDisplayName    string           `json:"ownerDisplayName"`
	IsOwner             bool             `json:"isOwner"`
	CanEdit             bool             `json:"canEdit"`
	MemberCount         int              `json:"memberCount"`
	TimeGroup           string           `json:"timeGroup"`
}

type myTripCursor struct {
	date, id string
	owner    int64
}

func (c myTripCursor) encode() string {
	return base64.RawURLEncoding.EncodeToString([]byte(c.date + "|" + c.id + "|" + strconv.FormatInt(c.owner, 10)))
}
func parseMyTripCursor(raw string) (myTripCursor, bool) {
	data, err := base64.RawURLEncoding.DecodeString(raw)
	if err != nil {
		return myTripCursor{}, false
	}
	dateBytes, rest, ok := bytes.Cut(data, []byte("|"))
	if !ok {
		return myTripCursor{}, false
	}
	idBytes, ownerBytes, ok := bytes.Cut(rest, []byte("|"))
	if !ok || bytes.Contains(ownerBytes, []byte("|")) {
		return myTripCursor{}, false
	}
	date := string(dateBytes)
	if date != "-infinity" {
		if d, e := time.Parse("2006-01-02", date); e != nil || d.Year() < 1 || d.Format("2006-01-02") != date {
			return myTripCursor{}, false
		}
	}
	id, e := uuid.Parse(string(idBytes))
	owner, oe := strconv.ParseInt(string(ownerBytes), 10, 64)
	if e != nil || id == uuid.Nil || oe != nil || owner <= 0 {
		return myTripCursor{}, false
	}
	return myTripCursor{date, id.String(), owner}, true
}

func (s *server) listMyTravelTrips(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	limit := 20
	q := r.URL.Query()
	if q.Has("limit") {
		n, err := strconv.Atoi(q.Get("limit"))
		if err != nil || n < 1 || n > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = n
	}
	var afterDate, afterID *string
	var afterOwner int64
	if q.Has("after") {
		c, ok := parseMyTripCursor(q.Get("after"))
		if !ok {
			httpx.Error(w, 400, "invalid cursor")
			return
		}
		afterDate, afterID, afterOwner = &c.date, &c.id, c.owner
	}
	if !s.allowFeedWrite(w, r, "travel-trips-list", 60, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	// The page and grouped accepted-member counts are calculated in one SQL statement.
	rows, err := s.db.Query(ctx, `WITH visible AS (
 SELECT t.*,u.username,u.display_name,(t.user_id=$1) AS is_owner,
 (t.user_id=$1 OR COALESCE(m.can_edit_stages,FALSE)) AS can_edit,
 CASE WHEN isfinite(t.start_date) AND isfinite(t.end_date) THEN t.start_date ELSE '-infinity'::date END AS sort_date
 FROM travel_trips t JOIN users u ON u.id=t.user_id
 LEFT JOIN travel_trip_members m ON m.user_id=t.user_id AND m.trip_id=t.id AND m.member_id=$1 AND m.accepted
 WHERE (t.user_id=$1 OR m.member_id IS NOT NULL)
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=t.user_id) OR (b.blocked_id=$1 AND b.blocker_id=t.user_id))
 ), page AS (
 SELECT * FROM visible WHERE ($2::date IS NULL OR (sort_date,id,user_id)<($2::date,$3::uuid,$4::bigint))
 ORDER BY sort_date DESC,id DESC,user_id DESC LIMIT $5
 ), counts AS (
 SELECT m.user_id,m.trip_id,count(*) AS n FROM travel_trip_members m
 JOIN page p ON p.user_id=m.user_id AND p.id=m.trip_id WHERE m.accepted
 GROUP BY m.user_id,m.trip_id
 )
 SELECT p.id::text,p.title,p.destination,
 CASE WHEN isfinite(p.start_date) THEN p.start_date::text END,
 CASE WHEN isfinite(p.end_date) THEN p.end_date::text END,
 p.shared,COALESCE(p.current_trip AND isfinite(p.end_date) AND p.end_date>=(NOW() AT TIME ZONE 'UTC')::date,FALSE),
 COALESCE(p.looking_for_companion AND p.current_trip AND isfinite(p.end_date) AND p.end_date>=(NOW() AT TIME ZONE 'UTC')::date,FALSE),
 p.cover,p.user_id,p.username,p.display_name,p.is_owner,p.can_edit,1+COALESCE(c.n,0),
 CASE WHEN p.sort_date='-infinity'::date THEN 'undated'
 WHEN p.start_date>(NOW() AT TIME ZONE 'UTC')::date THEN 'upcoming'
 WHEN p.end_date<(NOW() AT TIME ZONE 'UTC')::date THEN 'past' ELSE 'current' END,
 p.sort_date::text
 FROM page p LEFT JOIN counts c ON c.user_id=p.user_id AND c.trip_id=p.id
 ORDER BY p.sort_date DESC,p.id DESC,p.user_id DESC`, claims.UserID, afterDate, afterID, afterOwner, limit+1)
	if err != nil {
		httpx.Error(w, 503, "travel trips unavailable")
		return
	}
	defer rows.Close()
	items := []myTravelTrip{}
	cursors := []myTripCursor{}
	for rows.Next() {
		var item myTravelTrip
		var cover []byte
		var date string
		if err = rows.Scan(&item.ID, &item.Title, &item.Destination, &item.StartDate, &item.EndDate, &item.Shared, &item.Current, &item.LookingForCompanion, &cover, &item.OwnerID, &item.OwnerUsername, &item.OwnerDisplayName, &item.IsOwner, &item.CanEdit, &item.MemberCount, &item.TimeGroup, &date); err != nil {
			httpx.Error(w, 503, "travel trips unavailable")
			return
		}
		item.Cover = s.tripCoverRead(item.OwnerID, cover)
		items = append(items, item)
		cursors = append(cursors, myTripCursor{date, item.ID, item.OwnerID})
	}
	if err = rows.Err(); err != nil {
		httpx.Error(w, 503, "travel trips unavailable")
		return
	}
	var next *string
	if len(items) > limit {
		items = items[:limit]
		v := cursors[limit-1].encode()
		next = &v
	}
	httpx.JSON(w, 200, map[string]any{"trips": items, "nextCursor": next})
}
