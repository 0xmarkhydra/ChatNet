package main

import (
	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"net/http"
	"reflect"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"
)

type stageRecord struct {
	stage     travelStage
	rawPostID *int64
}

const stageSelectSQL = `SELECT i.id::text,i.day::text,i.note,i.place_id,CASE WHEN p.id IS NOT NULL AND ` + feedAccessSQL + ` THEN i.post_id END,COALESCE(l.name,''),i.photos,i.version,i.position,i.updated_by,i.updated_at,i.deleted_at IS NOT NULL,i.post_id,to_char(i.starts_at,'HH24:MI'),i.name,i.done
FROM travel_trip_stages i LEFT JOIN places l ON l.id=i.place_id LEFT JOIN posts p ON p.id=i.post_id`

func scanStageRecord(row interface{ Scan(...any) error }) (stageRecord, error) {
	var v stageRecord
	i := &v.stage
	err := row.Scan(&i.ID, &i.Day, &i.Note, &i.PlaceID, &i.PostID, &i.PlaceName, &i.Photos, &i.Version, &i.Position, &i.UpdatedBy, &i.UpdatedAt, &i.Deleted, &v.rawPostID, &i.StartsAt, &i.Name, &i.Done)
	return v, err
}
func readStageRecord(ctx context.Context, tx pgx.Tx, owner, viewer int64, trip, id string, lock bool) (stageRecord, error) {
	q := stageSelectSQL + " WHERE i.user_id=$1 AND i.trip_id=$3::uuid AND i.id=$4::uuid"
	if lock {
		q += " FOR UPDATE OF i"
	}
	return scanStageRecord(tx.QueryRow(ctx, q, owner, viewer, trip, id))
}
func (s *server) signStage(v *travelStage) {
	for i := range v.Photos {
		mediax.SignAttachment(s.storage, &v.Photos[i])
	}
}
func (s *server) stageConflict(w http.ResponseWriter, v *stageRecord) {
	var latest any
	if v != nil {
		if v.stage.Deleted {
			latest = map[string]any{"id": v.stage.ID, "version": v.stage.Version, "deleted": true, "updatedBy": v.stage.UpdatedBy, "updatedAt": v.stage.UpdatedAt}
		} else {
			s.signStage(&v.stage)
			latest = v.stage
		}
	}
	httpx.JSON(w, 409, map[string]any{"error": "stage changed; reload", "latest": latest})
}
func validTravelStage(b travelStage) bool {
	d, err := time.Parse("2006-01-02", b.Day)
	return err == nil && d.Year() >= 1900 && d.Year() <= 2100 && utf8.ValidString(b.Note) && utf8.RuneCountInString(b.Note) <= 2000 && strings.IndexByte(b.Note, 0) < 0 && validTravelReference(b.PlaceID, b.PostID) && (strings.TrimSpace(b.Note) != "" || b.PlaceID != nil || b.PostID != nil || len(b.Photos) > 0 || b.Name != nil) && len(b.Photos) <= 4 && b.Version >= 0 && (b.Position == nil || (*b.Position >= 0 && *b.Position <= 1000000))
}

// Raw optional strings distinguish omitted legacy fields from explicit null.
type travelStageInput struct {
	travelStage
	StartsAt json.RawMessage `json:"startsAt"`
	Name     json.RawMessage `json:"name"`
}

func (in travelStageInput) metadata(b *travelStage) bool {
	if in.StartsAt != nil {
		if json.Unmarshal(in.StartsAt, &b.StartsAt) != nil {
			return false
		}
		if b.StartsAt != nil {
			x := *b.StartsAt
			if len(x) != 5 {
				return false
			}
			if _, err := time.Parse("15:04", x); err != nil {
				return false
			}
		}
	}
	if in.Name != nil {
		if json.Unmarshal(in.Name, &b.Name) != nil {
			return false
		}
		if b.Name != nil {
			x := strings.TrimSpace(*b.Name)
			if x == "" {
				b.Name = nil
			} else {
				if !utf8.ValidString(x) || utf8.RuneCountInString(x) > 160 || strings.IndexByte(x, 0) >= 0 {
					return false
				}
				b.Name = &x
			}
		}
	}
	return true
}
func (s *server) travelStages(w http.ResponseWriter, r *http.Request) {
	s.listVersionedStages(w, r, false)
}
func (s *server) travelSharedStages(w http.ResponseWriter, r *http.Request) {
	s.listVersionedStages(w, r, true)
}
func (s *server) travelStageWrite(w http.ResponseWriter, r *http.Request) {
	s.writeVersionedStage(w, r, false)
}
func (s *server) travelSharedStageWrite(w http.ResponseWriter, r *http.Request) {
	s.writeVersionedStage(w, r, true)
}

