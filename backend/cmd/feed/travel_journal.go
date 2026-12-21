package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"context"
	"errors"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"net/http"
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
	Photos    []mediax.Attachment `json:"photos"`
	ID        string              `json:"id"`
	Day       string              `json:"day"`
	Note      string              `json:"note"`
	Shared    bool                `json:"shared"`
	UpdatedAt string              `json:"updatedAt,omitempty"`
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
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	rows, err := s.db.Query(ctx, `SELECT n.user_id,n.id::text,n.day::text,n.note,n.shared,n.updated_at,n.photos FROM travel_journal_notes n JOIN users u ON u.id=n.user_id
 WHERE u.username=$1 AND (n.user_id=$2 OR n.shared) AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=u.id) OR (b.blocker_id=u.id AND b.blocked_id=$2))
 AND ($3::uuid IS NULL OR n.id>$3) ORDER BY n.id LIMIT 51`, strings.ToLower(r.PathValue("username")), c.UserID, after)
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
		if err = rows.Scan(&owner, &n.ID, &n.Day, &n.Note, &n.Shared, &updatedAt, &n.Photos); err != nil {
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
		ID     string                   `json:"id"`
		Day    string                   `json:"day"`
		Note   string                   `json:"note"`
		Shared bool                     `json:"shared"`
		Photos []mediax.AttachmentInput `json:"photos"`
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
	var tag pgconn.CommandTag
	if expected != nil {
		tag, err = s.db.Exec(ctx, `UPDATE travel_journal_notes SET day=$3,note=$4,shared=$5,photos=COALESCE($7::jsonb,photos),
 updated_at=CASE WHEN (day,note,shared,photos)=($3::date,$4,$5,COALESCE($7::jsonb,photos)) THEN updated_at ELSE GREATEST(updated_at+interval '1 microsecond',clock_timestamp()) END
 WHERE user_id=$1 AND id=$2 AND updated_at=$6 AND ($7::jsonb IS NOT NULL OR shared OR NOT $5 OR photos='[]'::jsonb)`, c.UserID, id, n.Day, n.Note, n.Shared, expected, photos)
	} else if version == "new" {
		tag, err = s.db.Exec(ctx, `INSERT INTO travel_journal_notes(user_id,id,day,note,shared,photos) VALUES($1,$2,$3,$4,$5,COALESCE($6::jsonb,'[]'::jsonb))
 ON CONFLICT(user_id,id) DO NOTHING`, c.UserID, id, n.Day, n.Note, n.Shared, photos)
	} else {
		// Existing clients on main may omit the version. Preserve their contract,
		// while advancing the version so conditional writes detect their edits.
		tag, err = s.db.Exec(ctx, `INSERT INTO travel_journal_notes(user_id,id,day,note,shared,photos) VALUES($1,$2,$3,$4,$5,COALESCE($6::jsonb,'[]'::jsonb))
 ON CONFLICT(user_id,id) DO UPDATE SET day=EXCLUDED.day,note=EXCLUDED.note,shared=EXCLUDED.shared,photos=COALESCE($6::jsonb,travel_journal_notes.photos),
 updated_at=CASE WHEN (travel_journal_notes.day,travel_journal_notes.note,travel_journal_notes.shared,travel_journal_notes.photos)=(EXCLUDED.day,EXCLUDED.note,EXCLUDED.shared,COALESCE($6::jsonb,travel_journal_notes.photos)) THEN travel_journal_notes.updated_at ELSE GREATEST(travel_journal_notes.updated_at+interval '1 microsecond',clock_timestamp()) END WHERE $6::jsonb IS NOT NULL OR travel_journal_notes.shared OR NOT EXCLUDED.shared OR travel_journal_notes.photos='[]'::jsonb`, c.UserID, id, n.Day, n.Note, n.Shared, photos)
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 409, "travel note version conflict")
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
	rows, err := s.db.Query(r.Context(), `SELECT u.username,m.accepted FROM travel_trip_members m JOIN users u ON u.id=m.member_id WHERE m.trip_id=$1 AND m.user_id=$2 AND `+travelNotBlocked+` ORDER BY u.username LIMIT 50`, id, c.UserID)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelMember{}
	for rows.Next() {
		var m travelMember
		if err = rows.Scan(&m.Username, &m.Accepted); err != nil {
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
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() > 0 {
		s.publishTravelUpdate(r.Context(), travelScopeResources, c.UserID, member)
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
	stmt := `UPDATE travel_trip_members m SET accepted=true FROM users u WHERE m.user_id=u.id AND u.username=$1 AND m.member_id=$2 AND m.trip_id=$3 AND ` + travelNotBlocked
	if r.Method == "DELETE" {
		stmt = `DELETE FROM travel_trip_members m USING users u WHERE m.user_id=u.id AND u.username=$1 AND m.member_id=$2 AND m.trip_id=$3`
	}
	var owner int64
	err := s.db.QueryRow(r.Context(), stmt+" RETURNING m.user_id", name, c.UserID, id).Scan(&owner)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		travelWriteError(w, err)
		return
	}
	if errors.Is(err, pgx.ErrNoRows) && r.Method != "DELETE" {
		httpx.Error(w, 404, "invitation unavailable")
		return
	}
	if err == nil {
		s.publishTravelUpdate(r.Context(), travelScopeResources, c.UserID, owner)
	}
	w.WriteHeader(204)
}
func (s *server) travelSharedStages(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-shared-stages", 60, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	after, ok := travelPageCursor(w, r)
	if !ok {
		return
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	var owner int64
	err = tx.QueryRow(ctx, `SELECT m.user_id FROM travel_trip_members m JOIN users u ON u.id=m.user_id WHERE u.username=$1 AND m.member_id=$2 AND m.trip_id=$3 AND m.accepted AND `+travelNotBlocked, strings.ToLower(r.PathValue("username")), c.UserID, id).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip unavailable")
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	rows, err := tx.Query(ctx, `SELECT i.id::text,i.day::text,i.note,i.place_id,CASE WHEN p.id IS NOT NULL AND `+feedAccessSQL+` THEN i.post_id END,COALESCE(l.name,''),i.photos,i.version
 FROM travel_trip_stages i LEFT JOIN places l ON l.id=i.place_id LEFT JOIN posts p ON p.id=i.post_id WHERE i.user_id=$1 AND i.trip_id=$3 AND ($4::uuid IS NULL OR i.id>$4) ORDER BY i.id LIMIT 51`, owner, c.UserID, id, after)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer rows.Close()
	items := []travelStage{}
	for rows.Next() {
		var i travelStage
		if err = rows.Scan(&i.ID, &i.Day, &i.Note, &i.PlaceID, &i.PostID, &i.PlaceName, &i.Photos, &i.Version); err != nil {
			travelWriteError(w, err)
			return
		}
		for j := range i.Photos {
			mediax.SignAttachment(s.storage, &i.Photos[j])
		}
		items = append(items, i)
	}
	if err = rows.Err(); err != nil {
		travelWriteError(w, err)
		return
	}
	rows.Close()
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	var next *string
	if len(items) > 50 {
		items = items[:50]
		next = &items[49].ID
	}
	httpx.JSON(w, 200, map[string]any{"stages": items, "nextCursor": next})
}

// Invited editors may change note/date/place, not the owner's photos or post links.
func (s *server) travelSharedStageWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-shared-stage-write", 30, time.Minute) {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	item, ok := travelResourceID(w, r.PathValue("item"))
	if !ok {
		return
	}
	var b struct {
		Day     string  `json:"day"`
		Note    string  `json:"note"`
		PlaceID *string `json:"placeId"`
		Version int64   `json:"version"`
	}
	if !travelDecodeLimit(w, r, &b, 16384) {
		return
	}
	b.Note = strings.TrimSpace(b.Note)
	d, err := time.Parse("2006-01-02", b.Day)
	if err != nil || d.Year() < 1900 || d.Year() > 2100 || b.Version < 1 || !utf8.ValidString(b.Note) || utf8.RuneCountInString(b.Note) > 2000 || strings.IndexByte(b.Note, 0) >= 0 || !validTravelReference(b.PlaceID, nil) {
		httpx.Error(w, 400, "invalid stage")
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
	var owner int64
	err = tx.QueryRow(ctx, `SELECT m.user_id FROM travel_trip_members m JOIN users u ON u.id=m.user_id WHERE u.username=$1 AND m.member_id=$2 AND m.trip_id=$3 AND m.accepted AND `+travelNotBlocked+` FOR SHARE OF m`, strings.ToLower(r.PathValue("username")), c.UserID, id).Scan(&owner)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip unavailable")
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	tag, err := tx.Exec(ctx, `UPDATE travel_trip_stages i SET day=$4,note=$5,place_id=$6,version=i.version+1 FROM travel_trips t
 WHERE i.user_id=$1 AND i.trip_id=$2 AND i.id=$3 AND i.version=$7 AND t.user_id=i.user_id AND t.id=i.trip_id AND $4::date BETWEEN t.start_date AND t.end_date
 AND ($6::text IS NULL OR EXISTS(SELECT 1 FROM places WHERE id=$6))`, owner, id, item, b.Day, b.Note, b.PlaceID, b.Version)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if tag.RowsAffected() == 0 {
		httpx.Error(w, 409, "stage changed or invalid date")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelStageUpdate(r.Context(), owner, id)
	w.WriteHeader(204)
}
