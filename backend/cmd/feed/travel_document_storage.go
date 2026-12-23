package main

import (
	"bytes"
	"context"
	"crypto/hmac"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"log"
	"mime"
	"net/http"
	"strconv"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"github.com/jackc/pgx/v5"
)

const travelDocumentScope = "travel-document"
const travelDocumentTicketTTL = 5 * time.Minute

// Reserve a cleanup job before uploading a new, unique object. An aborted or
// crashed document write leaves the object queued; successful DB commit removes
// the reservation. No direct S3 GET/PUT URL is returned to a user.
func (s *server) uploadTravelDocument(ctx context.Context, creator int64, u travelDocumentUpload) (travelDocumentFile, error) {
	if !s.storage.Configured() {
		return travelDocumentFile{}, errors.New("storage unavailable")
	}
	ticket, err := s.storage.PresignPut(travelDocumentScope, creator, u.file.Name, time.Minute)
	if err != nil {
		return travelDocumentFile{}, err
	}
	_, err = s.db.Exec(ctx, "INSERT INTO travel_document_file_cleanup(storage_ref,creator_id,next_attempt_at) VALUES($1,$2,NOW()+INTERVAL '15 minutes')", ticket.StorageRef, creator)
	if err != nil {
		return travelDocumentFile{}, err
	}
	uploadCtx, cancel := context.WithTimeout(ctx, 2*time.Minute)
	defer cancel()
	if err = s.storage.Put(uploadCtx, ticket.StorageRef, u.file.ContentType, u.file.SizeBytes, bytes.NewReader(u.data)); err != nil {
		return travelDocumentFile{}, err
	}
	u.file.storageRef = ticket.StorageRef
	return u.file, nil
}
func (s *server) cleanupTravelDocument(ctx context.Context, ref string) (bool, error) {
	if !s.storage.Configured() {
		return false, errors.New("storage unavailable")
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	var selected string
	var creator int64
	err = tx.QueryRow(ctx, `SELECT storage_ref,creator_id FROM travel_document_file_cleanup
        WHERE next_attempt_at<=NOW() AND ($1='' OR storage_ref=$1) ORDER BY next_attempt_at LIMIT 1 FOR UPDATE SKIP LOCKED`, ref).Scan(&selected, &creator)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if !s.storage.Owns(selected, travelDocumentScope, creator) {
		if _, err = tx.Exec(ctx, "UPDATE travel_document_file_cleanup SET next_attempt_at=NOW()+INTERVAL '1 day' WHERE storage_ref=$1", selected); err != nil {
			return false, err
		}
		if err = tx.Commit(ctx); err != nil {
			return false, err
		}
		return false, errors.New("invalid cleanup ownership")
	}
	if err = s.storage.Delete(ctx, selected); err != nil {
		if _, e := tx.Exec(ctx, "UPDATE travel_document_file_cleanup SET next_attempt_at=NOW()+INTERVAL '5 minutes' WHERE storage_ref=$1", selected); e != nil {
			return false, e
		}
		if e := tx.Commit(ctx); e != nil {
			return false, e
		}
		return false, err
	}
	if _, err = tx.Exec(ctx, "DELETE FROM travel_document_file_cleanup WHERE storage_ref=$1", selected); err != nil {
		return false, err
	}
	if err = tx.Commit(ctx); err != nil {
		return false, err
	}
	return true, nil
}
func (s *server) runTravelDocumentCleanup(ctx context.Context) {
	ticker := time.NewTicker(10 * time.Second)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
			if !s.storage.Configured() {
				continue
			}
			for range 16 {
				jobCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
				ok, err := s.cleanupTravelDocument(jobCtx, "")
				cancel()
				if err != nil {
					log.Printf("travel document cleanup failed: %T", err)
					break
				}
				if !ok {
					break
				}
			}
		}
	}
}
func (s *server) documentSignature(owner, viewer int64, trip, id, ref string, expires int64) []byte {
	mac := hmac.New(sha256.New, []byte("travel-document-access-v1:"+s.jwtSecret))
	fmt.Fprintf(mac, "%d:%d:%s:%s:%s:%d", owner, viewer, trip, id, ref, expires)
	return mac.Sum(nil)
}
func (s *server) documentTicket(owner, viewer int64, trip, id, ref string) string {
	expires := time.Now().Add(travelDocumentTicketTTL).Unix()
	return fmt.Sprintf("?expires=%d&sig=%s", expires, hex.EncodeToString(s.documentSignature(owner, viewer, trip, id, ref, expires)))
}
func (s *server) verifyDocumentTicket(r *http.Request, owner, viewer int64, trip, id, ref string) bool {
	q := r.URL.Query()
	if len(q["expires"]) != 1 || len(q["sig"]) != 1 {
		return false
	}
	expires, err := strconv.ParseInt(q.Get("expires"), 10, 64)
	now := time.Now().Unix()
	if err != nil || expires <= now || expires > now+int64(travelDocumentTicketTTL.Seconds())+1 {
		return false
	}
	v, err := hex.DecodeString(q.Get("sig"))
	return err == nil && hmac.Equal(v, s.documentSignature(owner, viewer, trip, id, ref, expires))
}
func (s *server) downloadTravelDocument(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	w.Header().Set("Cache-Control", "private, no-store")
	w.Header().Set("Referrer-Policy", "no-referrer")
	w.Header().Set("X-Content-Type-Options", "nosniff")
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
	if d.Attachment == nil {
		httpx.Error(w, 404, "attachment not found")
		return
	}
	if !s.verifyDocumentTicket(r, owner, claims.UserID, trip, d.ID, d.Attachment.storageRef) {
		httpx.Error(w, 403, "document download link expired or invalid")
		return
	}
	if err = tx.Commit(r.Context()); err != nil {
		documentAccessError(w, err)
		return
	}
	f := d.Attachment
	if !s.storage.Configured() || !s.storage.Owns(f.storageRef, travelDocumentScope, d.CreatorID) {
		httpx.Error(w, 503, "attachment unavailable")
		return
	}
	response, err := s.storage.Open(r.Context(), f.storageRef, "")
	if err != nil {
		httpx.Error(w, 502, "attachment unavailable")
		return
	}
	defer response.Body.Close()
	w.Header().Set("Content-Type", f.ContentType)
	w.Header().Set("Content-Disposition", mime.FormatMediaType("attachment", map[string]string{"filename": f.Name}))
	w.Header().Set("Content-Length", strconv.FormatInt(f.SizeBytes, 10))
	w.WriteHeader(200)
	if _, err = io.CopyN(w, response.Body, f.SizeBytes); err != nil && r.Context().Err() == nil {
		log.Printf("travel document stream interrupted: %T", err)
	}
}