func stageCanEdit(ctx context.Context, tx pgx.Tx, owner, viewer int64, trip string) (bool, error) {
	if owner == viewer {
		return true, nil
	}
	var allowed bool
	err := tx.QueryRow(ctx, "SELECT can_edit_stages FROM travel_trip_members WHERE user_id=$1 AND trip_id=$2::uuid AND member_id=$3 AND accepted FOR SHARE", owner, trip, viewer).Scan(&allowed)
	return allowed, err
}
func lockTravelStages(ctx context.Context, tx pgx.Tx, owner int64, trip string) error {
	_, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1,0))", fmt.Sprintf("travel:stages:%d:%s", owner, trip))
	return err
}
func (s *server) listVersionedStages(w http.ResponseWriter, r *http.Request, shared bool) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-stages", 60, time.Minute) {
		return
	}
	trip, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	after, ok := travelPageCursor(w, r)
	if !ok {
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
	owner := c.UserID
	canEdit := true
	if shared {
		owner, trip, err = expenseTripAccess(ctx, tx, r, c.UserID)
		if err != nil {
			expenseAccessError(w, err)
			return
		}
		canEdit, err = stageCanEdit(ctx, tx, owner, c.UserID, trip)
		if err != nil {
			expenseAccessError(w, err)
			return
		}
	}
	rows, err := tx.Query(ctx, stageSelectSQL+` WHERE i.user_id=$1 AND i.trip_id=$3::uuid AND i.deleted_at IS NULL
AND ($4::uuid IS NULL OR (i.day,i.position,COALESCE(i.starts_at,TIME '24:00'),i.id)>(SELECT day,position,COALESCE(starts_at,TIME '24:00'),id FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$3::uuid AND id=$4::uuid))
ORDER BY i.day,i.position,i.starts_at NULLS LAST,i.id LIMIT 51`, owner, c.UserID, trip, after)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	items := []travelStage{}
	for rows.Next() {
		v, e := scanStageRecord(rows)
		if e != nil {
			rows.Close()
			travelWriteError(w, e)
			return
		}
		s.signStage(&v.stage)
		items = append(items, v.stage)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		travelWriteError(w, err)
		return
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	var next *string
	if len(items) > 50 {
		items = items[:50]
		next = &items[49].ID
	}
	httpx.JSON(w, 200, map[string]any{"stages": items, "nextCursor": next, "canEdit": canEdit})
}

func (s *server) travelStageEditorWrite(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-stage-editor", 20, time.Minute) {
		return
	}
	trip, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	name := strings.ToLower(strings.TrimSpace(r.PathValue("username")))
	var body struct {
		CanEdit *bool `json:"canEdit"`
	}
	if !travelDecodeLimit(w, r, &body, 4096) {
		return
	}
	if body.CanEdit == nil {
		httpx.Error(w, 400, "canEdit is required")
		return
	}
	var member int64
	err := s.db.QueryRow(r.Context(), `UPDATE travel_trip_members m SET can_edit_stages=$4 FROM users u
WHERE m.user_id=$2 AND m.trip_id=$3::uuid AND m.member_id=u.id AND u.username=$1 AND m.accepted AND `+travelNotBlocked+` RETURNING m.member_id`, name, c.UserID, trip, *body.CanEdit).Scan(&member)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "accepted member not found")
		return
	}
	if err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelUpdate(r.Context(), travelScopeResources, c.UserID, member)
	httpx.JSON(w, 200, map[string]any{"username": name, "canEdit": *body.CanEdit})
}

