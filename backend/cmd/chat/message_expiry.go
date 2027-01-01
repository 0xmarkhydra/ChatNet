package main

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"log"
	"slices"
	"sort"
	"time"

	"chatnet/internal/mediax"
	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5"
)

func validMessageExpiry(seconds int) bool {
	return seconds == 0 || seconds == 3600 || seconds == 86400 || seconds == 604800
}
func withExpiryFingerprint(base string, seconds int) string {
	if seconds == 0 {
		return base
	}
	digest := sha256.Sum256([]byte(fmt.Sprintf("expires:%d:%s", seconds, base)))
	return hex.EncodeToString(digest[:])
}

func lockExpiryMedia(ctx context.Context, tx pgx.Tx, ref string) error {
	_, err := tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended('chatnet:expiry-media:' || $1::text,0))", ref)
	return err
}

var errExpiredMedia = errors.New("expired attachment cannot be reused")

func checkExpiryMediaRef(ctx context.Context, tx pgx.Tx, ref string) error {
	if err := lockExpiryMedia(ctx, tx, ref); err != nil {
		return err
	}
	var unavailable bool
	if err := tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM expired_message_media WHERE storage_ref=$1 AND state IN ('pending','deleted'))", ref).Scan(&unavailable); err != nil {
		return err
	}
	if unavailable {
		return errExpiredMedia
	}
	return nil
}

func checkExpiryMedia(ctx context.Context, tx pgx.Tx, attachments []mediax.Attachment) error {
	if len(attachments) == 0 {
		return nil
	}
	if len(attachments) == 1 {
		return checkExpiryMediaRef(ctx, tx, attachments[0].StorageRef)
	}
	refs := make([]string, 0, len(attachments))
	for _, a := range attachments {
		refs = append(refs, a.StorageRef)
	}
	sort.Strings(refs)
	refs = slices.Compact(refs)
	if len(refs) >= 3 {
		// Try locks in the same order as the scalar path, stopping at the first
		// contention. The recursive step cannot run until its predecessor succeeds.
		var locked bool
		if err := tx.QueryRow(ctx, `WITH RECURSIVE acquired(pos,locked) AS (
            SELECT 1, pg_try_advisory_xact_lock(hashtextextended('chatnet:expiry-media:' || ($1::text[])[1],0))
            UNION ALL
            SELECT pos+1,pg_try_advisory_xact_lock(hashtextextended('chatnet:expiry-media:' || ($1::text[])[pos+1],0))
            FROM acquired WHERE locked AND pos<cardinality($1::text[])
        ) SELECT bool_and(locked) FROM acquired`, refs).Scan(&locked); err != nil {
			return err
		}
		if locked {
			// Use a separate statement so READ COMMITTED sees writes committed
			// before acquisition of the advisory locks.
			var unavailable bool
			if err := tx.QueryRow(ctx, `SELECT EXISTS(SELECT 1 FROM expired_message_media
                WHERE storage_ref=ANY($1::text[]) AND state IN ('pending','deleted'))`, refs).Scan(&unavailable); err != nil {
				return err
			}
			if unavailable {
				return errExpiredMedia
			}
			return nil
		}
		// Contention keeps the old early-rejection order; no later lock was acquired.
	}
	for _, ref := range refs {
		if err := checkExpiryMediaRef(ctx, tx, ref); err != nil {
			return err
		}
	}
	return nil
}

func enqueueExpiredMedia(ctx context.Context, tx pgx.Tx, id, owner int64) error {
	_, err := tx.Exec(ctx, `INSERT INTO expired_message_media(storage_ref,owner_id)
 SELECT DISTINCT storage_ref,$2::bigint FROM message_attachments WHERE message_id=$1 ORDER BY storage_ref
 ON CONFLICT(storage_ref) DO UPDATE SET state='pending',owner_id=EXCLUDED.owner_id
 WHERE expired_message_media.state='shared'`, id, owner)
	return err
}

