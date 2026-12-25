package main

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type hubLocked struct {
	owner                      int64
	kind                       string
	cancelled, published, open bool
	capacity                   int
}

func lockHub(ctx context.Context, tx pgx.Tx, id, uid int64) (hubLocked, error) {
	var v hubLocked
	err := tx.QueryRow(ctx, `SELECT e.owner_id,e.kind,e.cancelled,(`+hubPublished+`),(e.end_date IS NULL OR e.end_date>=CURRENT_DATE),e.capacity FROM travel_hub_entries e WHERE e.id=$1 AND `+hubAccess+` FOR UPDATE OF e`, id, uid).Scan(&v.owner, &v.kind, &v.cancelled, &v.published, &v.open, &v.capacity)
	return v, err
}

type hubReply struct {
	ID       int64  `json:"id"`
	UserID   int64  `json:"userId"`
	Username string `json:"username"`
	Body     string `json:"body"`
	Mine     bool   `json:"mine"`
	Helpful  bool   `json:"helpful"`
}

func (s *server) hubAnswers(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	before, ok := hubCursor(w, r)
	if !ok {
		return
	}
	uid := hubActor(r)
	var allowed bool
	err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM travel_hub_entries e WHERE e.id=$1 AND e.kind='question' AND `+hubAccess+` AND (NOT e.cancelled OR e.owner_id=$2))`, id, uid).Scan(&allowed)
	if err != nil {
		hubError(w, err)
		return
	}
	if !allowed {
		hubError(w, pgx.ErrNoRows)
		return
	}
	rows, err := s.db.Query(r.Context(), `SELECT a.id,a.user_id,u.username,a.body,a.user_id=$2,a.helpful FROM travel_hub_answers a JOIN travel_hub_entries e ON e.id=a.entry_id JOIN users u ON u.id=a.user_id
 WHERE e.id=$1 AND e.kind='question' AND `+hubAccess+` AND (NOT e.cancelled OR e.owner_id=$2) AND `+hubReplyUnblocked+` AND ($3::bigint=0 OR a.id<$3) ORDER BY a.id DESC LIMIT 31`, id, uid, before)
	if err != nil {
		hubError(w, err)
		return
	}
	defer rows.Close()
	items := []hubReply{}
	for rows.Next() {
		var v hubReply
		if err = rows.Scan(&v.ID, &v.UserID, &v.Username, &v.Body, &v.Mine, &v.Helpful); err != nil {
			hubError(w, err)
			return
		}
		items = append(items, v)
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
func (s *server) hubAnswerWrite(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	client, err := uuid.Parse(r.PathValue("client"))
	if err != nil {
		httpx.Error(w, 400, "invalid draft")
		return
	}
	var v struct {
		Body string `json:"body"`
	}
	if !hubDecode(w, r, &v) {
		return
	}
	v.Body = strings.TrimSpace(v.Body)
	if v.Body == "" || !validTravelText(v.Body, 2000) {
		httpx.Error(w, 400, "invalid answer")
		return
	}
	if !s.allowFeedWrite(w, r, "hub-answer", 30, time.Hour) {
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
	entry, err := lockHub(ctx, tx, id, uid)
	if err != nil {
		hubError(w, err)
		return
	}
	if entry.kind != "question" || entry.cancelled || !entry.published {
		httpx.Error(w, 409, "question closed")
		return
	}
	var answer int64
	err = tx.QueryRow(ctx, `INSERT INTO travel_hub_answers(entry_id,user_id,client_id,body) VALUES($1,$2,$3,$4) ON CONFLICT(entry_id,user_id,client_id) DO NOTHING RETURNING id`, id, uid, client.String(), v.Body).Scan(&answer)
	if errors.Is(err, pgx.ErrNoRows) {
		err = tx.QueryRow(ctx, `SELECT id FROM travel_hub_answers WHERE entry_id=$1 AND user_id=$2 AND client_id=$3 AND body=$4`, id, uid, client.String(), v.Body).Scan(&answer)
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
	httpx.JSON(w, 200, map[string]any{"id": answer})
}
func (s *server) hubAnswerDelete(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	answer, ok := feedID(w, r.PathValue("answer"))
	if !ok {
		return
	}
	if !s.allowFeedWrite(w, r, "hub-answer-edit", 30, time.Minute) {
		return
	}
	_, err := s.db.Exec(r.Context(), `DELETE FROM travel_hub_answers WHERE entry_id=$1 AND user_id=$2 AND id=$3`, id, hubActor(r), answer)
	if err != nil {
		hubError(w, err)
		return
	}
	w.WriteHeader(204)
}
func (s *server) hubHelpful(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	answer, ok := feedID(w, r.PathValue("answer"))
	if !ok {
		return
	}
	if !s.allowFeedWrite(w, r, "hub-helpful", 30, time.Minute) {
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
	entry, err := lockHub(ctx, tx, id, uid)
	if err != nil {
		hubError(w, err)
		return
	}
	if entry.owner != uid || entry.kind != "question" || entry.cancelled {
		httpx.Error(w, 403, "question owner required")
		return
	}
	var found bool
	err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM travel_hub_answers a WHERE a.entry_id=$1 AND a.id=$3 AND a.user_id<>$2 AND `+hubReplyUnblocked+`)`, id, uid, answer).Scan(&found)
	if err != nil {
		hubError(w, err)
		return
	}
	if !found {
		hubError(w, pgx.ErrNoRows)
		return
	}
	if r.Method == "PUT" {
		_, err = tx.Exec(ctx, `UPDATE travel_hub_answers SET helpful=false WHERE entry_id=$1 AND helpful`, id)
	}
	if err == nil {
		_, err = tx.Exec(ctx, `UPDATE travel_hub_answers SET helpful=$3 WHERE entry_id=$1 AND id=$2`, id, answer, r.Method == "PUT")
	}
	if err != nil {
		hubError(w, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		hubError(w, err)
		return
	}
	w.WriteHeader(204)
}
func (s *server) hubJoin(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	if !s.allowFeedWrite(w, r, "hub-join", 30, time.Minute) {
		return
	}
	ctx := r.Context()
	uid := hubActor(r)
	if r.Method == "DELETE" {
		_, err := s.db.Exec(ctx, `DELETE FROM travel_hub_members WHERE entry_id=$1 AND user_id=$2`, id, uid)
		if err != nil {
			hubError(w, err)
			return
		}
		w.WriteHeader(204)
		return
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		hubError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	entry, err := lockHub(ctx, tx, id, uid)
	if err != nil {
		hubError(w, err)
		return
	}
	if entry.owner == uid || entry.kind == "question" || !entry.published || entry.cancelled || !entry.open {
		httpx.Error(w, 409, "activity unavailable")
		return
	}
	var existing bool
	err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM travel_hub_members WHERE entry_id=$1 AND user_id=$2)`, id, uid).Scan(&existing)
	if err != nil {
		hubError(w, err)
		return
	}
	if existing {
		w.WriteHeader(204)
		return
	}
	var count int
	err = tx.QueryRow(ctx, `SELECT count(*) FROM travel_hub_members WHERE entry_id=$1`, id).Scan(&count)
	if err != nil {
		hubError(w, err)
		return
	}
	if (entry.kind == "event" && count >= entry.capacity) || count >= 100 {
		httpx.Error(w, 409, "activity full")
		return
	}
	_, err = tx.Exec(ctx, `INSERT INTO travel_hub_members(entry_id,user_id,accepted) VALUES($1,$2,$3) ON CONFLICT DO NOTHING`, id, uid, entry.kind == "event")
	if err != nil {
		hubError(w, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		hubError(w, err)
		return
	}
	w.WriteHeader(204)
}

type hubMember struct {
	UserID   int64  `json:"userId"`
	Username string `json:"username"`
	Accepted bool   `json:"accepted"`
}

func (s *server) hubMembers(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "private, no-store")
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	uid := hubActor(r)
	// Roster identities are visible only to the organizer, never public attendees.
	var allowed bool
	err := s.db.QueryRow(r.Context(), `SELECT EXISTS(SELECT 1 FROM travel_hub_entries WHERE id=$1 AND owner_id=$2 AND kind IN ('event','companion'))`, id, uid).Scan(&allowed)
	if err != nil {
		hubError(w, err)
		return
	}
	if !allowed {
		httpx.Error(w, 403, "organizer required")
		return
	}
	rows, err := s.db.Query(r.Context(), `SELECT m.user_id,u.username,m.accepted FROM travel_hub_members m JOIN travel_hub_entries e ON e.id=m.entry_id JOIN users u ON u.id=m.user_id WHERE e.id=$1 AND e.owner_id=$2 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id)) ORDER BY m.created_at,m.user_id LIMIT 100`, id, uid)
	if err != nil {
		hubError(w, err)
		return
	}
	defer rows.Close()
	items := []hubMember{}
	for rows.Next() {
		var v hubMember
		if err = rows.Scan(&v.UserID, &v.Username, &v.Accepted); err != nil {
			hubError(w, err)
			return
		}
		items = append(items, v)
	}
	if err = rows.Err(); err != nil {
		hubError(w, err)
		return
	}
	httpx.JSON(w, 200, items)
}
func (s *server) hubMemberWrite(w http.ResponseWriter, r *http.Request) {
	id, ok := feedID(w, r.PathValue("id"))
	if !ok {
		return
	}
	member, ok := feedID(w, r.PathValue("member"))
	if !ok {
		return
	}
	if !s.allowFeedWrite(w, r, "hub-member", 60, time.Minute) {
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
	entry, err := lockHub(ctx, tx, id, uid)
	if err != nil {
		hubError(w, err)
		return
	}
	if entry.owner != uid || entry.kind == "question" {
		httpx.Error(w, 403, "organizer required")
		return
	}
	if r.Method == "DELETE" {
		_, err = tx.Exec(ctx, `DELETE FROM travel_hub_members WHERE entry_id=$1 AND user_id=$2`, id, member)
	} else {
		if entry.cancelled || !entry.open || !entry.published {
			httpx.Error(w, 409, "activity closed")
			return
		}
		var accepted bool
		err = tx.QueryRow(ctx, `SELECT m.accepted FROM travel_hub_members m WHERE m.entry_id=$1 AND m.user_id=$2 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$3 AND b.blocked_id=m.user_id) OR (b.blocked_id=$3 AND b.blocker_id=m.user_id))`, id, member, uid).Scan(&accepted)
		if err != nil {
			hubError(w, err)
			return
		}
		if accepted {
			w.WriteHeader(204)
			return
		}
		var count int
		err = tx.QueryRow(ctx, `SELECT count(*) FROM travel_hub_members WHERE entry_id=$1 AND accepted`, id).Scan(&count)
		if err != nil {
			hubError(w, err)
			return
		}
		if count >= entry.capacity {
			httpx.Error(w, 409, "activity full")
			return
		}
		_, err = tx.Exec(ctx, `UPDATE travel_hub_members SET accepted=true WHERE entry_id=$1 AND user_id=$2`, id, member)
	}
	if err != nil {
		hubError(w, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		hubError(w, err)
		return
	}
	w.WriteHeader(204)
}
