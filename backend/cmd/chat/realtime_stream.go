package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"strconv"
	"strings"
	"time"

	"chatnet/internal/authx"
	"github.com/jackc/pgx/v5"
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
	if err == nil {
		s.sseResync.initialResumeReset.Add(1)
	}
	return id, true, err
}

func (s *server) readRealtimeStream(ctx context.Context, key, cursor string) <-chan realtimeFrame {
	// Long blocking reads get their own Redis pool; short commands retain the regular client.
	reader := s.streamReader
	if reader == nil {
		reader = s.redis
	}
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
			streams, err := reader.XRead(ctx, &redis.XReadArgs{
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
					if err != nil {
						return
					}
					s.sseResync.connectedTrim.Add(1)
					if !send(realtimeFrame{id: cursor, resync: true}) {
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

// Ephemeral events may be dropped on lookup failure; durable replay must retry.
func (s *server) renderRealtime(ctx context.Context, payload string, claims *authx.Claims) (string, bool) {
	rendered, visible, err := s.renderRealtimeChecked(ctx, payload, claims)
	return rendered, err == nil && visible
}

func writeReplayFrame(w io.Writer, frame realtimeFrame, render func(string) (string, bool, error)) error {
	if frame.resync {
		_, err := fmt.Fprintf(w, "id: %s\nevent: resync\ndata: {\"scope\":\"all\"}\n\n", frame.id)
		return err
	}
	payload, visible, err := render(frame.payload)
	if err != nil || !visible {
		return err
	}
	_, err = fmt.Fprintf(w, "id: %s\nevent: update\ndata: %s\n\n", frame.id, payload)
	return err
}

// Replay uses current permissions and current message projections.
func (s *server) renderRealtimeChecked(ctx context.Context, payload string, claims *authx.Claims) (string, bool, error) {
	var event realtimeEvent
	if json.Unmarshal([]byte(payload), &event) != nil {
		return "", false, nil
	}
	if event.Type == "contact.changed" {
		// Resolve private contact data only after checking the current viewer's access.
		return s.renderContactChange(ctx, claims.UserID, event.ContactRevision)
	}
	if event.Type == "conversation.removed" {
		return fmt.Sprintf(`{"type":"conversation.removed","conversationId":%d}`, event.ConversationID), true, nil
	}
	if event.ConversationID > 0 && !strings.HasPrefix(event.Type, "call.") {
		member, err := s.memberExists(ctx, event.ConversationID, claims.UserID)
		if err != nil || !member {
			return "", false, err
		}
		locked, err := s.conversationLocked(ctx, event.ConversationID, claims)
		if err != nil {
			return "", false, err
		}
		if locked {
			switch event.Type {
			case "conversation.created", "conversation.updated":
				return fmt.Sprintf(`{"type":%q,"conversationId":%d}`, event.Type, event.ConversationID), true, nil
			default:
				return "", false, nil
			}
		}
	}
	if event.Message == nil && event.MessageID > 0 && (event.Type == "message" || event.Type == "message.updated") {
		// This preliminary row is replaced by the full projection after access checks.
		message, err := s.loadMessageRecord(ctx, event.MessageID, claims.UserID)
		if err == nil && message.ExpiresAt != nil && !time.Now().Before(*message.ExpiresAt) {
			err = pgx.ErrNoRows
		}
		if errors.Is(err, pgx.ErrNoRows) {
			return "", false, nil
		}
		if err != nil {
			return "", false, err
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
		var err error
		channelID, err = s.channelForMessageResult(ctx, id)
		if errors.Is(err, pgx.ErrNoRows) {
			return "", false, nil
		}
		if err != nil {
			return "", false, err
		}
	}
	if channelID > 0 {
		visible, err := channelVisibleResult(ctx, s.db, event.ConversationID, channelID, claims.UserID)
		if err != nil || !visible {
			return "", false, err
		}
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
			return "", false, err
		}
	}
	if event.Message != nil {
		member, err := s.memberExists(ctx, event.ConversationID, claims.UserID)
		if err != nil || !member {
			return "", false, err
		}
		message, err := s.loadMessage(ctx, event.Message.ID, claims.UserID)
		if errors.Is(err, pgx.ErrNoRows) {
			return "", false, nil
		}
		if err != nil {
			return "", false, err
		}
		event.Message = &message
		data, err := json.Marshal(event)
		return string(data), err == nil, err
	}
	return payload, true, nil
}
