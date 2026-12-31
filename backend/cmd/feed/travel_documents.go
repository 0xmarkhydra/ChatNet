package main

import (
	"context"
	"encoding/json"
	"errors"
	"io"
	"mime"
	"net/http"
	"net/url"
	"path"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const maxTravelDocumentBytes = 10 * 1024 * 1024

type travelDocumentInput struct {
	Kind            string     `json:"kind"`
	Name            string     `json:"name"`
	EventAt         *time.Time `json:"eventAt"`
	BookingCode     string     `json:"bookingCode"`
	Shared          *bool      `json:"shared"`
	ClearAttachment bool       `json:"clearAttachment"`
}
type travelDocumentFile struct {
	Name        string `json:"name"`
	ContentType string `json:"contentType"`
	SizeBytes   int64  `json:"sizeBytes"`
	DownloadURL string `json:"downloadUrl"`
	storageRef  string
}
type travelDocument struct {
	ID          string              `json:"id"`
	CreatorID   int64               `json:"creatorId"`
	Kind        string              `json:"kind"`
	Name        string              `json:"name"`
	EventAt     *time.Time          `json:"eventAt,omitempty"`
	BookingCode string              `json:"bookingCode"`
	Shared      bool                `json:"shared"`
	Attachment  *travelDocumentFile `json:"attachment,omitempty"`
	UpdatedAt   time.Time           `json:"updatedAt"`
}
type travelDocumentUpload struct {
	file travelDocumentFile
	data []byte
}

func (s *server) mountTravelDocuments(mux *http.ServeMux) {
	wrap := func(h http.HandlerFunc) http.Handler {
		return authx.CachedSessionMiddleware(s.jwtSecret, s.db, s.redis, h)
	}
	for _, base := range []string{"/api/feed/travel/me/trips/{id}", "/api/feed/travel/shared/{username}/{id}"} {
		mux.Handle("GET "+base+"/documents", wrap(s.listTravelDocuments))
		mux.Handle("POST "+base+"/documents", wrap(s.writeTravelDocument))
		mux.Handle("GET "+base+"/documents/{documentId}", wrap(s.getTravelDocument))
		mux.Handle("PUT "+base+"/documents/{documentId}", wrap(s.writeTravelDocument))
		mux.Handle("DELETE "+base+"/documents/{documentId}", wrap(s.deleteTravelDocument))
		mux.Handle("GET "+base+"/documents/{documentId}/file", wrap(s.downloadTravelDocument))
	}
}

func travelDocumentText(v string, min, max int) bool {
	return utf8.ValidString(v) && utf8.RuneCountInString(v) >= min && utf8.RuneCountInString(v) <= max && strings.IndexFunc(v, unicode.IsControl) < 0
}
func readTravelDocumentInput(w http.ResponseWriter, r *http.Request) (travelDocumentInput, *travelDocumentUpload, bool) {
	var in travelDocumentInput
	var upload *travelDocumentUpload
	var raw []byte
	r.Body = http.MaxBytesReader(w, r.Body, maxTravelDocumentBytes+32*1024)
	typ, _, _ := mime.ParseMediaType(r.Header.Get("Content-Type"))
	if typ == "multipart/form-data" {
		reader, e := r.MultipartReader()
		if e != nil {
			httpx.Error(w, 400, "invalid document upload")
			return in, nil, false
		}
		for {
			p, e := reader.NextPart()
			if errors.Is(e, io.EOF) {
				// The closing boundary can precede a MIME epilogue. Count the
				// remaining body against MaxBytesReader before accepting.
				if _, e = io.Copy(io.Discard, r.Body); e != nil {
					httpx.Error(w, 400, "invalid document upload")
					return in, nil, false
				}
				break
			}
			if e != nil {
				httpx.Error(w, 400, "invalid document upload")
				return in, nil, false
			}
			switch p.FormName() {
			case "metadata":
				if raw != nil {
					p.Close()
					httpx.Error(w, 400, "duplicate metadata")
					return in, nil, false
				}
				raw, e = io.ReadAll(io.LimitReader(p, 16*1024+1))
				if e != nil || len(raw) > 16*1024 {
					p.Close()
					httpx.Error(w, 400, "invalid metadata")
					return in, nil, false
				}
			case "file":
				if raw == nil || upload != nil {
					p.Close()
					httpx.Error(w, 400, "metadata must precede one attachment")
					return in, nil, false
				}
				var meta travelDocumentInput
				if json.Unmarshal(raw, &meta) != nil || !(meta.Kind == "ticket" || meta.Kind == "hotel" || meta.Kind == "insurance" || meta.Kind == "other") {
					httpx.Error(w, 400, "unsupported document type; passport and visa stay on device")
					return in, nil, false
				}
				name := path.Base(strings.ReplaceAll(p.FileName(), "\\", "/"))
				data, e := io.ReadAll(io.LimitReader(p, maxTravelDocumentBytes+1))
				if len(data) > maxTravelDocumentBytes {
					p.Close()
					httpx.Error(w, 413, "attachment exceeds 10 MiB")
					return in, nil, false
				}
				if e != nil || len(data) == 0 || !travelDocumentText(name, 1, 180) {
					p.Close()
					httpx.Error(w, 400, "invalid attachment")
					return in, nil, false
				}
				detected := http.DetectContentType(data)
				ext := strings.ToLower(path.Ext(name))
				if !((detected == "application/pdf" && ext == ".pdf") || (detected == "image/jpeg" && (ext == ".jpg" || ext == ".jpeg")) || (detected == "image/png" && ext == ".png")) {
					p.Close()
					httpx.Error(w, 400, "unsupported attachment type")
					return in, nil, false
				}
				upload = &travelDocumentUpload{file: travelDocumentFile{Name: name, ContentType: detected, SizeBytes: int64(len(data))}, data: data}
			default:
				p.Close()
				httpx.Error(w, 400, "unknown document part")
				return in, nil, false
			}
			p.Close()
		}
	} else {
		var e error
		raw, e = io.ReadAll(io.LimitReader(r.Body, 16*1024+1))
		if e != nil || len(raw) > 16*1024 {
			httpx.Error(w, 400, "invalid document metadata")
			return in, nil, false
		}
	}
	d := json.NewDecoder(strings.NewReader(string(raw)))
	d.DisallowUnknownFields()
	if d.Decode(&in) != nil || d.Decode(new(any)) != io.EOF {
		httpx.Error(w, 400, "invalid document metadata")
		return in, nil, false
	}
	in.Name = strings.TrimSpace(in.Name)
	in.BookingCode = strings.TrimSpace(in.BookingCode)
	switch in.Kind {
	case "ticket", "hotel", "insurance", "other":
	default:
		httpx.Error(w, 400, "unsupported document type; passport and visa stay on device")
		return in, nil, false
	}
	if !travelDocumentText(in.Name, 1, 120) || !travelDocumentText(in.BookingCode, 0, 120) || (in.ClearAttachment && upload != nil) {
		httpx.Error(w, 400, "invalid document metadata")
		return in, nil, false
	}
	return in, upload, true
}

const travelDocumentSelect = `SELECT d.id::text,d.creator_id,d.kind,d.name,d.event_at,d.booking_code,d.shared,d.storage_ref,d.file_name,d.content_type,d.size_bytes,d.updated_at FROM travel_documents d`
const travelDocumentVisible = `(d.creator_id=$3 OR (d.shared AND
    (d.creator_id=d.user_id OR EXISTS(SELECT 1 FROM travel_trip_members m WHERE m.user_id=d.user_id AND m.trip_id=d.trip_id AND m.member_id=d.creator_id AND m.accepted))
    AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$3 AND b.blocked_id=d.creator_id) OR (b.blocker_id=d.creator_id AND b.blocked_id=$3))))`

func scanTravelDocument(row interface{ Scan(...any) error }) (travelDocument, error) {
	var d travelDocument
	var f travelDocumentFile
	err := row.Scan(&d.ID, &d.CreatorID, &d.Kind, &d.Name, &d.EventAt, &d.BookingCode, &d.Shared, &f.storageRef, &f.Name, &f.ContentType, &f.SizeBytes, &d.UpdatedAt)
	if err == nil && f.storageRef != "" {
		d.Attachment = &f
	}
	return d, err
}
func documentAccessError(w http.ResponseWriter, err error) {
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, 404, "trip or document not found")
	} else {
		httpx.Error(w, 503, "travel documents unavailable")
	}
}
func documentID(r *http.Request) (string, error) {
	v, e := uuid.Parse(r.PathValue("documentId"))
	if e != nil {
		return "", pgx.ErrNoRows
	}
	return v.String(), nil
}
func (s *server) documentURL(r *http.Request, trip, docID string) string {
	if name := r.PathValue("username"); name != "" {
		return "/api/feed/travel/shared/" + url.PathEscape(name) + "/" + trip + "/documents/" + docID + "/file"
	}
	return "/api/feed/travel/me/trips/" + trip + "/documents/" + docID + "/file"
}
func (s *server) signDocument(r *http.Request, d *travelDocument, owner, viewer int64, trip string) {
	if d.Attachment != nil {
		d.Attachment.DownloadURL = s.documentURL(r, trip, d.ID) + s.documentTicket(owner, viewer, trip, d.ID, d.Attachment.storageRef)
	}
}