func (s *server) writeVersionedStage(w http.ResponseWriter, r *http.Request, shared bool) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-stage-write", 60, time.Minute) {
		return
	}
	trip, ok := travelResourceID(w, r.PathValue("id"))
	if !ok {
		return
	}
	id, ok := travelResourceID(w, r.PathValue("item"))
	if !ok {
		return
	}
	var b travelStage
	var input travelStageInput
	deleting := r.Method == "DELETE"
	if deleting {
		if raw := r.URL.Query().Get("version"); raw != "" {
			n, e := strconv.ParseInt(raw, 10, 64)
			if e != nil || n < 1 {
				httpx.Error(w, 400, "invalid stage version")
				return
			}
			b.Version = n
		}
		if shared && b.Version == 0 {
			httpx.Error(w, 400, "version is required")
			return
		}
	} else {
		if !travelDecodeLimit(w, r, &input, 16384) {
			return
		}
		b = input.travelStage
		if !input.metadata(&b) {
			httpx.Error(w, 400, "invalid stage time or name")
			return
		}
		b.Note = strings.TrimSpace(b.Note)
		if shared {
			d, e := time.Parse("2006-01-02", b.Day)
			if e != nil || d.Year() < 1900 || d.Year() > 2100 || b.Version < 1 || !utf8.ValidString(b.Note) || utf8.RuneCountInString(b.Note) > 2000 || strings.IndexByte(b.Note, 0) >= 0 || !validTravelReference(b.PlaceID, nil) || b.PostID != nil || len(b.Photos) > 0 || b.Position != nil {
				httpx.Error(w, 400, "invalid shared stage")
				return
			}
		} else if !validTravelStage(b) && !(b.Version > 0 && input.Name == nil && b.Note == "" && b.PlaceID == nil && b.PostID == nil && len(b.Photos) == 0) {
			httpx.Error(w, 400, "invalid stage")
			return
		}
		if b.ID != "" && b.ID != id {
			httpx.Error(w, 400, "invalid stage")
			return
		}
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, c.UserID)
	if errors.Is(err, pgx.ErrNoRows) && deleting && !shared {
		w.WriteHeader(204)
		return
	}
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	allowed, err := stageCanEdit(ctx, tx, owner, c.UserID, trip)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	if !allowed {
		httpx.Error(w, 403, "itinerary edit permission required")
		return
	}
	if err = lockTravelStages(ctx, tx, owner, trip); err != nil {
		travelWriteError(w, err)
		return
	}
	prior, err := readStageRecord(ctx, tx, owner, c.UserID, trip, id, true)
	exists := err == nil
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		travelWriteError(w, err)
		return
	}
	changedDays := map[string]bool{}
	if deleting {
		if !exists {
			if b.Version > 0 {
				s.stageConflict(w, nil)
			} else {
				w.WriteHeader(204)
			}
			return
		}
		if prior.stage.Deleted && b.Version == 0 && !shared {
			w.WriteHeader(204)
			return
		}
		if prior.stage.Deleted || (b.Version == 0 && prior.stage.Version != 1) || (b.Version != 0 && b.Version != prior.stage.Version) {
			s.stageConflict(w, &prior)
			return
		}
		_, err = tx.Exec(ctx, `UPDATE travel_trip_stages SET deleted_at=NOW(),version=version+1,updated_by=$4,updated_at=NOW(),note='',place_id=NULL,post_id=NULL,photos='[]'::jsonb,starts_at=NULL,name=NULL,done=FALSE
WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid`, owner, trip, id, c.UserID)
		changedDays[prior.stage.Day] = true
		if err != nil {
			travelWriteError(w, err)
			return
		}
	} else {
		if exists && (prior.stage.Deleted || (b.Version > 0 && b.Version != prior.stage.Version)) {
			s.stageConflict(w, &prior)
			return
		}
		if !exists && (b.Version > 0 || shared) {
			s.stageConflict(w, nil)
			return
		}
		if exists {
			if input.StartsAt == nil {
				b.StartsAt = prior.stage.StartsAt
			}
			if input.Name == nil {
				b.Name = prior.stage.Name
			}
			if b.Done == nil {
				b.Done = prior.stage.Done
			}
		}
		if b.Done == nil {
			done := false
			b.Done = &done
		}
		if !shared && !validTravelStage(b) {
			httpx.Error(w, 400, "invalid stage")
			return
		}
		var valid bool
		err = tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM travel_trips t WHERE t.user_id=$3 AND t.id=$4::uuid AND $5::date BETWEEN t.start_date AND t.end_date)