// Logical expiry is enforced by active_chat_messages before this worker runs.
// Keep only the immutable retry/ordering metadata, never the message body.
func purgeClaimedMessage(ctx context.Context, tx pgx.Tx, id, owner int64) error {
	if err := enqueueExpiredMedia(ctx, tx, id, owner); err != nil {
		return err
	}
	for _, q := range []string{"DELETE FROM message_pins WHERE message_id=$1", "DELETE FROM message_attachments WHERE message_id=$1", "DELETE FROM message_translations WHERE message_id=$1", "DELETE FROM message_reactions WHERE message_id=$1", "DELETE FROM message_structured_data WHERE message_id=$1"} {
		if _, err := tx.Exec(ctx, q, id); err != nil {
			return err
		}
	}
	_, err := tx.Exec(ctx, `UPDATE messages SET text='',deleted_at=COALESCE(deleted_at,NOW()),edited_at=NULL,reply_to_message_id=NULL,reply_to_story_id=NULL,saved_source_id=NULL,expiry_purged_at=NOW() WHERE id=$1`, id)
	return err
}

func (s *server) purgeOneExpiredMessage(ctx context.Context) (bool, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	var id, owner int64
	err = tx.QueryRow(ctx, `SELECT id,user_id FROM messages WHERE expires_at<=statement_timestamp() AND expiry_purged_at IS NULL ORDER BY expires_at,id FOR UPDATE SKIP LOCKED LIMIT 1`).Scan(&id, &owner)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if err = purgeClaimedMessage(ctx, tx, id, owner); err != nil {
		return false, err
	}
	return true, tx.Commit(ctx)
}

// A nonzero count with an error means commit was attempted; do not retry this
// window immediately because the commit outcome may be uncertain.
func (s *server) purgeExpiredMessages(ctx context.Context, limit int) (int, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return 0, err
	}
	defer tx.Rollback(ctx)
	rows, err := tx.Query(ctx, `SELECT id,user_id FROM messages WHERE expires_at<=statement_timestamp() AND expiry_purged_at IS NULL ORDER BY expires_at,id FOR UPDATE SKIP LOCKED LIMIT $1`, limit)
	if err != nil {
		return 0, err
	}
	if !rows.Next() {
		err = rows.Err()
		rows.Close()
		return 0, err
	}
	var firstID, firstOwner int64
	if err = rows.Scan(&firstID, &firstOwner); err != nil {
		rows.Close()
		return 0, err
	}
	// Avoid array work for the common single-row window.
	var ids, owners []int64
	for rows.Next() {
		var id, owner int64
		if err = rows.Scan(&id, &owner); err != nil {
			rows.Close()
			return 0, err
		}
		if ids == nil {
			ids = append(make([]int64, 0, limit), firstID)
			owners = append(make([]int64, 0, limit), firstOwner)
		}
		ids = append(ids, id)
		owners = append(owners, owner)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return 0, err
	}
	if len(ids) == 0 {
		if err = purgeClaimedMessage(ctx, tx, firstID, firstOwner); err != nil {
			return 0, err
		}
		return 1, tx.Commit(ctx)
	}
	// Preserve the earliest claimed message as the winner for duplicate refs.
	// Queue entries must exist before attachments are removed.
	_, err = tx.Exec(ctx, `INSERT INTO expired_message_media(storage_ref,owner_id)
 SELECT DISTINCT ON (a.storage_ref) a.storage_ref,v.owner_id
 FROM unnest($1::bigint[],$2::bigint[]) WITH ORDINALITY v(id,owner_id,ord)
 JOIN message_attachments a ON a.message_id=v.id ORDER BY a.storage_ref,v.ord
 ON CONFLICT(storage_ref) DO UPDATE SET state='pending',owner_id=EXCLUDED.owner_id
 WHERE expired_message_media.state='shared'`, ids, owners)
	if err != nil {
		return 0, err
	}
	for _, q := range []string{"DELETE FROM message_pins WHERE message_id=ANY($1::bigint[])", "DELETE FROM message_attachments WHERE message_id=ANY($1::bigint[])", "DELETE FROM message_translations WHERE message_id=ANY($1::bigint[])", "DELETE FROM message_reactions WHERE message_id=ANY($1::bigint[])", "DELETE FROM message_structured_data WHERE message_id=ANY($1::bigint[])"} {
		if _, err = tx.Exec(ctx, q, ids); err != nil {
			return 0, err
		}
	}
	if _, err = tx.Exec(ctx, `UPDATE messages SET text='',deleted_at=COALESCE(deleted_at,NOW()),edited_at=NULL,reply_to_message_id=NULL,reply_to_story_id=NULL,saved_source_id=NULL,expiry_purged_at=NOW() WHERE id=ANY($1::bigint[])`, ids); err != nil {
		return 0, err
	}
	return len(ids), tx.Commit(ctx)
}

