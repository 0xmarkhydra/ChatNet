package main

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const (
	maxTripMembers       = 50
	maxTravelCompanions  = 20
	maxTravelJoinRequest = 20
)

type travelJoinRequest struct {
	TripID       string `json:"tripId"`
	TripTitle    string `json:"tripTitle"`
	Username     string `json:"username"`
	DisplayName  string `json:"displayName"`
	MutualFriend string `json:"mutualFriend,omitempty"`
	Status       string `json:"status"`
}
type travelPollOption struct {
	ID    string `json:"id"`
	Place string `json:"place"`
	Votes *int   `json:"votes"`
}
type travelPoll struct {
	EndsAt  time.Time          `json:"endsAt"`
	Open    bool               `json:"open"`
	Options []travelPollOption `json:"options"`
	MyVote  *string            `json:"myVote"`
	Draft   *string            `json:"draft"`
}
type travelFriendTrips struct {
	Username string `json:"username"`
	Trips    int    `json:"trips"`
	At       string `json:"at,omitempty"`
}
type travelSocial struct {
	JoinRequests []travelJoinRequest `json:"joinRequests"`
	Join         string              `json:"join"`
	Poll         *travelPoll         `json:"poll"`
	Companions   []travelFriendTrips `json:"companions"`
}

const travelToday = `(NOW() AT TIME ZONE 'UTC')::date`

// Both queries bind the viewer as $2 and the other person as u.
const travelIsFriend = `EXISTS(SELECT 1 FROM friend_connections f WHERE f.user_low=LEAST(u.id,$2) AND f.user_high=GREATEST(u.id,$2) AND f.status='accepted')`

// A trip accepts requests only while a visitor can see it as current on the passport.
const travelJoinable = `t.shared AND t.current_trip AND t.looking_for_companion AND ` + travelToday + ` BETWEEN t.start_date AND t.end_date
 AND EXISTS(SELECT 1 FROM travel_passport_settings ps WHERE ps.user_id=t.user_id AND ps.visibility='details')`

// Polls are for accepted friends of an owner whose passport is not private.
const travelPollVisible = travelIsFriend + ` AND ` + travelNotBlocked + ` AND NOT EXISTS(SELECT 1 FROM travel_passport_settings ps WHERE ps.user_id=u.id AND ps.visibility='private')`

func (s *server) travelSocialRead(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-social", 60, time.Minute) {
		return
	}
	s.respondTravelSocial(w, r, claims.UserID)
}

// Writes answer with the same document as reads, so clients never merge partial state.
func (s *server) respondTravelSocial(w http.ResponseWriter, r *http.Request, viewer int64) {
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	out := travelSocial{JoinRequests: []travelJoinRequest{}, Join: "none", Companions: []travelFriendTrips{}}
	username := strings.ToLower(strings.TrimSpace(r.PathValue("username")))
	if username == "" {
		if out.JoinRequests, err = travelJoinRequests(ctx, tx, viewer); err == nil {
			out.Companions, err = travelFriendTripList(ctx, tx, viewer, travelFriendNames(r))
		}
		if err == nil {
			out.Poll, err = readTravelPoll(ctx, tx, viewer, viewer)
		}
	} else {
		var owner int64
		var pollVisible bool
		err = tx.QueryRow(ctx, `SELECT u.id,`+travelPollVisible+` FROM users u WHERE u.username=$1 AND `+travelNotBlocked, username, viewer).Scan(&owner, &pollVisible)
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "profile not found")
			return
		}
		if err == nil && owner != viewer {
			err = tx.QueryRow(ctx, `SELECT CASE
 WHEN EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=t.user_id AND m.trip_id=t.id AND m.member_id=$2 AND m.accepted) THEN 'accepted'
 WHEN EXISTS(SELECT 1 FROM travel_trip_join_requests j WHERE j.user_id=t.user_id AND j.trip_id=t.id AND j.requester_id=$2 AND j.status<>'accepted' AND j.withdrawn_at IS NULL) THEN 'sent'
 ELSE 'none' END FROM travel_trips t WHERE t.user_id=$1 AND `+travelJoinable, owner, viewer).Scan(&out.Join)
			if errors.Is(err, pgx.ErrNoRows) {
				err = nil
			}
		}
		if err == nil && pollVisible {
			out.Poll, err = readTravelPoll(ctx, tx, owner, viewer)
		}
	}
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	httpx.JSON(w, 200, out)
}

