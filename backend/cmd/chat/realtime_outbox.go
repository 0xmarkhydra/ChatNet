package main

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"math/rand/v2"
	"time"

	"chatnet/internal/redisx"
	"github.com/jackc/pgx/v5"
	"github.com/redis/go-redis/v9"
)

var errOutboxMissingContactRevision = errors.New("missing contact revision")

type realtimeOutboxEvent struct {
	ID             int64
	Key            string
	Type           string
	ConversationID int64
	MessageID      int64
	RemovedUserID  int64
	Recipients     []int64
	CreatedAt      time.Time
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

type outboxConversationPayload struct {
	ConversationID int64  `json:"conversationId"`
	MessageID      int64  `json:"messageId,omitempty"`
	Type           string `json:"type"`
}

type outboxContactPayload struct {
	MessageID int64  `json:"messageId,omitempty"`
	Revision  int64  `json:"revision"`
	Type      string `json:"type"`
}

func forEachOutboxDelivery(event realtimeOutboxEvent, emit func(int64, []byte)) error {
	revisions := make(map[int64]int64, len(event.ContactChanges))
	for _, change := range event.ContactChanges {
		revisions[change.OwnerID] = change.Revision
	}
	messageID := max(0, event.MessageID)
	// Common conversation events are immutable within this publication.
	// Contact revisions are recipient-specific and must never share a payload.
	var common, removed []byte
	for _, userID := range event.Recipients {
		kind := event.Type
		cached := &common
		if userID == event.RemovedUserID {
			kind = "conversation.removed"
			cached = &removed
		}
		if kind == "contact.changed" {
			revision := revisions[userID]
			if revision < 1 {
				return errOutboxMissingContactRevision
			}
			data, err := json.Marshal(outboxContactPayload{MessageID: messageID, Revision: revision, Type: kind})
			if err != nil {
				return err
			}
			emit(userID, data)
			continue
		}
		if *cached == nil {
			data, err := json.Marshal(outboxConversationPayload{ConversationID: event.ConversationID, MessageID: messageID, Type: kind})
			if err != nil {
				return err
			}
			*cached = data
		}
		emit(userID, *cached)
	}
	return nil
}

func (s *server) publishOutboxEvent(ctx context.Context, event realtimeOutboxEvent) error {
	pipe := s.redis.Pipeline()
	if err := forEachOutboxDelivery(event, func(userID int64, data []byte) {
		key := realtimeStreamKey(userID)
		appendRealtimeEvent.Eval(ctx, pipe, []string{key, key + ":outbox:" + event.Key}, data)
	}); err != nil {
		return err
	}
	_, err := pipe.Exec(ctx)
	return err
}

func (s *server) drainRealtimeOutbox(ctx context.Context) (drained bool, resultErr error) {
	var event realtimeOutboxEvent
	headSelected := false
	defer func() {
		if resultErr != nil {
			if headSelected {
				s.outboxDrain.recordFailedHead(event.CreatedAt, time.Now())
			}
			s.outboxDrain.failed.Add(1)
		}
	}()
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return false, err
	}
	defer tx.Rollback(ctx)
	// Serialize publishers to preserve each user's stream order across workers.
	var locked bool
	if err = tx.QueryRow(ctx, "SELECT pg_try_advisory_xact_lock(hashtextextended('chatnet:realtime-outbox',0))").Scan(&locked); err != nil {
		return false, err
	}
	if !locked {
		s.outboxDrain.lockBusy.Add(1)
		return false, nil
	}
	err = tx.QueryRow(ctx, `SELECT id,event_key::text,event_type,conversation_id,message_id,removed_user_id,recipients,contact_changes,created_at
		FROM realtime_outbox ORDER BY id LIMIT 1 FOR UPDATE`).Scan(&event.ID, &event.Key, &event.Type,
		&event.ConversationID, &event.MessageID, &event.RemovedUserID, &event.Recipients, &event.ContactChanges, &event.CreatedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		s.outboxDrain.empty.Add(1)
		return false, nil
	}
	if err != nil {
		return false, err
	}
	headSelected = true
	if err = s.publishOutboxEvent(ctx, event); err != nil {
		return false, err
	}
	if _, err = tx.Exec(ctx, "DELETE FROM realtime_outbox WHERE id=$1", event.ID); err != nil {
		return false, err
	}
	if err := tx.Commit(ctx); err != nil {
		return true, err
	}
	s.outboxDrain.recordCommitted(event.CreatedAt, time.Now())
	return true, nil
}

const (
	realtimeOutboxPollInterval  = 250 * time.Millisecond
	realtimeOutboxMaxRetryDelay = 2 * time.Second
)

// Equal jitter bounds the wait while spreading retries across workers.
func jitterRealtimeOutboxDelay(delay time.Duration) time.Duration {
	lower := max(realtimeOutboxPollInterval, delay/2)
	if lower >= delay {
		return delay
	}
	return lower + time.Duration(rand.Int64N(int64(delay-lower)+1))
}

func waitRealtimeOutboxRetry(ctx context.Context, delay time.Duration) bool {
	timer := time.NewTimer(jitterRealtimeOutboxDelay(delay))
	defer timer.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-timer.C:
		return true
	}
}

func (s *server) runRealtimeOutbox(ctx context.Context) {
	ticker := time.NewTicker(realtimeOutboxPollInterval)
	defer ticker.Stop()
	runRealtimeOutboxLoop(ctx, s.drainRealtimeOutbox, ticker.C, waitRealtimeOutboxRetry)
}

// Back off only on failed drain attempts. The normal polling and 100-row
// batch budget remain unchanged; failed rows are neither dropped nor reordered.
func runRealtimeOutboxLoop(ctx context.Context, drain func(context.Context) (bool, error), ticks <-chan time.Time, wait func(context.Context, time.Duration) bool) {
	var retryDelay time.Duration
	var consecutiveFailures int
	for {
		failed := false
		for i := 0; i < 100 && ctx.Err() == nil; i++ {
			started := time.Now()
			work, cancel := context.WithTimeout(ctx, 10*time.Second)
			drained, err := drain(work)
			cancel()
			if err != nil {
				if ctx.Err() != nil {
					return
				}
				retryDelay = min(max(realtimeOutboxPollInterval, retryDelay*2), realtimeOutboxMaxRetryDelay)
				consecutiveFailures++
				category := "other"
				if errors.Is(err, errOutboxMissingContactRevision) {
					category = "invalid_contact_revision"
				} else if errors.Is(err, context.DeadlineExceeded) {
					category = "timeout"
				} else if errors.Is(err, context.Canceled) {
					category = "canceled"
				}
				log.Printf("realtime outbox: retry category=%s retry_ms=%d consecutive_failures=%d drain_ms=%d",
					category, retryDelay.Milliseconds(), consecutiveFailures, time.Since(started).Milliseconds())
				failed = true
				break
			}
			retryDelay = 0
			consecutiveFailures = 0
			if !drained {
				break
			}
		}
		if failed {
			if !wait(ctx, retryDelay) {
				return
			}
			continue
		}
		select {
		case <-ctx.Done():
			return
		case <-ticks:
		}
	}
}
