package main

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"strings"
	"time"

	"chatnet/internal/authx"
	"chatnet/internal/httpx"
	"chatnet/internal/mediax"
	"chatnet/internal/redisx"
)

type realtimeEvent struct {
	ContactRevision   int64         `json:"revision,omitempty"`
	CategoryID        *int64        `json:"categoryId,omitempty"`
	Type              string        `json:"type"`
	ConversationID    int64         `json:"conversationId"`
	Message           *message      `json:"message,omitempty"`
	MessageID         int64         `json:"messageId,omitempty"`
	Conversation      *conversation `json:"conversation,omitempty"`
	ReaderID          int64         `json:"readerId,omitempty"`
	LastReadMessageID int64         `json:"lastReadMessageId,omitempty"`
	SenderID          int64         `json:"senderId,omitempty"`
	DisplayName       string        `json:"displayName,omitempty"`
	Activity          string        `json:"activity,omitempty"`
	ChannelID         int64         `json:"channelId,omitempty"`
}

func (s *server) events(w http.ResponseWriter, r *http.Request) {
	claims, _ := authx.ClaimsFromContext(r.Context())
	flusher, ok := w.(http.Flusher)
	if !ok {
		httpx.Error(w, http.StatusInternalServerError, "streaming unsupported")
		return
	}
	pubsub := s.redis.Subscribe(r.Context(), userChannel(claims.UserID))
	defer pubsub.Close()
	if _, err := pubsub.Receive(r.Context()); err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "realtime unavailable")
		return
	}
	query := r.URL.Query()
	requested, resume := resumeCursor(query.Get("after"), query.Has("after"), r.Header.Get("Last-Event-ID"))
	key := realtimeStreamKey(claims.UserID)
	cursor, resync, err := s.streamCursor(r.Context(), key, requested, resume)
	if err != nil {
		httpx.Error(w, http.StatusServiceUnavailable, "realtime unavailable")
		return
	}
	var nonce [16]byte
	if _, err := rand.Read(nonce[:]); err != nil {
		return
	}
	connection := hex.EncodeToString(nonce[:])
	s.updatePresence(r.Context(), claims.UserID, connection, true)
	defer func() {
		ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
		defer cancel()
		s.updatePresence(ctx, claims.UserID, connection, false)
	}()

	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no")
	fmt.Fprint(w, ": connected\n\n")
	if resync {
		fmt.Fprintf(w, "id: %s\nevent: resync\ndata: {\"scope\":\"all\"}\n\n", cursor)
	}
	flusher.Flush()

	stream := s.readRealtimeStream(r.Context(), key, cursor)
	ch := pubsub.Channel()
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	lastPing := time.Now()
	render := func(payload string) (string, bool, error) {
		return s.renderRealtimeChecked(r.Context(), payload, claims)
	}
	for {
		select {
		case <-r.Context().Done():
			return
		case frame, open := <-stream:
			if !open {
				return
			}
			// A transient render failure ends the stream without acknowledging
			// this frame. A confirmed filtered event may advance the cursor.
			if err := writeReplayFrame(w, frame, render); err != nil {
				return
			}
			cursor = frame.id
			flusher.Flush()
		case item, open := <-ch:
			if !open {
				return
			}
			if item.Payload == authx.SessionRevocationSignal {
				active, err := authx.SessionActiveCached(r.Context(), s.db, s.redis, claims)
				if err != nil {
					return
				}
				if !active {
					fmt.Fprintf(w, "id: %s\nevent: session-revoked\ndata: {}\n\n", cursor)
					flusher.Flush()
					return
				}
				continue
			}
			// Transient signals never enter the replay stream or advance its cursor.
			var event realtimeEvent
			if json.Unmarshal([]byte(item.Payload), &event) != nil ||
				(event.Type != "conversation.typing" && event.Type != "presence.changed" && !strings.HasPrefix(event.Type, "call.")) {
				continue
			}
			if payload, visible := s.renderRealtime(r.Context(), item.Payload, claims); visible {
				fmt.Fprintf(w, "id: %s\nevent: update\ndata: %s\n\n", cursor, payload)
				flusher.Flush()
			}
		case <-ticker.C:
			active, err := authx.SessionActiveCached(r.Context(), s.db, s.redis, claims)
			if err != nil {
				return
			}
			if !active {
				fmt.Fprintf(w, "id: %s\nevent: session-revoked\ndata: {}\n\n", cursor)
				flusher.Flush()
				return
			}
			if time.Since(lastPing) >= 20*time.Second {
				s.updatePresence(r.Context(), claims.UserID, connection, true)
				fmt.Fprint(w, ": ping\n\n")
				flusher.Flush()
				lastPing = time.Now()
			}
		}
	}
}