func travelFriendNames(r *http.Request) []string {
	names := []string{}
	for _, name := range strings.Split(r.URL.Query().Get("friends"), ",") {
		name = strings.ToLower(strings.TrimSpace(name))
		if validTravelText(name, 64) && len(names) < maxTravelCompanions {
			names = append(names, name)
		}
	}
	return names
}

// Answered requests stay for an hour so the owner can undo; "later" comes back after a day.
func travelJoinRequests(ctx context.Context, tx pgx.Tx, owner int64) ([]travelJoinRequest, error) {
	rows, err := tx.Query(ctx, `SELECT trip_id::text,title,username,name,mutual,status FROM (
 SELECT j.trip_id,t.title,u.username,COALESCE(NULLIF(u.display_name,''),u.username) AS name,j.created_at,j.answered_at,
 CASE WHEN j.status='later' AND j.answered_at<NOW()-interval '1 day' THEN 'pending' ELSE j.status END AS status,
 COALESCE((SELECT COALESCE(NULLIF(x.display_name,''),x.username) FROM friend_connections a
  JOIN users x ON x.id=CASE WHEN a.user_low=$2 THEN a.user_high ELSE a.user_low END
  JOIN friend_connections b ON b.user_low=LEAST(x.id,u.id) AND b.user_high=GREATEST(x.id,u.id) AND b.status='accepted'
  WHERE (a.user_low=$2 OR a.user_high=$2) AND a.status='accepted' ORDER BY x.id LIMIT 1),'') AS mutual
 FROM travel_trip_join_requests j JOIN travel_trips t ON t.user_id=j.user_id AND t.id=j.trip_id JOIN users u ON u.id=j.requester_id
 WHERE j.user_id=$2 AND t.end_date>=`+travelToday+` AND `+travelNotBlocked+`
 AND j.withdrawn_at IS NULL
 AND (j.status='pending' OR j.answered_at>NOW()-interval '1 hour' OR (j.status='later' AND j.answered_at<NOW()-interval '1 day'))
 AND (j.status='accepted')=EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=j.user_id AND m.trip_id=j.trip_id AND m.member_id=j.requester_id AND m.accepted)
 ) q ORDER BY (status='pending') DESC,CASE WHEN status='pending' THEN created_at END,answered_at DESC,username LIMIT $1`, maxTravelJoinRequest, owner)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	items := []travelJoinRequest{}
	for rows.Next() {
		var i travelJoinRequest
		if err = rows.Scan(&i.TripID, &i.TripTitle, &i.Username, &i.DisplayName, &i.MutualFriend, &i.Status); err != nil {
			return nil, err
		}
		items = append(items, i)
	}
	return items, rows.Err()
}

// Counts started trips both people belong to. A friend's place follows their own passport privacy.
func travelFriendTripList(ctx context.Context, tx pgx.Tx, viewer int64, names []string) ([]travelFriendTrips, error) {
	items := []travelFriendTrips{}
	if len(names) == 0 {
		return items, nil
	}
	rows, err := tx.Query(ctx, `WITH mine AS (
 SELECT user_id,id AS trip_id FROM travel_trips WHERE user_id=$2 AND start_date<=`+travelToday+`
 UNION SELECT m.user_id,m.trip_id FROM travel_trip_members m JOIN travel_trips t ON t.user_id=m.user_id AND t.id=m.trip_id
 WHERE m.member_id=$2 AND m.accepted AND t.start_date<=`+travelToday+`)
 SELECT u.username,(SELECT count(*) FROM mine WHERE mine.user_id=u.id OR EXISTS(SELECT 1 FROM travel_trip_members m
  WHERE m.user_id=mine.user_id AND m.trip_id=mine.trip_id AND m.member_id=u.id AND m.accepted)),
 COALESCE((SELECT t.destination FROM travel_trips t JOIN travel_passport_settings ps ON ps.user_id=t.user_id AND ps.visibility='details'
  WHERE t.user_id=u.id AND t.shared AND t.current_trip AND `+travelToday+` BETWEEN t.start_date AND t.end_date),'')
 FROM users u WHERE u.username=ANY($1) AND `+travelIsFriend+` AND `+travelNotBlocked+` ORDER BY u.username`, names, viewer)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var i travelFriendTrips
		if err = rows.Scan(&i.Username, &i.Trips, &i.At); err != nil {
			return nil, err
		}
		items = append(items, i)
	}
	return items, rows.Err()
}

