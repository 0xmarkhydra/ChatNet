package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"slices"
	"testing"
)

// Independent pre-optimization encoding, kept as the byte-for-byte oracle.
func baselineOutboxDeliveries(event realtimeOutboxEvent, emit func(int64, []byte)) error {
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
				return errOutboxMissingContactRevision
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
		emit(userID, data)
	}
	return nil
}

func outboxFanoutFixture(kind string, n int, removed bool) realtimeOutboxEvent {
	event := realtimeOutboxEvent{Type: kind, ConversationID: 725, MessageID: 12}
	for i := 0; i < n; i++ {
		id := int64(i + 1)
		event.Recipients = append(event.Recipients, id)
		if kind == "contact.changed" {
			event.ContactChanges = append(event.ContactChanges, struct {
				OwnerID  int64 `json:"ownerId"`
				Revision int64 `json:"revision"`
			}{id, id + 7})
		}
	}
	if removed && n > 0 {
		event.RemovedUserID = event.Recipients[n/2]
	}
	return event
}

func TestOutboxFanoutPayloadParity(t *testing.T) {
	type delivery struct {
		id   int64
		data []byte
	}
	collect := func(event realtimeOutboxEvent, encode func(realtimeOutboxEvent, func(int64, []byte)) error) ([]delivery, error) {
		var deliveries []delivery
		err := encode(event, func(id int64, data []byte) { deliveries = append(deliveries, delivery{id, bytes.Clone(data)}) })
		return deliveries, err
	}
	for _, kind := range []string{"message", "friend.updated", "contact.changed", "conversation.removed", "unicode-é"} {
		for _, n := range []int{0, 1, 2, 10, 100, 1000} {
			for _, removed := range []bool{false, true} {
				for _, messageID := range []int64{0, -1, 99} {
					event := outboxFanoutFixture(kind, n, removed)
					event.MessageID = messageID
					if n > 1 {
						event.Recipients = append(event.Recipients, event.Recipients[0])
					}
					want, wantErr := collect(event, baselineOutboxDeliveries)
					got, gotErr := collect(event, forEachOutboxDelivery)
					if !errors.Is(gotErr, wantErr) || !slices.EqualFunc(got, want, func(a, b delivery) bool { return a.id == b.id && bytes.Equal(a.data, b.data) }) {
						t.Fatalf("kind=%s n=%d removed=%t message=%d parity mismatch", kind, n, removed, messageID)
					}
				}
			}
		}
	}
	event := outboxFanoutFixture("contact.changed", 3, false)
	event.ContactChanges = event.ContactChanges[:2]
	want, wantErr := collect(event, baselineOutboxDeliveries)
	got, gotErr := collect(event, forEachOutboxDelivery)
	if !errors.Is(gotErr, errOutboxMissingContactRevision) || !errors.Is(wantErr, errOutboxMissingContactRevision) || !slices.EqualFunc(got, want, func(a, b delivery) bool { return a.id == b.id && bytes.Equal(a.data, b.data) }) {
		t.Fatal("missing revision parity")
	}
}

var outboxBenchSink int

func BenchmarkOutboxFanoutEncoding(b *testing.B) {
	for _, kind := range []string{"message", "contact.changed"} {
		for _, n := range []int{1, 10, 100, 1000} {
			event := outboxFanoutFixture(kind, n, kind == "message" && n > 1)
			for _, arm := range []struct {
				name   string
				encode func(realtimeOutboxEvent, func(int64, []byte)) error
			}{{"baseline", baselineOutboxDeliveries}, {"candidate", forEachOutboxDelivery}} {
				b.Run(fmt.Sprintf("%s/%d/%s", kind, n, arm.name), func(b *testing.B) {
					b.ReportAllocs()
					for b.Loop() {
						total := 0
						if err := arm.encode(event, func(_ int64, data []byte) { total += len(data) }); err != nil {
							b.Fatal(err)
						}
						outboxBenchSink = total
					}
				})
			}
		}
	}
}