func (s *server) listTravelDocuments(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	if !s.allowFeedWrite(w, r, "travel-documents-list", 60, time.Minute) {
		return
	}
	limit, offset := 50, 0
	if raw := r.URL.Query().Get("limit"); raw != "" {
		v, e := strconv.Atoi(raw)
		if e != nil || v < 1 || v > 100 {
			httpx.Error(w, 400, "invalid limit")
			return
		}
		limit = v
	}
	if raw := r.URL.Query().Get("offset"); raw != "" {
		v, e := strconv.Atoi(raw)
		if e != nil || v < 0 || v > 100000 {
			httpx.Error(w, 400, "invalid offset")
			return
		}
		offset = v
	}
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		documentAccessError(w, err)
		return
	}
	defer tx.Rollback(r.Context())
	owner, trip, err := expenseTripAccess(r.Context(), tx, r, claims.UserID)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	rows, err := tx.Query(r.Context(), travelDocumentSelect+" WHERE d.user_id=$1 AND d.trip_id=$2::uuid AND "+travelDocumentVisible+" ORDER BY d.updated_at DESC,d.id LIMIT $4 OFFSET $5", owner, trip, claims.UserID, limit+1, offset)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	items := make([]travelDocument, 0)
	for rows.Next() {
		d, e := scanTravelDocument(rows)
		if e != nil {
			rows.Close()
			documentAccessError(w, e)
			return
		}
		s.signDocument(r, &d, owner, claims.UserID, trip)
		items = append(items, d)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		documentAccessError(w, err)
		return
	}
	if err = tx.Commit(r.Context()); err != nil {
		documentAccessError(w, err)
		return
	}
	var next *int
	if len(items) > limit {
		items = items[:limit]
		v := offset + limit
		next = &v
	}
	httpx.JSON(w, 200, map[string]any{"items": items, "nextOffset": next})
}
func (s *server) readVisibleDocument(r *http.Request, tx pgx.Tx, viewer int64) (travelDocument, int64, string, error) {
	owner, trip, err := expenseTripAccess(r.Context(), tx, r, viewer)
	if err != nil {
		return travelDocument{}, 0, "", err
	}
	id, err := documentID(r)
	if err != nil {
		return travelDocument{}, 0, "", err
	}
	d, err := scanTravelDocument(tx.QueryRow(r.Context(), travelDocumentSelect+" WHERE d.user_id=$1 AND d.trip_id=$2::uuid AND "+travelDocumentVisible+" AND d.id=$4::uuid", owner, trip, viewer, id))
	return d, owner, trip, err
}
func (s *server) getTravelDocument(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		documentAccessError(w, err)
		return
	}
	defer tx.Rollback(r.Context())
	d, owner, trip, err := s.readVisibleDocument(r, tx, claims.UserID)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	if err = tx.Commit(r.Context()); err != nil {
		documentAccessError(w, err)
		return
	}
	s.signDocument(r, &d, owner, claims.UserID, trip)
	httpx.JSON(w, 200, d)
}
func (s *server) writeTravelDocument(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	if !s.allowFeedWrite(w, r, "travel-documents-write", 10, time.Minute) {
		return
	}
	in, file, ok := readTravelDocumentInput(w, r)
	if !ok {
		return
	}
	ctx := r.Context()
	// Authorize before uploading, then reauthorize in the write transaction.
	// The upload reservation uses its own short transaction; do not hold a
	// pool connection while asking the pool to reserve an object.
	var uploaded travelDocumentFile
	if file != nil {
		authTx, e := s.db.Begin(ctx)
		if e != nil {
			documentAccessError(w, e)
			return
		}
		priorOwner, priorTrip, e := expenseTripAccess(ctx, authTx, r, claims.UserID)
		if e == nil && r.Method == "PUT" {
			var priorID string
			priorID, e = documentID(r)
			if e == nil {
				var found int64
				e = authTx.QueryRow(ctx, "SELECT creator_id FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid AND creator_id=$4", priorOwner, priorTrip, priorID, claims.UserID).Scan(&found)
			}
		}
		if e != nil {
			_ = authTx.Rollback(ctx)
			documentAccessError(w, e)
			return
		}
		if e = authTx.Commit(ctx); e != nil {
			documentAccessError(w, e)
			return
		}
		uploaded, e = s.uploadTravelDocument(ctx, claims.UserID, *file)
		if e != nil {
			httpx.Error(w, 503, "attachment upload unavailable")
			return
		}
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	defer tx.Rollback(ctx)
	owner, trip, err := expenseTripAccess(ctx, tx, r, claims.UserID)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	id := uuid.NewString()
	shared := false
	var old travelDocumentFile
	if r.Method == "PUT" {
		id, err = documentID(r)
		if err != nil {
			documentAccessError(w, err)
			return
		}
		prior, e := scanTravelDocument(tx.QueryRow(ctx, travelDocumentSelect+" WHERE d.user_id=$1 AND d.trip_id=$2::uuid AND d.id=$3::uuid AND d.creator_id=$4 FOR UPDATE OF d", owner, trip, id, claims.UserID))
		if e != nil {
			documentAccessError(w, e)
			return
		}
		shared = prior.Shared
		if prior.Attachment != nil {
			old = *prior.Attachment
		}
	}
	if in.Shared != nil {
		shared = *in.Shared
	}
	attachment := old
	if in.ClearAttachment {
		attachment = travelDocumentFile{}
	}
	if file != nil {
		attachment = uploaded
	}
	var d travelDocument
	if r.Method == "POST" {
		d, err = scanTravelDocument(tx.QueryRow(ctx, `INSERT INTO travel_documents(user_id,trip_id,id,creator_id,kind,name,event_at,booking_code,shared,storage_ref,file_name,content_type,size_bytes)
            VALUES($1,$2::uuid,$3::uuid,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13)
            RETURNING id::text,creator_id,kind,name,event_at,booking_code,shared,storage_ref,file_name,content_type,size_bytes,updated_at`, owner, trip, id, claims.UserID, in.Kind, in.Name, in.EventAt, in.BookingCode, shared, attachment.storageRef, attachment.Name, attachment.ContentType, attachment.SizeBytes))
	} else {
		d, err = scanTravelDocument(tx.QueryRow(ctx, `UPDATE travel_documents SET kind=$5,name=$6,event_at=$7,booking_code=$8,shared=$9,storage_ref=$10,file_name=$11,content_type=$12,size_bytes=$13,updated_at=NOW()
            WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid AND creator_id=$4
            RETURNING id::text,creator_id,kind,name,event_at,booking_code,shared,storage_ref,file_name,content_type,size_bytes,updated_at`, owner, trip, id, claims.UserID, in.Kind, in.Name, in.EventAt, in.BookingCode, shared, attachment.storageRef, attachment.Name, attachment.ContentType, attachment.SizeBytes))
	}
	if err != nil {
		documentAccessError(w, err)
		return
	}
	if file != nil {
		tag, e := tx.Exec(ctx, "DELETE FROM travel_document_file_cleanup WHERE storage_ref=$1", attachment.storageRef)
		if e != nil || tag.RowsAffected() != 1 {
			httpx.Error(w, 503, "attachment upload reservation unavailable")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		documentAccessError(w, err)
		return
	}
	s.signDocument(r, &d, owner, claims.UserID, trip)
	status := 200
	if r.Method == "POST" {
		status = 201
	}
	httpx.JSON(w, status, d)
}
func (s *server) deleteTravelDocument(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	tx, err := s.db.Begin(r.Context())
	if err != nil {
		documentAccessError(w, err)
		return
	}
	defer tx.Rollback(r.Context())
	owner, trip, err := expenseTripAccess(r.Context(), tx, r, claims.UserID)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	id, err := documentID(r)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	var ref string
	err = tx.QueryRow(r.Context(), "DELETE FROM travel_documents WHERE user_id=$1 AND trip_id=$2::uuid AND id=$3::uuid AND creator_id=$4 RETURNING storage_ref", owner, trip, id, claims.UserID).Scan(&ref)
	if err != nil {
		documentAccessError(w, err)
		return
	}
	if err = tx.Commit(r.Context()); err != nil {
		documentAccessError(w, err)
		return
	}
	pending := false
	if ref != "" {
		cleanupCtx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
		defer cancel()
		deleted, e := s.cleanupTravelDocument(cleanupCtx, ref)
		pending = e != nil || !deleted
	}
	status := 200
	if pending {
		status = 202
	}
	httpx.JSON(w, status, map[string]any{"documentId": id, "deleted": true, "fileCleanupPending": pending})
}