// Vote counts stay hidden from a friend until they vote or the poll closes.
func readTravelPoll(ctx context.Context, tx pgx.Tx, owner, viewer int64) (*travelPoll, error) {
	var p travelPoll
	err := tx.QueryRow(ctx, `SELECT p.ends_at,p.ends_at>NOW() AND p.decided_option IS NULL,CASE WHEN p.user_id=$2 THEN p.decided_option::text END,
 (SELECT v.option_id::text FROM travel_next_poll_votes v WHERE v.user_id=p.user_id AND v.voter_id=$2)
 FROM travel_next_polls p WHERE p.user_id=$1`, owner, viewer).Scan(&p.EndsAt, &p.Open, &p.Draft, &p.MyVote)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	reveal := owner == viewer || p.MyVote != nil || !p.Open
	rows, err := tx.Query(ctx, `SELECT o.id::text,o.place,CASE WHEN $2 THEN (SELECT count(*) FROM travel_next_poll_votes v WHERE v.user_id=o.user_id AND v.option_id=o.id) END
 FROM travel_next_poll_options o WHERE o.user_id=$1 ORDER BY o.position`, owner, reveal)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	p.Options = []travelPollOption{}
	for rows.Next() {
		var o travelPollOption
		if err = rows.Scan(&o.ID, &o.Place, &o.Votes); err != nil {
			return nil, err
		}
		p.Options = append(p.Options, o)
	}
	return &p, rows.Err()
}

func (s *server) travelJoinWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	var body struct {
		TripID string `json:"tripId"`
		Sent   bool   `json:"sent"`
	}
	if !travelDecode(w, r, &body) {
		return
	}
	trip, ok := travelResourceID(w, body.TripID)
	if !ok || !s.allowFeedWrite(w, r, "travel-join", 20, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	username := strings.ToLower(strings.TrimSpace(r.PathValue("username")))
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	var owner int64
	if body.Sent {
		// Answers take this trip FOR UPDATE, so the membership check below cannot race with one.
		err = tx.QueryRow(ctx, `SELECT t.user_id FROM travel_trips t JOIN users u ON u.id=t.user_id
 WHERE u.username=$1 AND u.id<>$2 AND t.id=$3 AND `+travelJoinable+` AND `+travelNotBlocked+` FOR SHARE OF t`, username, claims.UserID, trip).Scan(&owner)
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 409, "trip is not open for companions")
			return
		}
		if err == nil {
			// An accepted requester who left the trip asks anew; any other earlier answer is kept.
			_, err = tx.Exec(ctx, `INSERT INTO travel_trip_join_requests AS j(user_id,trip_id,requester_id) SELECT $1,$2,$3
 WHERE NOT EXISTS(SELECT 1 FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2 AND member_id=$3 AND accepted)
 ON CONFLICT(user_id,trip_id,requester_id) DO UPDATE SET withdrawn_at=NULL,
 created_at=CASE WHEN j.status='accepted' THEN NOW() ELSE j.created_at END,
 answered_at=CASE WHEN j.status='accepted' THEN NULL ELSE j.answered_at END,
 status=CASE WHEN j.status='accepted' THEN 'pending' ELSE j.status END`, owner, trip, claims.UserID)
		}
	} else {
		err = tx.QueryRow(ctx, `UPDATE travel_trip_join_requests j SET withdrawn_at=NOW() FROM users u
 WHERE j.user_id=u.id AND u.username=$1 AND j.requester_id=$2 AND j.trip_id=$3 AND j.status<>'accepted' AND j.withdrawn_at IS NULL RETURNING j.user_id`, username, claims.UserID, trip).Scan(&owner)
		if errors.Is(err, pgx.ErrNoRows) {
			err = nil
		}
	}
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, owner, claims.UserID)
	s.respondTravelSocial(w, r, claims.UserID)
}

