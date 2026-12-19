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
	for _, id := range userIDs {
		_ = s.redis.Publish(ctx, authx.UserChannel(id), raw).Err()
	}
}

func (s *server) sendPushAsync(userIDs []int64, notification onesignalx.Notification) {
	if !s.push.Configured() || len(userIDs) == 0 {
		return
	}
	go func() {
		ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
		defer cancel()
		rows, err := s.db.Query(ctx, `SELECT subscription_id::text FROM push_subscriptions WHERE user_id = ANY($1::bigint[]) ORDER BY updated_at DESC`, userIDs)
		if err != nil {
			return
		}
		defer rows.Close()
		ids := []string{}
		for rows.Next() {
			var id string
			if rows.Scan(&id) == nil && id != "" {
				ids = append(ids, id)
			}
		}
		if err := s.push.SendToSubscriptions(ctx, ids, notification); err != nil {
			log.Printf("call push notification failed: %v", err)
		}
	}()
}
