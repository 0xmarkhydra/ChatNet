package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/http"
	"net/url"
	"strings"
	"time"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/config"
	"chatnet/internal/httpx"
	"chatnet/internal/searchx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const hubBase = "/api/feed/community"
const hubUnblocked = `NOT EXISTS (SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=e.owner_id) OR (b.blocked_id=$2 AND b.blocker_id=e.owner_id))`
const hubEligibleTrip = `t.shared AND t.current_trip AND t.looking_for_companion
 AND t.end_date >= (now() AT TIME ZONE 'UTC')::date
 AND EXISTS (SELECT 1 FROM travel_passport_settings ps WHERE ps.user_id=t.user_id AND ps.visibility='details')`
const hubTripVisible = `(e.trip_id IS NULL OR EXISTS(SELECT 1 FROM travel_trips t
 WHERE t.user_id=e.owner_id AND t.id=e.trip_id AND t.start_date=e.start_date AND t.end_date=e.end_date AND ` + hubEligibleTrip + `))`
const hubPublished = `e.published AND ` + hubTripVisible
const hubAccess = `(e.owner_id=$2 OR (` + hubPublished + ` AND ` + hubUnblocked + `))`
const hubReplyUnblocked = `NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=a.user_id) OR (b.blocked_id=$2 AND b.blocker_id=a.user_id))`

func (s *server) mountTravelCommunity(mux *http.ServeMux) {
	for pattern, h := range s.travelCommunityRoutes() {
		mux.Handle(pattern, authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h))
	}
}
func (s *server) travelCommunityRoutes() map[string]http.HandlerFunc {
	return map[string]http.HandlerFunc{
		"GET " + hubBase + "/entries":                               s.hubList,
		"PUT " + hubBase + "/entries/{client}":                      s.hubCreate,
		"PATCH " + hubBase + "/entry/{id}":                          s.hubUpdate,
		"DELETE " + hubBase + "/entry/{id}":                         s.hubCancel,
		"GET " + hubBase + "/entry/{id}/answers":                    s.hubAnswers,
		"PUT " + hubBase + "/entry/{id}/answers/{client}":           s.hubAnswerWrite,
		"DELETE " + hubBase + "/entry/{id}/answer/{answer}":         s.hubAnswerDelete,
		"PUT " + hubBase + "/entry/{id}/answer/{answer}/helpful":    s.hubHelpful,
		"DELETE " + hubBase + "/entry/{id}/answer/{answer}/helpful": s.hubHelpful,
		"PUT " + hubBase + "/entry/{id}/join":                       s.hubJoin,
		"DELETE " + hubBase + "/entry/{id}/join":                    s.hubJoin,
		"GET " + hubBase + "/entry/{id}/members":                    s.hubMembers,
		"PUT " + hubBase + "/entry/{id}/members/{member}":           s.hubMemberWrite,
		"DELETE " + hubBase + "/entry/{id}/members/{member}":        s.hubMemberWrite,
		"GET " + hubBase + "/local-preference":                      s.hubLocalPreference,
		"PUT " + hubBase + "/local-preference":                      s.hubLocalPreference,
		"GET " + hubBase + "/locals":                                s.hubLocals,
		"GET " + hubBase + "/trips":                                 s.hubTrips,
	}
}
func hubDecode(w http.ResponseWriter, r *http.Request, v any) bool {
	d := json.NewDecoder(http.MaxBytesReader(w, r.Body, 16384))
	d.DisallowUnknownFields()
	if d.Decode(v) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid body")
		return false
	}
	return true
}
func hubError(w http.ResponseWriter, err error) {
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "content not found")
		return
	}
	httpx.Error(w, 503, "travel community unavailable")
}
func hubActor(r *http.Request) int64 { c, _ := authx.ClaimsFromContext(r.Context()); return c.UserID }
func hubCursor(w http.ResponseWriter, r *http.Request) (int64, bool) {
	v := r.URL.Query().Get("before")
	if v == "" {
		return 0, true
	}
	return feedID(w, v)
}

type hubInput struct {
	Kind      string `json:"kind"`
	Title     string `json:"title"`
	Body      string `json:"body"`
	PlaceID   string `json:"placeId"`
	TopicKey  string `json:"topicKey"`
	Start     string `json:"startDate"`
	End       string `json:"endDate"`
	Capacity  int    `json:"capacity"`
	Published bool   `json:"published"`
	TripID    string `json:"tripId,omitempty"`
}