AND ($6::text IS NULL OR EXISTS(SELECT 1 FROM places WHERE id=$6))
AND ($1::bigint IS NULL OR EXISTS(SELECT 1 FROM posts p WHERE p.id=$1 AND `+feedAccessSQL+`))`, b.PostID, c.UserID, owner, trip, b.Day, b.PlaceID).Scan(&valid)
		if err != nil {
			travelWriteError(w, err)
			return
		}
		if !valid {
			httpx.Error(w, 404, "travel resource or trip date not found")
			return
		}
		if shared {
			if prior.stage.Day != b.Day || prior.stage.Note != b.Note || !reflect.DeepEqual(prior.stage.PlaceID, b.PlaceID) || !reflect.DeepEqual(prior.stage.StartsAt, b.StartsAt) || !reflect.DeepEqual(prior.stage.Name, b.Name) || !reflect.DeepEqual(prior.stage.Done, b.Done) {
				changedDays[prior.stage.Day] = true
				changedDays[b.Day] = true
			}
			_, err = tx.Exec(ctx, `UPDATE travel_trip_stages SET day=$4::date,note=$5,place_id=$6,version=version+1,updated_by=$7,updated_at=NOW(),starts_at=$8::text::time,name=$9,done=$10
WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid`, owner, trip, id, b.Day, b.Note, b.PlaceID, c.UserID, b.StartsAt, b.Name, b.Done)
		} else {
			inputs := make([]mediax.AttachmentInput, 0, len(b.Photos))
			for _, a := range b.Photos {
				inputs = append(inputs, mediax.AttachmentInput{StorageRef: a.StorageRef, Name: a.Name, ContentType: a.ContentType, SizeBytes: a.SizeBytes, Kind: a.Kind})
			}
			photos, e := mediax.ValidateAttachments(ctx, s.storage, "feed", c.UserID, inputs, 4)
			if e != nil {
				httpx.Error(w, 400, "invalid stage photos")
				return
			}
			for j := range photos {
				if photos[j].Kind != "image" {
					httpx.Error(w, 400, "only images allowed")
					return
				}
				photos[j].URL = ""
			}
			position := 0
			if exists && prior.stage.Position != nil {
				position = *prior.stage.Position
			}
			if b.Position != nil {
				position = *b.Position
			}
			var oldPosition int
			if exists && prior.stage.Position != nil {
				oldPosition = *prior.stage.Position
			}
			same := exists && prior.stage.Day == b.Day && prior.stage.Note == b.Note && reflect.DeepEqual(prior.stage.PlaceID, b.PlaceID) && reflect.DeepEqual(prior.rawPostID, b.PostID) && reflect.DeepEqual(prior.stage.Photos, photos) && position == oldPosition && reflect.DeepEqual(prior.stage.StartsAt, b.StartsAt) && reflect.DeepEqual(prior.stage.Name, b.Name) && reflect.DeepEqual(prior.stage.Done, b.Done)
			if !same {
				changedDays[b.Day] = true
				if exists {
					changedDays[prior.stage.Day] = true
				}
			}
			if exists && b.Version == 0 {
				if !same {
					s.stageConflict(w, &prior)
					return
				}
				// Identical legacy replay is not a new version.
			} else if exists {
				_, err = tx.Exec(ctx, `UPDATE travel_trip_stages SET day=$4::date,note=$5,place_id=$6,post_id=$7,photos=$8::jsonb,position=$9,version=version+1,updated_by=$10,updated_at=NOW(),starts_at=$11::text::time,name=$12,done=$13
WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid`, owner, trip, id, b.Day, b.Note, b.PlaceID, b.PostID, photos, position, c.UserID, b.StartsAt, b.Name, b.Done)
			} else {
				_, err = tx.Exec(ctx, `INSERT INTO travel_trip_stages(user_id,trip_id,id,day,note,place_id,post_id,photos,position,updated_by,updated_at,starts_at,name,done)