func (s *server) publishConversationEvent(ctx context.Context, userIDs []int64, event realtimeEvent) {
	if s.redis == nil {
		return
	}
	channelID := event.ChannelID
	if event.Message != nil {
		channelID = event.Message.ChannelID
	} else if event.MessageID > 0 {
		var ok bool
		channelID, ok = s.channelForMessage(ctx, event.MessageID)
		if !ok {
			return
		}
	} else if event.Type == "conversation.read" && event.LastReadMessageID > 0 {
		var ok bool
		channelID, ok = s.channelForMessage(ctx, event.LastReadMessageID)
		if !ok {
			return
		}
	}
	userIDs = s.channelRecipients(ctx, event.ConversationID, channelID, userIDs)
	actorID := int64(0)
	if event.Message != nil {
		actorID = event.Message.SenderID
	}
	if event.Type == "conversation.read" {
		actorID = event.ReaderID
	}
	if event.Type == "conversation.typing" {
		actorID = event.SenderID
	}
	if actorID > 0 {
		visible, err := s.visibleRecipients(ctx, actorID, userIDs)
		if err != nil {
			log.Printf("cannot filter chat event recipients: %v", err)
			return // Fail closed: never broadcast blocked message payloads.
		}
		userIDs = visible
	}
	// Metadata and typing events have no recipient-specific message fields.
	if event.Message == nil && (event.Type == "conversation.created" || event.Type == "conversation.updated" || event.Type == "conversation.typing") && len(userIDs) > 1 {
		data, err := json.Marshal(event)
		if err != nil {
			return
		}
		for start := 0; start < len(userIDs); start += 128 {
			pipe := s.redis.Pipeline()
			for _, userID := range userIDs[start:min(start+128, len(userIDs))] {
				if event.Type == "conversation.typing" {
					pipe.Publish(ctx, userChannel(userID), data)
				} else {
					_ = redisx.PublishRealtime(ctx, pipe, userID, data)
				}
			}
			_, _ = pipe.Exec(ctx)
		}
		return
	}
	for _, userID := range userIDs {
		outgoing := event
		if event.Type == "message.updated" && event.Message != nil {
			// "mine" and blocked-user counts depend on the recipient.
			personalized, err := s.loadMessage(ctx, event.Message.ID, userID)
			if err != nil {
				log.Printf("cannot personalize message update for recipient: %v", err)
				continue
			}
			outgoing.Message = &personalized
		}
		if outgoing.Message != nil {
			// Each recipient receives a distinct, revocable media capability.
			copyMessage := *outgoing.Message
			copyMessage.Attachments = append([]mediax.Attachment(nil), outgoing.Message.Attachments...)
			s.signChatAttachments(ctx, &copyMessage, userID)
			outgoing.Message = &copyMessage
		}
		data, err := json.Marshal(outgoing)
		if err != nil {
			continue
		}
		if event.Type == "message" || event.Type == "conversation.typing" {
			_ = s.redis.Publish(ctx, userChannel(userID), data).Err()
		} else {
			_ = redisx.PublishRealtime(ctx, s.redis, userID, data)
		}
	}
}

func userChannel(userID int64) string {
	return authx.UserChannel(userID)
}

func presenceKey(userID int64) string {
	return fmt.Sprintf("chatnet:presence:%d", userID)
}
