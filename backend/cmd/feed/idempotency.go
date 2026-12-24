package main

import (
	"context"
	"crypto/sha256"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"regexp"

	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var feedCreateKeyPattern = regexp.MustCompile(`^[A-Za-z0-9_-]{22,100}$`)

var (
	errFeedReceiptConflict    = errors.New("idempotency key was reused for different content")
	errFeedReceiptUnavailable = errors.New("feed receipt unavailable")
)

// feedCreateReceipt is optional: old clients that omit Idempotency-Key retain
// their existing HTTP and database behavior. Keys are scoped to a signed-in
// account and an operation, including parent Post ID for comments.
type feedCreateReceipt struct {
	userID    int64
	operation string
	key       string
	hash      [sha256.Size]byte
}

// parseFeedCreateReceipt validates a supplied key instead of silently ignoring
// malformed or repeated headers. Hashes the effective, decoded request payload.
func parseFeedCreateReceipt(r *http.Request, userID int64, operation string, payload any) (*feedCreateReceipt, error) {
	values := r.Header.Values("Idempotency-Key")
	if len(values) == 0 {
		return nil, nil
	}
	if len(values) != 1 || !feedCreateKeyPattern.MatchString(values[0]) || userID <= 0 {
		return nil, fmt.Errorf("invalid Idempotency-Key")
	}
	canonical, err := json.Marshal(payload)
	if err != nil {
		return nil, fmt.Errorf("invalid idempotency payload: %w", err)
	}
	return &feedCreateReceipt{
		userID:    userID,
		operation: operation,
		key:       values[0],
		hash:      sha256.Sum256(canonical),
	}, nil
}

// findCommittedFeedCreateReceipt is a read-only fast path so a retry can
// succeed after the original media upload's metadata has expired. It never
// creates a receipt. New requests still reserve within the business tx to
// serialize requests racing before the first transaction commits.
func findCommittedFeedCreateReceipt(ctx context.Context, db *pgxpool.Pool, receipt *feedCreateReceipt) (int64, bool, error) {
	if receipt == nil {
		return 0, false, nil
	}
	var digest []byte
	var resourceID int64
	err := db.QueryRow(ctx, `
		SELECT request_hash,resource_id FROM feed_create_receipts
		WHERE user_id=$1 AND operation=$2 AND idempotency_key=$3`,
		receipt.userID, receipt.operation, receipt.key,
	).Scan(&digest, &resourceID)
	if errors.Is(err, pgx.ErrNoRows) {
		return 0, false, nil
	}
	if err != nil {
		return 0, false, err
	}
	if !equalFeedHash(digest, receipt.hash) {
		return 0, false, errFeedReceiptConflict
	}
	if resourceID <= 0 {
		return 0, false, errFeedReceiptUnavailable
	}
	return resourceID, true, nil
}

// reserveFeedCreateReceipt obtains the DB-level exclusion lock implicitly via
// INSERT .. ON CONFLICT. A concurrent request with the same key waits for the
// first transaction; after it commits, the later caller reads the receipt.
// Receipt insertion and the business write MUST share this tx.
func reserveFeedCreateReceipt(ctx context.Context, tx pgx.Tx, receipt *feedCreateReceipt) (resourceID int64, replay bool, err error) {
	if receipt == nil {
		return 0, false, nil
	}
	var inserted int64
	err = tx.QueryRow(ctx, `
		INSERT INTO feed_create_receipts(user_id,operation,idempotency_key,request_hash)
		VALUES($1,$2,$3,$4)
		ON CONFLICT (user_id,operation,idempotency_key) DO NOTHING
		RETURNING user_id`, receipt.userID, receipt.operation, receipt.key, receipt.hash[:],
	).Scan(&inserted)
	if err == nil {
		return 0, false, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return 0, false, err
	}
	var existingHash []byte
	err = tx.QueryRow(ctx, `
		SELECT request_hash,resource_id
		FROM feed_create_receipts
		WHERE user_id=$1 AND operation=$2 AND idempotency_key=$3`,
		receipt.userID, receipt.operation, receipt.key,
	).Scan(&existingHash, &resourceID)
	if err != nil {
		return 0, false, err
	}
	if !equalFeedHash(existingHash, receipt.hash) {
		return 0, false, errFeedReceiptConflict
	}
	if resourceID <= 0 {
		// Committing an unfinished receipt would violate the transaction
		// contract. Treat any such corrupt row as unavailable, not replayable.
		return 0, false, errFeedReceiptUnavailable
	}
	return resourceID, true, nil
}

func equalFeedHash(actual []byte, expected [sha256.Size]byte) bool {
	if len(actual) != len(expected) {
		return false
	}
	var mismatch byte
	for i := range actual {
		mismatch |= actual[i] ^ expected[i]
	}
	return mismatch == 0
}

// finalizeFeedCreateReceipt must run before the business transaction commits.
func finalizeFeedCreateReceipt(ctx context.Context, tx pgx.Tx, receipt *feedCreateReceipt, resourceID int64) error {
	if receipt == nil {
		return nil
	}
	if resourceID <= 0 {
		return errFeedReceiptUnavailable
	}
	tag, err := tx.Exec(ctx, `
		UPDATE feed_create_receipts SET resource_id=$4
		WHERE user_id=$1 AND operation=$2 AND idempotency_key=$3 AND resource_id=0`,
		receipt.userID, receipt.operation, receipt.key, resourceID,
	)
	if err != nil {
		return err
	}
	if tag.RowsAffected() != 1 {
		return errFeedReceiptUnavailable
	}
	return nil
}

func writeFeedReceiptError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, errFeedReceiptConflict):
		http.Error(w, "idempotency key reused for different request", http.StatusConflict)
	default:
		http.Error(w, "cannot verify idempotency receipt", http.StatusServiceUnavailable)
	}
}

// respondExistingStory regenerates attachment access metadata rather than
// persisting a signed media URL or deleted Story text in idempotency receipts.
// A deleted/expired Story is never recreated by the same key.
func (s *server) respondExistingStory(w http.ResponseWriter, r *http.Request, userID, storyID int64) {
	var item story
	var attachment mediax.Attachment
	err := s.db.QueryRow(r.Context(), `
		SELECT s.id,u.username,u.display_name,COALESCE(s.storage_ref,''),COALESCE(s.original_name,''),
		       COALESCE(s.content_type,''),COALESCE(s.size_bytes,0),s.kind,
		       COALESCE(s.text_content,''),COALESCE(s.text_background,''),s.created_at,s.expires_at,s.music
		FROM stories s JOIN users u ON u.id=s.user_id
		WHERE s.id=$1 AND s.user_id=$2 AND s.expires_at > NOW() AND s.moderation_removed_at IS NULL`,
		storyID, userID,
	).Scan(
		&item.ID, &item.Author, &item.AuthorDisplayName,
		&attachment.StorageRef, &attachment.Name, &attachment.ContentType,
		&attachment.SizeBytes, &attachment.Kind, &item.Text, &item.Background,
		&item.CreatedAt, &item.ExpiresAt, &item.Music,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		httpx.Error(w, http.StatusGone, "original Story has expired or been deleted")
		return
	}
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "cannot read original Story")
		return
	}
	if attachment.Kind != "text" {
		s.signStoryMedia(&attachment, item.ID, userID)
		item.Attachment = &attachment
	}
	httpx.JSON(w, http.StatusCreated, item)
}