func (s *server) travelJoinAnswer(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	trip, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var body struct {
		Status string `json:"status"`
	}
	if !travelDecode(w, r, &body) {
		return
	}
	if body.Status != "pending" && body.Status != "accepted" && body.Status != "later" {
		httpx.Error(w, 400, "invalid status")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-member-write", 20, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	// Same trip lock as invitations, so the member limit cannot be exceeded.
	var locked int
	if err = tx.QueryRow(ctx, `SELECT 1 FROM travel_trips WHERE user_id=$1 AND id=$2 FOR UPDATE`, claims.UserID, trip).Scan(&locked); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "trip not found")
		} else {
			travelWriteError(w, err)
		}
		return
	}
	var requester int64
	var before string
	var prior *bool
	err = tx.QueryRow(ctx, `SELECT j.requester_id,j.status,j.prior_accepted FROM travel_trip_join_requests j JOIN users u ON u.id=j.requester_id
 WHERE u.username=$1 AND j.user_id=$2 AND j.trip_id=$3 AND j.withdrawn_at IS NULL
 AND (j.status<>'accepted' OR j.answered_at>NOW()-interval '1 hour') AND `+travelNotBlocked+` FOR UPDATE OF j`, strings.ToLower(strings.TrimSpace(r.PathValue("username"))), claims.UserID, trip).Scan(&requester, &before, &prior)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "join request not found")
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if body.Status == before {
		s.respondTravelSocial(w, r, claims.UserID)
		return
	}
	if body.Status == "accepted" {
		err = tx.QueryRow(ctx, `SELECT accepted FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2 AND member_id=$3`, claims.UserID, trip, requester).Scan(&prior)
		if errors.Is(err, pgx.ErrNoRows) {
			prior, err = nil, nil
		}
		if err != nil {
			travelWriteError(w, err)
			return
		}
		tag, err := tx.Exec(ctx, `INSERT INTO travel_trip_members(user_id,trip_id,member_id,accepted) SELECT $1,$2,$3,true
 WHERE $4 OR (SELECT count(*) FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2)<$5
 ON CONFLICT(user_id,trip_id,member_id) DO UPDATE SET accepted=true`, claims.UserID, trip, requester, prior != nil, maxTripMembers)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if tag.RowsAffected() == 0 {
			httpx.Error(w, 409, "trip member limit reached")
			return
		}
	} else if before == "accepted" {
		if prior == nil {
			_, err = tx.Exec(ctx, `DELETE FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2 AND member_id=$3 AND accepted`, claims.UserID, trip, requester)
		} else {
			_, err = tx.Exec(ctx, `UPDATE travel_trip_members SET accepted=$4 WHERE user_id=$1 AND trip_id=$2 AND member_id=$3`, claims.UserID, trip, requester, *prior)
		}
		if err != nil {
			travelWriteError(w, err)
			return
		}
		prior = nil
	}
	if _, err = tx.Exec(ctx, `UPDATE travel_trip_join_requests SET status=$4,prior_accepted=$5,answered_at=CASE WHEN $4='pending' THEN NULL ELSE NOW() END
 WHERE user_id=$1 AND trip_id=$2 AND requester_id=$3`, claims.UserID, trip, requester, body.Status, prior); err != nil {
		travelWriteError(w, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	recipients := []int64{claims.UserID}
	// Any event for the requester would reveal a deferred answer, so only membership changes are sent.
	if body.Status == "accepted" || before == "accepted" {
		recipients = append(recipients, requester)
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, recipients...)
	s.respondTravelSocial(w, r, claims.UserID)
}

func (s *server) travelPollWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	var body struct {
		Places []string `json:"places"`
		Days   int      `json:"days"`
	}
	if r.Method != http.MethodDelete {
		if !travelDecode(w, r, &body) {
			return
		}
		seen := map[string]bool{}
		for i, place := range body.Places {
			place = strings.TrimSpace(place)
			key := strings.ToLower(place)
			if !validTravelText(place, 80) || seen[key] {
				httpx.Error(w, 400, "invalid poll places")
				return
			}
			seen[key] = true
			body.Places[i] = place
		}
		if len(body.Places) < 2 || len(body.Places) > 4 || body.Days < 1 || body.Days > 14 {
			httpx.Error(w, 400, "invalid poll")
			return
		}
	}
	if !s.allowFeedWrite(w, r, "travel-poll", 20, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	// An open poll is never replaced silently: the insert below then fails with 409.
	if _, err = tx.Exec(ctx, `DELETE FROM travel_next_polls WHERE user_id=$1 AND ($2 OR ends_at<=NOW() OR decided_option IS NOT NULL)`, claims.UserID, r.Method == http.MethodDelete); err != nil {
		travelWriteError(w, err)
		return
	}
	if r.Method != http.MethodDelete {
		if _, err = tx.Exec(ctx, `INSERT INTO travel_next_polls(user_id,ends_at) VALUES($1,NOW()+make_interval(days=>$2))`, claims.UserID, body.Days); err != nil {
			travelWriteError(w, err)
			return
		}
		for i, place := range body.Places {
			if _, err = tx.Exec(ctx, `INSERT INTO travel_next_poll_options(user_id,id,position,place) VALUES($1,$2,$3,$4)`, claims.UserID, uuid.NewString(), i, place); err != nil {
				travelWriteError(w, err)
				return
			}
		}
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, claims.UserID)
	s.respondTravelSocial(w, r, claims.UserID)
}

// The option is required; null clears the choice.
func travelPollChoice(w http.ResponseWriter, r *http.Request) (*string, bool) {
	var body struct {
		Option json.RawMessage `json:"option"`
	}
	if !travelDecode(w, r, &body) {
		return nil, false
	}
	var option *string
	if len(body.Option) == 0 || json.Unmarshal(body.Option, &option) != nil {
		httpx.Error(w, 400, "invalid option")
		return nil, false
	}
	if option == nil {
		return nil, true
	}
	id, ok := travelResourceID(w, *option)
	return &id, ok
}

// Choosing a draft closes the poll; clearing it reopens voting until the end time.
func (s *server) travelPollDecide(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	option, ok := travelPollChoice(w, r)
	if !ok || !s.allowFeedWrite(w, r, "travel-poll", 20, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tag, err := s.db.Exec(ctx, `UPDATE travel_next_polls p SET decided_option=$2::uuid WHERE p.user_id=$1
 AND ($2::uuid IS NULL OR EXISTS(SELECT 1 FROM travel_next_poll_options o WHERE o.user_id=p.user_id AND o.id=$2::uuid))`, claims.UserID, option)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 404, "poll option not found")
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, claims.UserID)
	s.respondTravelSocial(w, r, claims.UserID)
}

