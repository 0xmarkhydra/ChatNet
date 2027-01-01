package main

import (
	"context"
	"encoding/json"
	"fmt"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"github.com/redis/go-redis/v9"
)

type realtimeFrame struct {
	id      string
	payload string
	resync  bool
}

func parseStreamID(id string) (uint64, bool) {
	timestamp, sequence, ok := strings.Cut(id, "-")
	if !ok {
		return 0, false
	}
	millis, err := strconv.ParseUint(timestamp, 10, 64)
	if err != nil || strconv.FormatUint(millis, 10) != timestamp {
		return 0, false
	}
	seq, err := strconv.ParseUint(sequence, 10, 64)
	if err != nil || strconv.FormatUint(seq, 10) != sequence {
		return 0, false
	}
	return millis, true
}

// The replay window is strictly less than 24 hours, using one clock snapshot.
func realtimeCursorInWindow(id string, nowMillis int64) bool {
	millis, ok := parseStreamID(id)
	return ok && id != "0-0" && nowMillis >= 0 &&
		millis <= uint64(nowMillis) && uint64(nowMillis)-millis < uint64((24*time.Hour)/time.Millisecond)
}

func resumeCursor(query string, present bool, lastEventID string) (string, bool) {
	if present {
		return query, true
	}
	return lastEventID, lastEventID != ""
}

func (s *server) latestStreamID(ctx context.Context, key string) (string, error) {
	rows, err := s.redis.XRevRangeN(ctx, key, "+", "-", 1).Result()
	if err != nil {
		return "", err
	}
	if len(rows) == 0 {
		return "0-0", nil
	}
	return rows[0].ID, nil
}

func (s *server) streamCursor(ctx context.Context, key, requested string, resume bool) (string, bool, error) {
	if !resume {
		id, err := s.latestStreamID(ctx, key)
		return id, false, err
	}
	if realtimeCursorInWindow(requested, time.Now().UnixMilli()) {
		rows, err := s.redis.XRangeN(ctx, key, requested, requested, 1).Result()
		if err != nil {
			return "", false, err
		}
		if len(rows) == 1 {
			return requested, false, nil
		}
	}
	id, err := s.latestStreamID(ctx, key)
	return id, true, err
}

func (s *server) readRealtimeStream(ctx context.Context, key, cursor string) <-chan realtimeFrame {
	frames := make(chan realtimeFrame)
	go func() {
		defer close(frames)
		send := func(frame realtimeFrame) bool {
			select {
			case frames <- frame:
				return true
			case <-ctx.Done():
				return false
			}
		}
		for ctx.Err() == nil {
			streams, err := s.redis.XRead(ctx, &redis.XReadArgs{
				Streams: []string{key, cursor}, Count: 100, Block: 2 * time.Second,
			}).Result()
			if err == redis.Nil {
				continue
			}
			if err != nil {
				return
			}
			// A slow reader can fall behind the retention window while connected.
			if cursor != "0-0" {
				previous, err := s.redis.XRangeN(ctx, key, cursor, cursor, 1).Result()
				if err != nil {
					return
				}
				if len(previous) == 0 {
					cursor, err = s.latestStreamID(ctx, key)
					if err != nil || !send(realtimeFrame{id: cursor, resync: true}) {
						return
					}
					continue
				}
			}
			for _, stream := range streams {
				for _, item := range stream.Messages {
					payload, ok := item.Values["data"].(string)
					if !ok || !send(realtimeFrame{id: item.ID, payload: payload}) {
						return
					}
					cursor = item.ID
				}
			}
		}
	}()
	return frames
}

// Replay uses current permissions and current message projections.
func (s *server) renderRealtime(ctx context.Context, payload string, claims *authx.Claims) (string, bool) {
	var event realtimeEvent
	if json.Unmarshal([]byte(payload), &event) != nil {
		return "", false
	}
	if event.Type == "contact.changed" {
		// Resolve private contact data only after checking the current viewer's access.
		return s.renderContactChange(ctx, claims.UserID, event.ContactRevision)
	}
	if event.Type == "conversation.removed" {
		return fmt.Sprintf(`{"type":"conversation.removed","conversationId":%d}`, event.ConversationID), true
	}
	if event.ConversationID > 0 && !strings.HasPrefix(event.Type, "call.") {
		if !s.isMember(ctx, event.ConversationID, claims.UserID) {
			return "", false
		}
		locked, err := s.conversationLocked(ctx, event.ConversationID, claims)
		if err != nil {
			return "", false
		}
		if locked {
			switch event.Type {
			case "conversation.created", "conversation.updated":
				return fmt.Sprintf(`{"type":%q,"conversationId":%d}`, event.Type, event.ConversationID), true
			default:
				return "", false
			}
		}
	}
	if event.Message == nil && event.MessageID > 0 && (event.Type == "message" || event.Type == "message.updated") {
		message, err := s.loadMessage(ctx, event.MessageID, claims.UserID)
		if err != nil {
			return "", false
		}
		event.Message = &message
	}
	channelID := event.ChannelID
	if event.Message != nil {
		channelID = event.Message.ChannelID
	} else if event.MessageID > 0 || event.Type == "conversation.read" && event.LastReadMessageID > 0 {
		id := event.MessageID
		if id == 0 {
			id = event.LastReadMessageID
		}
		var ok bool
		channelID, ok = s.channelForMessage(ctx, id)
		if !ok {
			return "", false
		}
	}
	if channelID > 0 && !s.groupChannelVisible(ctx, event.ConversationID, channelID, claims.UserID) {
		return "", false
	}
	actor := int64(0)
	if event.Message != nil {
		actor = event.Message.SenderID
	}
	if event.Type == "conversation.read" {
		actor = event.ReaderID
	}
	if event.Type == "conversation.typing" {
		actor = event.SenderID
	}
	if actor > 0 && actor != claims.UserID {
		blocked, err := s.blockedPair(ctx, claims.UserID, actor)
		if err != nil || blocked {
			return "", false
		}
	}
	if event.Message != nil {
		if !s.isMember(ctx, event.ConversationID, claims.UserID) {
			return "", false
		}
		message, err := s.loadMessage(ctx, event.Message.ID, claims.UserID)
		if err != nil {
			return "", false
		}
		event.Message = &message
		data, err := json.Marshal(event)
		return string(data), err == nil
	}
	return payload, true
}
