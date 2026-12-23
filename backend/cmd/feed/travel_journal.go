package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"context"
	"encoding/json"
	"errors"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"net/http"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"
)

const maxJournalPhotos = 4

func (s *server) journalPhotoLimit() int {
	if s.storage == nil || !s.storage.Configured() {
		return 0
	}
	return maxJournalPhotos
}

type travelNote struct {
	Photos      []mediax.Attachment `json:"photos"`
	ID          string              `json:"id"`
	Day         string              `json:"day"`
	Note        string              `json:"note"`
	Shared      bool                `json:"shared"`
	UpdatedAt   string              `json:"updatedAt,omitempty"`
	Title       *string             `json:"title"`
	TripID      *string             `json:"tripId"`
	TripOwnerID *int64              `json:"tripOwnerId"`
}

func (s *server) travelNotes(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-notes", 60, time.Minute) {
		return
	}
	after, ok := travelPageCursor(w, r)
	if !ok {
		return
	}
	var tripID *string
	var tripOwnerID *int64
	query := r.URL.Query()
	if query.Has("tripId") {
		id, valid := travelResourceID(w, query.Get("tripId"))
		if !valid {
			return
		}
		tripID = &id
	}
	if query.Has("tripOwnerId") {
		id, err := strconv.ParseInt(query.Get("tripOwnerId"), 10, 64)
		if err != nil || id <= 0 || tripID == nil {
			httpx.Error(w, 400, "invalid trip owner")
			return
		}
		tripOwnerID = &id
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT n.user_id,n.id::text,n.day::text,n.note,n.shared,n.updated_at,n.photos,n.title,n.trip_id::text,n.trip_owner_id
 FROM travel_journal_notes n JOIN users u ON u.id=n.user_id
 WHERE u.username=$1 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))
 AND (n.user_id=$2 OR (n.shared AND (n.trip_id IS NULL OR (
  (n.user_id=n.trip_owner_id OR EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=n.trip_owner_id AND m.trip_id=n.trip_id AND m.member_id=n.user_id AND m.accepted))
  AND ($2=n.trip_owner_id OR EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=n.trip_owner_id AND m.trip_id=n.trip_id AND m.member_id=$2 AND m.accepted))
  AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=n.trip_owner_id AND b.blocked_id IN ($2,n.user_id)) OR (b.blocked_id=n.trip_owner_id AND b.blocker_id IN ($2,n.user_id)))
 ))))
 AND ($4::uuid IS NULL OR (n.trip_id=$4 AND n.trip_owner_id=COALESCE($5::bigint,u.id)))
 AND ($3::uuid IS NULL OR n.id>$3) ORDER BY n.id LIMIT 51`, strings.ToLower(r.PathValue("username")), c.UserID, after, tripID, tripOwnerID)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	notes := []travelNote{}
	for rows.Next() {
		var owner int64
		var n travelNote
		var updatedAt time.Time
		if err = rows.Scan(&owner, &n.ID, &n.Day, &n.Note, &n.Shared, &updatedAt, &n.Photos, &n.Title, &n.TripID, &n.TripOwnerID); err != nil {
			travelWriteError(w, err)
			return
		}
		n.UpdatedAt = updatedAt.UTC().Format(time.RFC3339Nano)
		for i := range n.Photos {
			photo := &n.Photos[i]
			if s.storage == nil || !s.storage.Owns(photo.StorageRef, "feed", owner) || photo.Kind != "image" {
				httpx.Error(w, 503, "journal photo unavailable")
				return
			}
			photo.URL = ""
			mediax.SignAttachment(s.storage, photo)
			if photo.URL == "" {
				httpx.Error(w, 503, "journal photo unavailable")
				return
			}
		}
		notes = append(notes, n)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	var next *string
	if len(notes) > 50 {
		notes = notes[:50]
		next = &notes[49].ID
	}
	httpx.JSON(w, 200, map[string]any{"notes": notes, "nextCursor": next, "photoLimit": s.journalPhotoLimit()})
}
func (s *server) travelNoteWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-note-write", 30, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 20*time.Second)
	defer cancel()
	version := r.URL.Query().Get("version")
	var expected *time.Time
	if version != "" && version != "new" {
		at, err := time.Parse(time.RFC3339Nano, version)
		if err != nil {
			httpx.Error(w, 400, "invalid note version")
			return
		}
		expected = &at
	}
	if r.Method == "DELETE" {
		if version == "new" {
			httpx.Error(w, 400, "invalid note version")
			return
		}
		tag, err := s.db.Exec(ctx, "DELETE FROM travel_journal_notes WHERE user_id=$1 AND id=$2 AND ($3::timestamptz IS NULL OR updated_at=$3)", c.UserID, id, expected)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if tag.RowsAffected() == 0 && expected != nil {
			var exists bool
			if err := s.db.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM travel_journal_notes WHERE user_id=$1 AND id=$2)", c.UserID, id).Scan(&exists); err != nil {
				travelWriteError(w, err)
				return
			}
			if exists {
				httpx.Error(w, 409, "travel note version conflict")
				return
			}
		}
		if tag.RowsAffected() > 0 {
			s.publishTravelUpdate(r.Context(), travelScopeJournal, c.UserID)
		}
		w.WriteHeader(204)
		return
	}
	var n struct {
		ID          string                   `json:"id"`
		Day         string                   `json:"day"`
		Note        string                   `json:"note"`
		Shared      bool                     `json:"shared"`
		Photos      []mediax.AttachmentInput `json:"photos"`
		Title       json.RawMessage          `json:"title"`
		TripID      json.RawMessage          `json:"tripId"`
		TripOwnerID *int64                   `json:"tripOwnerId"`
	}
	if !travelDecodeLimit(w, r, &n, 32768) {
		return
	}
	n.Note = strings.TrimSpace(n.Note)
	d, err := time.Parse("2006-01-02", n.Day)
	if err != nil || d.Year() < 1900 || d.Year() > 2100 || (n.ID != "" && n.ID != id) || n.Note == "" || !utf8.ValidString(n.Note) || utf8.RuneCountInString(n.Note) > 2000 || strings.IndexByte(n.Note, 0) >= 0 {
		httpx.Error(w, 400, "invalid note")
		return
	}
	var title, linkID *string
	var linkOwner *int64
	if n.Title != nil {
		if json.Unmarshal(n.Title, &title) != nil {
			httpx.Error(w, 400, "invalid journal title")
			return
		}
		if title != nil {
			x := strings.TrimSpace(*title)
			if x == "" {
				title = nil
			} else {
				if !utf8.ValidString(x) || utf8.RuneCountInString(x) > 160 || strings.IndexByte(x, 0) >= 0 {
					httpx.Error(w, 400, "invalid journal title")
					return
				}
				title = &x
			}
		}
	}
	if n.TripID != nil {
		if json.Unmarshal(n.TripID, &linkID) != nil {
			httpx.Error(w, 400, "invalid journal trip")
			return
		}
		if linkID != nil {
			id, valid := travelResourceID(w, *linkID)
			if !valid {
				return
			}
			linkID = &id
			owner := c.UserID
			if n.TripOwnerID != nil {
				owner = *n.TripOwnerID
			}
			if owner <= 0 {
				httpx.Error(w, 400, "invalid trip owner")
				return
			}
			linkOwner = &owner
		}
	}
	if n.TripOwnerID != nil && linkID == nil {
		httpx.Error(w, 400, "trip owner requires trip id")
		return
	}
	// Omission preserves existing photos for older clients. An explicit [] removes them.
	var photos any
	if len(n.Photos) > 0 && s.journalPhotoLimit() == 0 {
		httpx.Error(w, 503, "media storage unavailable")
		return
	}
	if n.Photos != nil {
		verified, err := mediax.ValidateAttachments(ctx, s.storage, "feed", c.UserID, n.Photos, maxJournalPhotos)
		if err != nil {
			httpx.Error(w, 400, "invalid journal photos")
			return
		}
		for i := range verified {
			if verified[i].Kind != "image" {
				httpx.Error(w, 400, "only journal images allowed")
				return
			}
			verified[i].URL = ""
		}
		photos = verified
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	if linkID != nil {
		var owner int64
		err = tx.QueryRow(ctx, `SELECT t.user_id FROM travel_trips t WHERE t.user_id=$1 AND t.id=$2::uuid
		AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$1 AND b.blocked_id=$3) OR (b.blocked_id=$1 AND b.blocker_id=$3)) FOR SHARE OF t`, *linkOwner, *linkID, c.UserID).Scan(&owner)
		if err == nil && owner != c.UserID {
			var member int64
			err = tx.QueryRow(ctx, `SELECT member_id FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3 AND accepted FOR SHARE`, owner, *linkID, c.UserID).Scan(&member)
		}
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "trip not found")
			return
		}
		if err != nil {
			travelWriteError(w, err)
			return
		}
	}
	var tag pgconn.CommandTag
	if expected != nil {
		tag, err = tx.Exec(ctx, `UPDATE travel_journal_notes SET day=$3,note=$4,shared=$5,photos=COALESCE($7::jsonb,photos),
 trip_owner_id=CASE WHEN $8 THEN $9::bigint ELSE trip_owner_id END,trip_id=CASE WHEN $8 THEN $10::uuid ELSE trip_id END,title=CASE WHEN $11 THEN $12::text ELSE title END,
 updated_at=CASE WHEN ROW(day,note,shared,photos,trip_owner_id,trip_id,title) IS NOT DISTINCT FROM ROW($3::date,$4::text,$5::boolean,COALESCE($7::jsonb,photos),CASE WHEN $8 THEN $9::bigint ELSE trip_owner_id END,CASE WHEN $8 THEN $10::uuid ELSE trip_id END,CASE WHEN $11 THEN $12::text ELSE title END) THEN updated_at ELSE GREATEST(updated_at+interval '1 microsecond',clock_timestamp()) END
 WHERE user_id=$1 AND id=$2 AND updated_at=$6 AND ($7::jsonb IS NOT NULL OR shared OR NOT $5 OR photos='[]'::jsonb)`, c.UserID, id, n.Day, n.Note, n.Shared, expected, photos, n.TripID != nil, linkOwner, linkID, n.Title != nil, title)
	} else if version == "new" {
		tag, err = tx.Exec(ctx, `INSERT INTO travel_journal_notes(user_id,id,day,note,shared,photos,trip_owner_id,trip_id,title) VALUES($1,$2,$3,$4,$5,COALESCE($6::jsonb,'[]'::jsonb),$7,$8,$9)
 ON CONFLICT(user_id,id) DO NOTHING`, c.UserID, id, n.Day, n.Note, n.Shared, photos, linkOwner, linkID, title)
	} else {
		// Existing clients may omit the version and the new fields.
		tag, err = tx.Exec(ctx, `INSERT INTO travel_journal_notes(user_id,id,day,note,shared,photos,trip_owner_id,trip_id,title) VALUES($1,$2,$3,$4,$5,COALESCE($6::jsonb,'[]'::jsonb),$7,$8,$9)
 ON CONFLICT(user_id,id) DO UPDATE SET day=EXCLUDED.day,note=EXCLUDED.note,shared=EXCLUDED.shared,photos=COALESCE($6::jsonb,travel_journal_notes.photos),
 trip_owner_id=CASE WHEN $10 THEN EXCLUDED.trip_owner_id ELSE travel_journal_notes.trip_owner_id END,
 trip_id=CASE WHEN $10 THEN EXCLUDED.trip_id ELSE travel_journal_notes.trip_id END,title=CASE WHEN $11 THEN EXCLUDED.title ELSE travel_journal_notes.title END,
 updated_at=CASE WHEN ROW(travel_journal_notes.day,travel_journal_notes.note,travel_journal_notes.shared,travel_journal_notes.photos,travel_journal_notes.trip_owner_id,travel_journal_notes.trip_id,travel_journal_notes.title) IS NOT DISTINCT FROM ROW(EXCLUDED.day,EXCLUDED.note,EXCLUDED.shared,COALESCE($6::jsonb,travel_journal_notes.photos),CASE WHEN $10 THEN EXCLUDED.trip_owner_id ELSE travel_journal_notes.trip_owner_id END,CASE WHEN $10 THEN EXCLUDED.trip_id ELSE travel_journal_notes.trip_id END,CASE WHEN $11 THEN EXCLUDED.title ELSE travel_journal_notes.title END) THEN travel_journal_notes.updated_at ELSE GREATEST(travel_journal_notes.updated_at+interval '1 microsecond',clock_timestamp()) END WHERE $6::jsonb IS NOT NULL OR travel_journal_notes.shared OR NOT EXCLUDED.shared OR travel_journal_notes.photos='[]'::jsonb`, c.UserID, id, n.Day, n.Note, n.Shared, photos, linkOwner, linkID, title, n.TripID != nil, n.Title != nil)
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 409, "travel note version conflict")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeJournal, c.UserID)
	w.WriteHeader(204)
}
func (s *server) linkTravelRecap(w http.ResponseWriter, r *http.Request, tx pgx.Tx, uid int64, raw string, postID int64, community *int64) bool {
	id, err := uuid.Parse(raw)
	if err != nil || id == uuid.Nil || community != nil {
		httpx.Error(w, 400, "invalid recap trip")
		return false
	}
	tag, err := tx.Exec(r.Context(), `INSERT INTO travel_trip_recaps(user_id,trip_id,post_id) SELECT user_id,id,$3 FROM travel_trips WHERE user_id=$1 AND id=$2`, uid, id, postID)
	if err != nil {
		travelWriteError(w, err)
		return false
	}
	if tag.RowsAffected() != 1 {
		httpx.Error(w, 404, "trip not found")
		return false
	}
	return true
}
func (s *server) travelRecaps(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-recaps", 60, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	rows, err := s.db.Query(r.Context(), `SELECT p.id FROM travel_trip_recaps x JOIN posts p ON p.id=x.post_id WHERE x.trip_id=$1 AND x.user_id=$2 AND `+feedAccessSQL+` ORDER BY p.id DESC LIMIT 50`, id, c.UserID)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	ids := []int64{}
	for rows.Next() {
		var pid int64
		if err = rows.Scan(&pid); err != nil {
			travelWriteError(w, err)
			return
		}
		ids = append(ids, pid)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	httpx.JSON(w, 200, ids)
}

type travelMember struct {
	Username string `json:"username"`
	Accepted bool   `json:"accepted"`
	CanEdit  bool   `json:"canEdit"`
}
type travelInvitation struct {
	ID       string `json:"id"`
	Owner    string `json:"owner"`
	Title    string `json:"title"`
	Accepted bool   `json:"accepted"`
}

const travelNotBlocked = `NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))`

func (s *server) travelMembers(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-members", 60, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	rows, err := s.db.Query(r.Context(), `SELECT u.username,m.accepted,m.can_edit_stages FROM travel_trip_members m JOIN users u ON u.id=m.member_id WHERE m.trip_id=$1 AND m.user_id=$2 AND `+travelNotBlocked+` ORDER BY u.username LIMIT 50`, id, c.UserID)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelMember{}
	for rows.Next() {
		var m travelMember
		if err = rows.Scan(&m.Username, &m.Accepted, &m.CanEdit); err != nil {
			travelWriteError(w, err)
			return
		}
		items = append(items, m)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	httpx.JSON(w, 200, items)
}
func (s *server) travelMemberWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-member-write", 20, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	name := strings.ToLower(strings.TrimSpace(r.PathValue("username")))
	if !validTravelText(name, 64) {
		httpx.Error(w, 400, "invalid username")
		return
	}
	if r.Method == "DELETE" {
		var member int64
		err := s.db.QueryRow(r.Context(), `DELETE FROM travel_trip_members m USING users u WHERE m.member_id=u.id AND u.username=$1 AND m.user_id=$2 AND m.trip_id=$3 RETURNING m.member_id`, name, c.UserID, id).Scan(&member)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			travelWriteError(w, err)
			return
		}
		if err == nil {
			s.publishTravelUpdate(r.Context(), travelScopeResources, c.UserID, member)
		}
		w.WriteHeader(204)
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
	var dummy int
	if err = tx.QueryRow(ctx, `SELECT 1 FROM travel_trips WHERE user_id=$1 AND id=$2 FOR UPDATE`, c.UserID, id).Scan(&dummy); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "trip not found")
		} else {
			travelWriteError(w, err)
		}
		return
	}
	tag, err := tx.Exec(ctx, `INSERT INTO travel_trip_members(user_id,trip_id,member_id) SELECT $2,$3,u.id FROM users u WHERE u.username=$1 AND u.id<>$2 AND `+travelNotBlocked+`
 AND (EXISTS(SELECT 1 FROM travel_trip_members WHERE user_id=$2 AND trip_id=$3 AND member_id=u.id) OR (SELECT count(*) FROM travel_trip_members WHERE user_id=$2 AND trip_id=$3)<50)
 ON CONFLICT DO NOTHING`, name, c.UserID, id)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		var exists bool
		err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM travel_trip_members m JOIN users u ON u.id=m.member_id WHERE u.username=$1 AND m.user_id=$2 AND m.trip_id=$3 AND `+travelNotBlocked+`)`, name, c.UserID, id).Scan(&exists)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if !exists {
			httpx.Error(w, 404, "member unavailable or limit reached")
			return
		}
	}
	var member int64
	if err = tx.QueryRow(ctx, `SELECT m.member_id FROM travel_trip_members m JOIN users u ON u.id=m.member_id WHERE u.username=$1 AND m.user_id=$2 AND m.trip_id=$3`, name, c.UserID, id).Scan(&member); err != nil {
		travelWriteError(w, err)
		return
	}
	var noticeIDs []int64
	if tag.RowsAffected() > 0 {
		notice, err := insertTravelMemberNotice(ctx, tx, c.UserID, id, member, c.UserID, "travel_invite")
		if err != nil {
			travelWriteError(w, err)
			return
		}
		noticeIDs = append(noticeIDs, notice)
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() > 0 {
		s.publishTravelUpdate(r.Context(), travelScopeResources, c.UserID, member)
		s.publishTravelNotices(r.Context(), noticeIDs)
	}
	w.WriteHeader(204)
}
func (s *server) travelInvitations(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-invites", 60, time.Minute) {
		return
	}
	rows, err := s.db.Query(r.Context(), `SELECT t.id::text,u.username,t.title,m.accepted FROM travel_trip_members m JOIN travel_trips t ON t.user_id=m.user_id AND t.id=m.trip_id JOIN users u ON u.id=t.user_id WHERE m.member_id=$2 AND $1=1 AND `+travelNotBlocked+` ORDER BY m.user_id,m.trip_id LIMIT 100`, 1, c.UserID)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelInvitation{}
	for rows.Next() {
		var m travelInvitation
		if err = rows.Scan(&m.ID, &m.Owner, &m.Title, &m.Accepted); err != nil {
			travelWriteError(w, err)
			return
		}
		items = append(items, m)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	httpx.JSON(w, 200, items)
}
func (s *server) travelInvitationWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-invite-write", 30, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	name := strings.ToLower(r.PathValue("username"))
	var owner int64
	if r.Method == "DELETE" {
		err := s.db.QueryRow(r.Context(), `DELETE FROM travel_trip_members m USING users u WHERE m.user_id=u.id AND u.username=$1 AND m.member_id=$2 AND m.trip_id=$3 RETURNING m.user_id`, name, c.UserID, id).Scan(&owner)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			travelWriteError(w, err)
			return
		}
		if err == nil {
			s.publishTravelUpdate(r.Context(), travelScopeResources, c.UserID, owner)
		}
		w.WriteHeader(204)
		return
	}
	ctx := r.Context()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	// Lock trip before the membership row, matching invitation creation and deletion.
	err = tx.QueryRow(ctx, `SELECT t.user_id FROM travel_trips t JOIN users u ON u.id=t.user_id WHERE u.username=$1 AND t.id=$3::uuid AND `+travelNotBlocked+" FOR SHARE OF t", name, c.UserID, id).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "invitation unavailable")
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	err = tx.QueryRow(ctx, `UPDATE travel_trip_members m SET accepted=true FROM users u WHERE m.user_id=u.id AND u.username=$1 AND m.member_id=$2 AND m.trip_id=$3 AND NOT m.accepted AND `+travelNotBlocked+" RETURNING m.user_id", name, c.UserID, id).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) {
		// A retry of a successful accept remains successful without another notice.
		err = tx.QueryRow(ctx, `SELECT m.user_id FROM travel_trip_members m JOIN users u ON u.id=m.user_id WHERE u.username=$1 AND m.member_id=$2 AND m.trip_id=$3 AND m.accepted AND `+travelNotBlocked, name, c.UserID, id).Scan(&owner)
		if errors.Is(err, pgx.ErrNoRows) {
			httpx.Error(w, 404, "invitation unavailable")
			return
		}
		if err != nil {
			travelWriteError(w, err)
			return
		}
		w.WriteHeader(204)
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	notice, err := insertTravelMemberNotice(ctx, tx, owner, id, owner, c.UserID, "travel_accepted")
	if err == nil {
		err = tx.Commit(ctx)
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, c.UserID, owner)
	s.publishTravelNotices(r.Context(), []int64{notice})
	w.WriteHeader(204)
}