func (s *server) travelPollVote(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	claims, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	option, ok := travelPollChoice(w, r)
	if !ok || !s.allowFeedWrite(w, r, "travel-poll-vote", 30, time.Minute) {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	// The share lock keeps the poll open until this vote commits.
	var owner int64
	var open bool
	err = tx.QueryRow(ctx, `SELECT p.user_id,p.ends_at>NOW() AND p.decided_option IS NULL FROM travel_next_polls p JOIN users u ON u.id=p.user_id
 WHERE u.username=$1 AND `+travelPollVisible+` FOR SHARE OF p`, strings.ToLower(strings.TrimSpace(r.PathValue("username"))), claims.UserID).Scan(&owner, &open)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "poll not found")
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if !open {
		httpx.Error(w, 409, "poll closed")
		return
	}
	if option == nil {
		_, err = tx.Exec(ctx, `DELETE FROM travel_next_poll_votes WHERE user_id=$1 AND voter_id=$2`, owner, claims.UserID)
	} else {
		_, err = tx.Exec(ctx, `INSERT INTO travel_next_poll_votes(user_id,voter_id,option_id) VALUES($1,$2,$3) ON CONFLICT(user_id,voter_id) DO UPDATE SET option_id=EXCLUDED.option_id`, owner, claims.UserID, *option)
	}
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, owner)
	s.respondTravelSocial(w, r, claims.UserID)
}