func (v *hubInput) valid() bool {
	v.Title = strings.TrimSpace(v.Title)
	v.Body = strings.TrimSpace(v.Body)
	if v.Title == "" || v.Body == "" || !validTravelText(v.Title, 120) || !validTravelText(v.Body, 2000) || len(v.PlaceID) < 1 || len(v.PlaceID) > 48 || v.TopicKey == "" || utf8.RuneCountInString(v.TopicKey) > 100 {
		return false
	}
	if v.Kind == "question" {
		return v.Start == "" && v.End == "" && v.Capacity == 0 && v.TripID == ""
	}
	if v.Kind != "event" && v.Kind != "companion" {
		return false
	}
	if v.TripID != "" {
		if v.Kind != "companion" {
			return false
		}
		if _, err := uuid.Parse(v.TripID); err != nil {
			return false
		}
	}
	start, e1 := time.Parse("2006-01-02", v.Start)
	end, e2 := time.Parse("2006-01-02", v.End)
	today := time.Now().UTC().Truncate(24 * time.Hour)
	return e1 == nil && e2 == nil && !end.Before(start) && !end.Before(today) && end.Sub(start) <= 366*24*time.Hour && v.Capacity >= 1 && v.Capacity <= 30
}

type hubEntry struct {
	ID          int64  `json:"id"`
	Kind        string `json:"kind"`
	Title       string `json:"title"`
	Body        string `json:"body"`
	PlaceID     string `json:"placeId"`
	PlaceName   string `json:"placeName"`
	TopicKey    string `json:"topicKey"`
	Topic       string `json:"topic"`
	Start       string `json:"startDate"`
	End         string `json:"endDate"`
	Capacity    int    `json:"capacity"`
	Owner       bool   `json:"owner"`
	UserID      int64  `json:"userId"`
	Username    string `json:"username"`
	DisplayName string `json:"displayName"`
	AvatarURL   string `json:"avatarUrl,omitempty"`
	Published   bool   `json:"published"`
	Cancelled   bool   `json:"cancelled"`
	Joined      string `json:"joined"`
	Count       int    `json:"count"`
}

