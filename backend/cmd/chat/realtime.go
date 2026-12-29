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
)

type realtimeEvent struct {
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
	pubsub := s.redis.Subscribe(r.Context(), userChannel(claims.UserID))
	defer pubsub.Close()

	w.Header().Set("Content-Type", "text/event-stream")
	w.Header().Set("Cache-Control", "no-cache")
	w.Header().Set("Connection", "keep-alive")
	w.Header().Set("X-Accel-Buffering", "no")
	fmt.Fprint(w, ": connected\n\n")
	flusher.Flush()

	ch := pubsub.Channel()
	ticker := time.NewTicker(5 * time.Second)
	defer ticker.Stop()
	lastPing := time.Now()

	for {
		select {
		case <-r.Context().Done():
			return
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
					fmt.Fprint(w, "event: session-revoked\ndata: {}\n\n")
					flusher.Flush()
					return
				}
				continue
			}
			var event realtimeEvent
			if json.Unmarshal([]byte(item.Payload), &event) != nil {
				continue
			}
			// A locked chat stays silent until this session enters the PIN.
			// Calls still ring, and list changes only name the conversation.
			if event.ConversationID > 0 && !strings.HasPrefix(event.Type, "call.") {
				locked, err := s.conversationLocked(r.Context(), event.ConversationID, claims)
				if err != nil {
					continue
				}
				if locked {
					switch event.Type {
					case "conversation.created", "conversation.updated", "conversation.removed":
						fmt.Fprintf(w, "event: update\ndata: {\"type\":%q,\"conversationId\":%d}\n\n", event.Type, event.ConversationID)
						flusher.Flush()
					}
					continue
				}
			}
			channelID := event.ChannelID
			if event.Message != nil {
				channelID = event.Message.ChannelID
			} else if event.MessageID > 0 {
				var ok bool
				channelID, ok = s.channelForMessage(r.Context(), event.MessageID)
				if !ok {
					continue
				}
			} else if event.Type == "conversation.read" && event.LastReadMessageID > 0 {
				var ok bool
				channelID, ok = s.channelForMessage(r.Context(), event.LastReadMessageID)
				if !ok {
					continue
				}
			}
			if channelID > 0 && !s.groupChannelVisible(r.Context(), event.ConversationID, channelID, claims.UserID) {
				continue
			}
			actorID := int64(0)
			if event.Message != nil {
				actorID = event.Message.SenderID
			}
			if event.Type == "conversation.read" {
				actorID = event.ReaderID
			}
			if actorID > 0 && actorID != claims.UserID {
				blocked, err := s.blockedPair(r.Context(), claims.UserID, actorID)
				if err != nil || blocked {
					continue
				} // Also cover in-flight messages after a block.
			}
			if event.Type == "pins.updated" && !s.isMember(r.Context(), event.ConversationID, claims.UserID) {
				continue
			}
			// Reload in the recipient's privacy scope. C replying to B
			// must not expose B's quoted text or reaction identities to A.
			payload := item.Payload
			if event.Message != nil {
				if !s.isMember(r.Context(), event.ConversationID, claims.UserID) {
					continue
				}
				personalized, err := s.loadMessage(r.Context(), event.Message.ID, claims.UserID)
				if err != nil {
					continue
				}
				event.Message = &personalized
				filtered, err := json.Marshal(event)
				if err != nil {
					continue
				}
				payload = string(filtered)
			}
			fmt.Fprintf(w, "event: update\ndata: %s\n\n", payload)
			flusher.Flush()
		case <-ticker.C:
			active, err := authx.SessionActiveCached(r.Context(), s.db, s.redis, claims)
			if err != nil {
				return // Stream is closed on database outage; never treat it as a revocation.
			}
			if !active {
				fmt.Fprint(w, "event: session-revoked\ndata: {}\n\n")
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
				pipe.Publish(ctx, userChannel(userID), data)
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
		_ = s.redis.Publish(ctx, userChannel(userID), data).Err()
	}
}

func userChannel(userID int64) string {
	return authx.UserChannel(userID)
}

func presenceKey(userID int64) string {
	return fmt.Sprintf("chatnet:presence:%d", userID)
}