// If a bulk statement fails before commit, keep the previous per-message
// retry boundary so an invalid row cannot undo already processed predecessors.
func (s *server) purgeExpiryWindow(ctx context.Context) {
	op, cancel := context.WithTimeout(ctx, 5*time.Second)
	count, err := s.purgeExpiredMessages(op, 32)
	cancel()
	if err == nil {
		return
	}
	log.Printf("message expiry purge batch failed: %T", err)
	if count != 0 || ctx.Err() != nil {
		return
	}
	for range 32 {
		op, cancel := context.WithTimeout(ctx, 5*time.Second)
		done, err := s.purgeOneExpiredMessage(op)
		cancel()
		if err != nil {
			log.Printf("message expiry worker failed: %T", err)
			return
		}
		if !done {
			return
		}
	}
}

// The durable notification marker survives a worker restart between scrub and
// publish. A duplicate expiry event is safe; offline clients also filter expiresAt.
func (s *server) notifyOneExpiredMessage(ctx context.Context) (bool, error) {
	if s.redis == nil {
		return false, errors.New("realtime unavailable")
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	var id, room, owner, channel int64
	err = tx.QueryRow(ctx, `SELECT id,conversation_id,user_id,COALESCE(channel_id,0) FROM messages WHERE expiry_purged_at IS NOT NULL AND expiry_notified_at IS NULL ORDER BY id FOR UPDATE SKIP LOCKED LIMIT 1`).Scan(&id, &room, &owner, &channel)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	// A failed recipient lookup must never be treated as an empty successful broadcast.
	rows, err := tx.Query(ctx, `SELECT cm.user_id FROM conversation_members cm
        WHERE cm.conversation_id=$1 AND ($3::bigint=0 OR chat_channel_visible($1,$3,cm.user_id))
        AND NOT EXISTS (SELECT 1 FROM user_blocks b WHERE
          (b.blocker_id=$2 AND b.blocked_id=cm.user_id) OR (b.blocked_id=$2 AND b.blocker_id=cm.user_id))`, room, owner, channel)
	if err != nil {
		return false, err
	}
	recipients := []int64{}
	for rows.Next() {
		var user int64
		if err = rows.Scan(&user); err != nil {
			rows.Close()
			return false, err
		}
		recipients = append(recipients, user)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return false, err
	}
	raw, _ := json.Marshal(realtimeEvent{Type: "message.expired", ConversationID: room, MessageID: id})
	if len(recipients) == 1 {
		if err = redisx.PublishRealtime(ctx, s.redis, recipients[0], raw); err != nil {
			return false, err
		}
	} else {
		// Retry the marker if any bounded batch fails; already published events are idempotent.
		const batchSize = 128
		for start := 0; start < len(recipients); start += batchSize {
			pipe := s.redis.Pipeline()
			for _, user := range recipients[start:min(start+batchSize, len(recipients))] {
				if err = redisx.PublishRealtime(ctx, pipe, user, raw); err != nil {
					return false, err
				}
			}
			if _, err = pipe.Exec(ctx); err != nil {
				return false, err
			}
		}
	}
	if _, err = tx.Exec(ctx, "UPDATE messages SET expiry_notified_at=NOW() WHERE id=$1", id); err != nil {
		return false, err
	}
	return true, tx.Commit(ctx)
}

// S3 deletion is idempotent. Only the sender's own chat object can be removed;
// a shared reference must survive. A tombstone prevents reusing a deleted ref.
func (s *server) deleteOneExpiredMedia(ctx context.Context) (bool, error) {
	if s.storage == nil || !s.storage.Configured() {
		return false, nil
	}
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	var ref string
	var owner int64
	err = tx.QueryRow(ctx, "SELECT storage_ref,owner_id FROM expired_message_media WHERE state='pending' ORDER BY created_at,storage_ref FOR UPDATE SKIP LOCKED LIMIT 1").Scan(&ref, &owner)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if err = lockExpiryMedia(ctx, tx, ref); err != nil {
		return false, err
	}
	var referenced bool
	if err = tx.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM message_attachments WHERE storage_ref=$1)", ref).Scan(&referenced); err != nil {
		return false, err
	}
	state := "shared"
	if !referenced {
		state = "unowned"
		if s.storage.Owns(ref, "chat", owner) {
			if err = s.storage.Delete(ctx, ref); err != nil {
				return false, errors.New("expired media deletion failed")
			}
			state = "deleted"
		}
	}
	if _, err = tx.Exec(ctx, "UPDATE expired_message_media SET state=$2 WHERE storage_ref=$1", ref, state); err != nil {
		return false, err
	}
	return true, tx.Commit(ctx)
}
func (s *server) runMessageExpiry(ctx context.Context) {
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
		s.purgeExpiryWindow(ctx)
		for _, work := range []func(context.Context) (bool, error){s.notifyOneExpiredMessage, s.deleteOneExpiredMedia} {
			for range 32 {
				op, cancel := context.WithTimeout(ctx, 5*time.Second)
				done, err := work(op)
				cancel()
				if err != nil {
					log.Printf("message expiry worker failed: %T", err)
					break
				}
				if !done {
					break
				}
			}
		}
	}
}
func withForwardSourceFingerprint(base string, sourceID *int64) string {
	if sourceID == nil {
		return base
	}
	digest := sha256.Sum256([]byte(fmt.Sprintf("forward-source:%d:%s", *sourceID, base)))
	return hex.EncodeToString(digest[:])
}