func (s *server) hubList(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	if !s.allowFeedWrite(w, r, "hub-read", 90, time.Minute) {
		return
	}
	q := r.URL.Query()
	kind := q.Get("kind")
	place := q.Get("place")
	topic := strings.TrimSpace(q.Get("topic"))
	search := strings.TrimSpace(q.Get("q"))
	mine := q.Get("mine") == "1"
	if (kind != "" && kind != "question" && kind != "event" && kind != "companion") || len(place) > 48 || utf8.RuneCountInString(topic) > 100 || utf8.RuneCountInString(search) > 100 {
		httpx.Error(w, 400, "invalid filter")
		return
	}
	before, ok := hubCursor(w, r)
	if !ok {
		return
	}
	start, end := q.Get("from"), q.Get("to")
	if start != "" {
		if _, err := time.Parse("2006-01-02", start); err != nil {
			httpx.Error(w, 400, "invalid date")
			return
		}
	}
	if end != "" {
		if _, err := time.Parse("2006-01-02", end); err != nil {
			httpx.Error(w, 400, "invalid date")
			return
		}
	}
	if start != "" && end != "" && start > end {
		httpx.Error(w, 400, "invalid date range")
		return
	}
	rows, err := s.db.Query(r.Context(), `
 SELECT e.id,e.kind,e.title,e.body,e.place_id,p.name,e.topic_key,t.name,COALESCE(e.start_date::text,''),COALESCE(e.end_date::text,''),e.capacity,
 e.owner_id=$2,e.owner_id,u.username,u.display_name,COALESCE(u.avatar_ref,'')<>'',e.published,e.cancelled,
 COALESCE((SELECT CASE WHEN m.accepted THEN 'accepted' ELSE 'pending' END FROM travel_hub_members m WHERE m.entry_id=e.id AND m.user_id=$2),''),
 CASE WHEN e.kind='question' THEN (SELECT count(*) FROM travel_hub_answers a WHERE a.entry_id=e.id AND `+hubReplyUnblocked+`)
 ELSE (SELECT count(*) FROM travel_hub_members m WHERE m.entry_id=e.id AND m.accepted AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))) END
 FROM travel_hub_entries e JOIN users u ON u.id=e.owner_id JOIN places p ON p.id=e.place_id JOIN topics t ON t.key=e.topic_key
 WHERE ($1::bigint=0 OR e.id<$1) AND `+hubAccess+`
 AND (CASE WHEN $3::boolean THEN e.owner_id=$2 OR EXISTS(SELECT 1 FROM travel_hub_members m WHERE m.entry_id=e.id AND m.user_id=$2)
 ELSE (`+hubPublished+` AND NOT e.cancelled AND (e.end_date IS NULL OR e.end_date>=CURRENT_DATE)) END)
 AND ($3::boolean OR e.owner_id=$2 OR $6<>'' OR NOT EXISTS (
  SELECT 1 FROM topic_preferences pref WHERE pref.user_id=$2 AND pref.topic_key=e.topic_key AND pref.preference='mute'))
 AND ($4='' OR e.kind=$4) AND ($5='' OR e.place_id=$5 OR p.province_code=(SELECT province_code FROM places WHERE id=$5 AND kind='province'))
 AND ($6='' OR e.topic_key=COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$6),$6))
 AND ($7='' OR strpos(`+searchx.FoldSQL("e.title||' '||e.body||' '||t.name||' '||p.name")+`,`+searchx.FoldSQL("$7")+`)>0)
 AND (NULLIF($8,'')::date IS NULL OR e.end_date>=NULLIF($8,'')::date) AND (NULLIF($9,'')::date IS NULL OR e.start_date<=NULLIF($9,'')::date)
 ORDER BY e.id DESC LIMIT 31`, before, hubActor(r), mine, kind, place, topic, search, start, end)
	if err != nil {
		hubError(w, err)
		return
	}
	defer rows.Close()
	items := []hubEntry{}
	for rows.Next() {
		var e hubEntry
		var avatar bool
		if err = rows.Scan(&e.ID, &e.Kind, &e.Title, &e.Body, &e.PlaceID, &e.PlaceName, &e.TopicKey, &e.Topic, &e.Start, &e.End, &e.Capacity, &e.Owner, &e.UserID, &e.Username, &e.DisplayName, &avatar, &e.Published, &e.Cancelled, &e.Joined, &e.Count); err != nil {
			hubError(w, err)
			return
		}
		if avatar {
			e.AvatarURL = strings.TrimRight(config.Env("MEDIA_PUBLIC_ORIGIN", "https://api-chat.codelocal.cloud"), "/") + "/api/users/" + url.PathEscape(e.Username) + "/avatar"
		}
		items = append(items, e)
	}
	if err = rows.Err(); err != nil {
		hubError(w, err)
		return
	}
	more := len(items) > 30
	if more {
		items = items[:30]
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "hasMore": more})
}
func (s *server) hubCreate(w http.ResponseWriter, r *http.Request) {
	var v hubInput
	id, err := uuid.Parse(r.PathValue("client"))
	if err != nil {
		httpx.Error(w, 400, "invalid draft")
		return
	}
	if !hubDecode(w, r, &v) {
		return
	}
	if !v.valid() {
		httpx.Error(w, 400, "invalid entry")
		return
	}
	if !s.allowFeedWrite(w, r, "hub-create", 15, time.Hour) {
		return
	}
	ctx := r.Context()
	uid := hubActor(r)
	tx, err := s.db.Begin(ctx)
	if err != nil {
		hubError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	if _, err = tx.Exec(ctx, "LOCK TABLE travel_hub_entries IN ROW EXCLUSIVE MODE"); err != nil {
		hubError(w, err)
		return
	}
	var key string
	err = tx.QueryRow(ctx, `SELECT c.key FROM topics c WHERE c.key=COALESCE((SELECT topic_key FROM topic_aliases WHERE alias_key=$1),$1) AND (c.curated OR EXISTS(SELECT 1 FROM post_topics t JOIN posts p ON p.id=t.post_id WHERE t.topic_key=c.key AND p.visibility='public' AND p.community_id IS NULL AND `+feedAccessSQL+`))`, v.TopicKey, uid).Scan(&key)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 400, "invalid topic")
		return
	}
	if err != nil {
		hubError(w, err)
		return
	}
	if _, ok := postPlace(w, r, tx, v.PlaceID, true); !ok {
		return
	}
	if v.TripID != "" {
		var valid bool
		err = tx.QueryRow(ctx, `SELECT `+hubEligibleTrip+` AND t.start_date=$3::date AND t.end_date=$4::date FROM travel_trips t WHERE t.user_id=$1 AND t.id=$2::uuid FOR SHARE`, uid, v.TripID, v.Start, v.End).Scan(&valid)
		if errors.Is(err, pgx.ErrNoRows) || err == nil && !valid {
			httpx.Error(w, 400, "trip must be shared and seeking companions")
			return
		}
		if err != nil {
			hubError(w, err)
			return
		}
	}
	var entry int64
	err = tx.QueryRow(ctx, `INSERT INTO travel_hub_entries(owner_id,client_id,kind,title,body,place_id,topic_key,start_date,end_date,capacity,published,trip_id)
 VALUES($1,$2,$3,$4,$5,$6,$7,NULLIF($8,'')::date,NULLIF($9,'')::date,$10,$11,NULLIF($12,'')::uuid)
 ON CONFLICT(owner_id,client_id) DO NOTHING RETURNING id`, uid, id.String(), v.Kind, v.Title, v.Body, v.PlaceID, key, v.Start, v.End, v.Capacity, v.Published, v.TripID).Scan(&entry)
	if errors.Is(err, pgx.ErrNoRows) {
		err = tx.QueryRow(ctx, `SELECT id FROM travel_hub_entries WHERE owner_id=$1 AND client_id=$2 AND kind=$3 AND title=$4 AND body=$5 AND place_id=$6 AND topic_key=$7
 AND start_date IS NOT DISTINCT FROM NULLIF($8,'')::date AND end_date IS NOT DISTINCT FROM NULLIF($9,'')::date AND capacity=$10 AND published=$11 AND trip_id IS NOT DISTINCT FROM NULLIF($12,'')::uuid AND NOT cancelled`, uid, id.String(), v.Kind, v.Title, v.Body, v.PlaceID, key, v.Start, v.End, v.Capacity, v.Published, v.TripID).Scan(&entry)
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 409, "draft conflict")
			return
		}
	}
	if err != nil {
		hubError(w, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		hubError(w, err)
		return
	}
	httpx.JSON(w, 200, map[string]any{"id": entry})
}
func (s *server) hubUpdate(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	var v struct {
		Published *bool `json:"published"`
	}
	if !hubDecode(w, r, &v) {
		return
	}
	if v.Published == nil {
		httpx.Error(w, 400, "invalid visibility")
		return
	}
	if !s.allowFeedWrite(w, r, "hub-edit", 30, time.Minute) {
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		hubError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	tag, err := tx.Exec(ctx, `UPDATE travel_hub_entries e SET published=$3 WHERE id=$1 AND owner_id=$2 AND NOT cancelled AND (NOT $3 OR ((e.end_date IS NULL OR e.end_date>=CURRENT_DATE) AND `+hubTripVisible+`))`, id, hubActor(r), *v.Published)
	if err != nil {
		hubError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		hubError(w, pgx.ErrNoRows)
		return
	}
	if !*v.Published {
		if _, err = tx.Exec(ctx, "DELETE FROM travel_hub_members WHERE entry_id=$1", id); err != nil {
			hubError(w, err)
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		hubError(w, err)
		return
	}
	w.WriteHeader(204)
}
func (s *server) hubCancel(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.allowFeedWrite(w, r, "hub-edit", 30, time.Minute) {
		return
	}
	tag, err := s.db.Exec(r.Context(), `UPDATE travel_hub_entries SET cancelled=true WHERE id=$1 AND owner_id=$2`, id, hubActor(r))
	if err != nil {
		hubError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		hubError(w, pgx.ErrNoRows)
		return
	}
	w.WriteHeader(204)
}
func (s *server) hubTrips(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	rows, err := s.db.Query(r.Context(), `SELECT id::text,title,start_date::text,end_date::text FROM travel_trips t WHERE t.user_id=$1 AND `+hubEligibleTrip+` ORDER BY start_date,id LIMIT 50`, hubActor(r))
	if err != nil {
		hubError(w, err)
		return
	}
	defer rows.Close()
	items := []map[string]string{}
	for rows.Next() {
		var id, title, start, end string
		if err = rows.Scan(&id, &title, &start, &end); err != nil {
			hubError(w, err)
			return
		}
		items = append(items, map[string]string{"id": id, "title": title, "startDate": start, "endDate": end})
	}
	if err = rows.Err(); err != nil {
		hubError(w, err)
		return
	}
	httpx.JSON(w, 200, items)
}
