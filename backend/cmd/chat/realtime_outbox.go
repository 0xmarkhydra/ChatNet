package main

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"time"

	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

type realtimeOutboxEvent struct {
	ID             int64
	Key            string
	Type           string
	ConversationID int64
	MessageID      int64
	RemovedUserID  int64
	Recipients     []int64
	ContactChanges []struct {
		OwnerID  int64 `json:"ownerId"`
		Revision int64 `json:"revision"`
	}
}

// Redis deduplicates each delivery if the worker stops before deleting its row.
var appendRealtimeEvent = redis.NewScript(`
local existing = redis.call('GET', KEYS[2])
if existing then return existing end
local id = redis.call('XADD', KEYS[1], 'MAXLEN', '=', 1000, '*', 'data', ARGV[1])
local now = redis.call('TIME')
local cutoff = (tonumber(now[1]) * 1000 + math.floor(tonumber(now[2]) / 1000) - 86400000) .. '-0'
redis.call('XTRIM', KEYS[1], 'MINID', '=', cutoff)
redis.call('PEXPIRE', KEYS[1], 86400000)
redis.call('SET', KEYS[2], id, 'PX', 172800000)
return id
`)

func realtimeStreamKey(userID int64) string {
	return redisx.RealtimeStreamKey(userID)
}

func (s *server) publishOutboxEvent(ctx context.Context, event realtimeOutboxEvent) error {
	pipe := s.redis.Pipeline()
	revisions := make(map[int64]int64, len(event.ContactChanges))
	for _, change := range event.ContactChanges {
		revisions[change.OwnerID] = change.Revision
	}
	for _, userID := range event.Recipients {
		kind := event.Type
		if userID == event.RemovedUserID {
			kind = "conversation.removed"
		}
		payload := map[string]any{"type": kind, "conversationId": event.ConversationID}
		if kind == "contact.changed" {
			if revisions[userID] < 1 {
				return errors.New("missing contact revision")
			}
			payload = map[string]any{"type": kind, "revision": revisions[userID]}
		}
		if event.MessageID > 0 {
			payload["messageId"] = event.MessageID
		}
		data, err := json.Marshal(payload)
		if err != nil {
			return err
		}
		key := realtimeStreamKey(userID)
		appendRealtimeEvent.Eval(ctx, pipe, []string{key, key + ":outbox:" + event.Key}, data)
	}
	_, err := pipe.Exec(ctx)
	return err
}

func (s *server) drainRealtimeOutbox(ctx context.Context) (bool, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	// Serialize publishers to preserve each user's stream order across workers.
	var locked bool
	if err = tx.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock(hashtextextended('chatnet:realtime-outbox',0))").Scan(&locked); err != nil || !locked {
		return false, err
	}
	var event realtimeOutboxEvent
	err = tx.QueryRow(ctx, `SELECT id,event_key::text,event_type,conversation_id,message_id,removed_user_id,recipients,contact_changes
		FROM realtime_outbox ORDER BY id LIMIT 1 FOR UPDATE`).Scan(&event.ID, &event.Key, &event.Type,
		&event.ConversationID, &event.MessageID, &event.RemovedUserID, &event.Recipients, &event.ContactChanges)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if err = s.publishOutboxEvent(ctx, event); err != nil {
		return false, err
	}
	if _, err = tx.Exec(ctx, "DELETE FROM realtime_outbox WHERE id=$1", event.ID); err != nil {
		return false, err
	}
	return true, tx.Commit(ctx)
}

func (s *server) runRealtimeOutbox(ctx context.Context) {
	ticker := time.NewTicker(250 * time.Millisecond)
	defer ticker.Stop()
	for {
		for i := 0; i < 100 && ctx.Err() == nil; i++ {
			work, cancel := context.WithTimeout(ctx, 10*time.Second)
			drained, err := s.drainRealtimeOutbox(work)
			cancel()
			if err != nil {
				if ctx.Err() == nil {
					log.Printf("realtime outbox: %v", err)
				}
				break
			}
			if !drained {
				break
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