VALUES($1,$2::uuid,$3::uuid,$4::date,$5,$6,$7,$8::jsonb,$9,$10,NOW(),$11::text::time,$12,$13)`, owner, trip, id, b.Day, b.Note, b.PlaceID, b.PostID, photos, position, c.UserID, b.StartsAt, b.Name, b.Done)
			}
		}
		if err != nil {
			travelWriteError(w, err)
			return
		}
	}
	var noticeIDs []int64
	for day := range changedDays {
		ids, e := insertTravelStageNotices(ctx, tx, owner, trip, c.UserID, day)
		if e != nil {
			travelWriteError(w, e)
			return
		}
		noticeIDs = append(noticeIDs, ids...)
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelStageUpdate(r.Context(), owner, trip)
	s.publishTravelNotices(r.Context(), noticeIDs)
	w.WriteHeader(204)
}

func (s *server) reorderTravelStages(w http.ResponseWriter, r *http.Request) {
	w.Header().Set("Cache-Control", "no-store")
	c, ok := authx.ClaimsFromContext(r.Context())
	if !ok {
		httpx.Error(w, 401, "authentication required")
		return
	}
	if !s.allowFeedWrite(w, r, "travel-stage-write", 60, time.Minute) {
		return
	}
	var body struct {
		Items []struct {
			ID       string `json:"id"`
			Version  int64  `json:"version"`
			Position int    `json:"position"`
		} `json:"items"`
	}
	if !travelDecodeLimit(w, r, &body, 32768) {
		return
	}
	if len(body.Items) == 0 || len(body.Items) > 200 {
		httpx.Error(w, 400, "invalid stage order")
		return
	}
	seen := map[string]bool{}
	for index, v := range body.Items {
		id, e := uuid.Parse(v.ID)
		if e != nil || id == uuid.Nil || v.Version < 1 || v.Position < 0 || v.Position > 1000000 || seen[id.String()] {
			httpx.Error(w, 400, "invalid stage order")
			return
		}
		seen[id.String()] = true
		body.Items[index].ID = id.String()
	}
	ctx, cancel := context.WithTimeout(r.Context(), 5*time.Second)
	defer cancel()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, c.UserID)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	allowed, err := stageCanEdit(ctx, tx, owner, c.UserID, trip)
	if err != nil {
		expenseAccessError(w, err)
		return
	}
	if !allowed {
		httpx.Error(w, 403, "itinerary edit permission required")
		return
	}
	if err = lockTravelStages(ctx, tx, owner, trip); err != nil {
		travelWriteError(w, err)
		return
	}
	ids := make([]string, len(body.Items))
	for i, v := range body.Items {
		ids[i] = v.ID
	}
	type orderState struct {
		day      string
		version  int64
		position *int
		deleted  bool
	}
	current := make(map[string]orderState, len(ids))
	rows, err := tx.Query(ctx, `SELECT id::text,day::text,version,position,deleted_at IS NOT NULL
FROM travel_trip_stages WHERE user_id=$1 AND trip_id=$2::uuid
AND id IN (SELECT id::uuid FROM unnest($3::text[]) AS v(id)) FOR UPDATE`, owner, trip, ids)
	if err != nil {
		travelWriteError(w, err)
		return
	}
	for rows.Next() {
		var id string
		var cur orderState
		if err = rows.Scan(&id, &cur.day, &cur.version, &cur.position, &cur.deleted); err != nil {
			rows.Close()
			travelWriteError(w, err)
			return
		}
		current[id] = cur
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		travelWriteError(w, err)
		return
	}
	changedDays := map[string]bool{}
	changedIDs := make([]string, 0, len(ids))
	positions := make([]int32, 0, len(ids))
	for _, v := range body.Items {
		cur, exists := current[v.ID]
		if !exists {
			s.stageConflict(w, nil)
			return
		}
		if cur.deleted || cur.version != v.Version {
			// Preserve the first conflict in request order and its visibility-filtered payload.
			latest, e := readStageRecord(ctx, tx, owner, c.UserID, trip, v.ID, false)
			if e != nil {
				travelWriteError(w, e)
				return
			}
			s.stageConflict(w, &latest)
			return
		}
		if cur.position != nil && *cur.position == v.Position {
			continue
		}
		changedDays[cur.day] = true
		changedIDs = append(changedIDs, v.ID)
		positions = append(positions, int32(v.Position))
	}
	if len(changedIDs) > 0 {
		if _, err = tx.Exec(ctx, `UPDATE travel_trip_stages i SET position=v.position,version=i.version+1,updated_by=$5,updated_at=NOW()
FROM unnest($3::text[],$4::int[]) AS v(id,position)
WHERE i.user_id=$1 AND i.trip_id=$2::uuid AND i.id=v.id::uuid`, owner, trip, changedIDs, positions, c.UserID); err != nil {
			travelWriteError(w, err)
			return
		}
	}
	var noticeIDs []int64
	for day := range changedDays {
		ids, e := insertTravelStageNotices(ctx, tx, owner, trip, c.UserID, day)
		if e != nil {
			travelWriteError(w, e)
			return
		}
		noticeIDs = append(noticeIDs, ids...)
	}
	if err = tx.Commit(ctx); err != nil {
		travelWriteError(w, err)
		return
	}
	s.publishTravelStageUpdate(r.Context(), owner, trip)
	s.publishTravelNotices(r.Context(), noticeIDs)
	w.WriteHeader(204)
}
