package main

import (
	"context"
	"encoding/json"
	"log"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/onesignalx"
)

type callEvent struct {
	Type           string       `json:"type"`
	ConversationID int64        `json:"conversationId"`
	CallID         string       `json:"callId"`
	Call           *callSession `json:"call,omitempty"`
}

func (s *server) publishCallEvent(ctx context.Context, userIDs []int64, eventType string, call callSession) {
	copy := call
	s.publishRawEvent(ctx, userIDs, callEvent{Type: eventType, ConversationID: call.ConversationID, CallID: call.ID, Call: &copy})
}

func (s *server) publishRawEvent(ctx context.Context, userIDs []int64, event callEvent) {
	raw, _ := json.Marshal(event)
	// Keep single-recipient signaling unchanged; bound multi-recipient pipelines.
	if len(userIDs) <= 1 {
		for _, id := range userIDs {
			_ = s.redis.Publish(ctx, authx.UserChannel(id), raw).Err()
		}
		return
	}
	const batchSize = 128
	for start := 0; start < len(userIDs); start += batchSize {
		end := min(start+batchSize, len(userIDs))
		pipe := s.redis.Pipeline()
		for _, id := range userIDs[start:end] {
			pipe.Publish(ctx, authx.UserChannel(id), raw)
		}
		_, _ = pipe.Exec(ctx)
	}
}

func (s *server) sendPushAsync(userIDs []int64, notification onesignalx.Notification) {
	if !s.push.Configured() || len(userIDs) == 0 {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		defer cancel()
		if err := s.push.SendForUsers(ctx, s.db, userIDs, onesignalx.Calls, notification); err != nil {
			log.Printf("call push notification failed: %T", err)
		}
	}()
}