// A forward that names its source is a server-side copy of an accessible
// ordinary message; the client cannot change its text or files.
// Never copy any message with a configured TTL, even while it remains visible.
func (s *server) loadForwardSource(ctx context.Context, tx pgx.Tx, sourceID, viewer int64, unlocked bool, destinationChannel int64) (string, string, []mediax.Attachment, error) {
	var text, kind string
	err := tx.QueryRow(ctx, `SELECT m.text,m.kind FROM active_chat_messages m
 JOIN conversations c ON c.id=m.conversation_id
 JOIN conversation_members cm ON cm.conversation_id=c.id AND cm.user_id=$2
 WHERE m.id=$1 AND m.deleted_at IS NULL AND m.expires_at IS NULL AND m.kind IN ('text','sticker','sticker_vi')
 AND m.id>cm.cleared_through_message_id AND (cm.locked_at IS NULL OR $3::boolean)
 AND (c.saved_owner_id IS NULL OR c.saved_owner_id=$2)
 AND chat_channel_visible(m.conversation_id,m.channel_id,$2) AND (COALESCE(m.channel_id,0)=$4 OR NOT EXISTS(SELECT 1 FROM group_channels gc WHERE gc.id=m.channel_id AND gc.private))
 AND NOT EXISTS(SELECT 1 FROM user_blocks b WHERE (b.blocker_id=$2 AND b.blocked_id=m.user_id) OR (b.blocked_id=$2 AND b.blocker_id=m.user_id))
 AND (c.type<>'direct' OR NOT EXISTS(SELECT 1 FROM conversation_members peer JOIN user_blocks b ON
 (b.blocker_id=$2 AND b.blocked_id=peer.user_id) OR (b.blocked_id=$2 AND b.blocker_id=peer.user_id)
 WHERE peer.conversation_id=c.id AND peer.user_id<>$2))
 FOR SHARE OF m,cm`, sourceID, viewer, unlocked, destinationChannel).Scan(&text, &kind)
	if err != nil {
		return "", "", nil, err
	}
	rows, err := tx.Query(ctx, "SELECT storage_ref,original_name,content_type,size_bytes,kind FROM message_attachments WHERE message_id=$1 ORDER BY position,id FOR SHARE", sourceID)
	if err != nil {
		return "", "", nil, err
	}
	defer rows.Close()
	attachments := []mediax.Attachment{}
	for rows.Next() {
		var a mediax.Attachment
		if err = rows.Scan(&a.StorageRef, &a.Name, &a.ContentType, &a.SizeBytes, &a.Kind); err != nil {
			return "", "", nil, err
		}
		attachments = append(attachments, a)
	}
	return text, kind, attachments, rows.Err()
}
