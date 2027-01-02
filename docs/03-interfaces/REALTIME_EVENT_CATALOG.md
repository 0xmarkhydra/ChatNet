---
document_id: EVT-CAT-001
title: ChatNet Realtime Event Catalog
version: 1.2.2
status: Draft
owner: Backend Engineering
baseline_commit: 727a882a29aee992ee24a38c762b259b5398bea3
last_updated: 2027-01-01
normative_basis: "RFC 9110"
---

# ChatNet Realtime Event Catalog

## Summary

The Chat SSE endpoint sends update, resync and session-revoked frames. The update frame carries an event type. The session-revoked frame ends the session.

## 1. Scope and audience

Backend publishers and clients consuming GET /api/events. Audio WebSockets have a separate contract.

<a name="5-security-and-delivery-notes"></a>
## 2. Implemented transport

[Chat reads the user Redis Stream](../../backend/cmd/chat/realtime_stream.go) and subscribes to Pub/Sub for transient signals. [Delivery filters](../../backend/cmd/chat/realtime_stream.go#L165) enforce conversation locks, channel visibility, blocks and membership where applicable. Message delivery reloads content for the recipient. Web passes a token in the [EventSource URL](../../frontend/src/app/hooks/useAppRealtime.ts#L471). Redact it from diagnostics.

| Frame | Source | Consumer action |
|---|---|---|
| update | [realtime_stream.go:160](../../backend/cmd/chat/realtime_stream.go#L160) | Dispatch by JSON type. Ignore unsupported types safely. |
| resync | [realtime.go](../../backend/cmd/chat/realtime.go) | Reload the specified scope when the cursor is invalid or outside the window. |
| session-revoked | [realtime.go:112](../../backend/cmd/chat/realtime.go#L112) | Close the stream and discard session state. A connection failure alone does not establish revocation. |

### 27 update types

| Type | Publisher | Minimum handling |
|---|---|---|
| call.created | [calls.go:156](../../backend/cmd/call/calls.go#L156) | Use callId to reconcile the call session. |
| call.e2ee.key-request | [call_e2ee.go:67](../../backend/cmd/call/call_e2ee.go#L67) | Use callId to reconcile the call session. |
| call.e2ee.updated | [call_e2ee.go:158](../../backend/cmd/call/call_e2ee.go#L158) | Use callId to reconcile the call session. |
| call.ended | [call_expiry.go:123](../../backend/cmd/call/call_expiry.go#L123) | Use callId to reconcile the call session. |
| call.reminder | [callback_reminders.go:186](../../backend/cmd/call/callback_reminders.go#L186) | Use callId to reconcile the call session. |
| call.updated | [calls.go:240](../../backend/cmd/call/calls.go#L240) | Use callId to reconcile the call session. |
| category.updated | [categories.go:40](../../backend/cmd/chat/categories.go#L40) | Check viewer scope before applying conversationId. Zero is allowed. |
| contacts.changed | [entity_contacts_sync.go](../../backend/cmd/chat/entity_contacts_sync.go) | Apply the authorized envelope only at the next revision. Otherwise sync. |
| contacts.resync | [entity_contacts_sync.go](../../backend/cmd/chat/entity_contacts_sync.go) | Sync Contacts from the last applied revision. |
| conversation.created | [conversations.go:473](../../backend/cmd/chat/conversations.go#L473) | Check viewer scope before applying conversationId. Zero is allowed. |
| conversation.read | [read_state.go:64](../../backend/cmd/chat/read_state.go#L64) | Check viewer scope before applying conversationId. Zero is allowed. |
| conversation.removed | [groups.go:558](../../backend/cmd/chat/groups.go#L558) | Check viewer scope before applying conversationId. Zero is allowed. |
| conversation.typing | [typing.go:102](../../backend/cmd/chat/typing.go#L102) | Check viewer scope before applying conversationId. Zero is allowed. |
| conversation.updated | [chat_lock.go:464](../../backend/cmd/chat/chat_lock.go#L464) | Check viewer scope before applying conversationId. Zero is allowed. |
| feed.notification.updated | [group_activities.go:525](../../backend/cmd/chat/group_activities.go#L525) | Check viewer scope before applying conversationId. Zero is allowed. |
| friend.updated | [friends.go:222](../../backend/cmd/chat/friends.go#L222) | Check viewer scope before applying conversationId. Zero is allowed. |
| group.activity | [group_activities.go:327](../../backend/cmd/chat/group_activities.go#L327) | Check viewer scope before applying conversationId. Zero is allowed. |
| location.updated | [structured_locations.go:347](../../backend/cmd/chat/structured_locations.go#L347) | Check viewer scope before applying conversationId. Zero is allowed. |
| message | [contact_cards.go:157](../../backend/cmd/chat/contact_cards.go#L157) | Check viewer scope before applying conversationId. Zero is allowed. |
| message.expired | [message_expiry.go:281](../../backend/cmd/chat/message_expiry.go#L281) | Check viewer scope before applying conversationId. Zero is allowed. |
| message.updated | [message_mutations.go:109](../../backend/cmd/chat/message_mutations.go#L109) | Check viewer scope before applying conversationId. Zero is allowed. |
| pins.updated | [message_mutations.go:172](../../backend/cmd/chat/message_mutations.go#L172) | Check viewer scope before applying conversationId. Zero is allowed. |
| presence.changed | [presence.go:66](../../backend/cmd/chat/presence.go#L66) | Type only. Refresh presence. |
| privacy.updated | [moderation.go:151](../../backend/cmd/chat/moderation.go#L151) | Check viewer scope before applying conversationId. Zero is allowed. |
| security.login | [security_history.go:111](../../backend/cmd/auth/security_history.go#L111) | newDevice=true. No conversationId required. |
| travel.updated | [travel_realtime.go:31](../../backend/cmd/feed/travel_realtime.go#L31) | Reload the affected travelScope. |
| trusted-contact.updated | [trusted_contacts.go:182](../../backend/cmd/chat/trusted_contacts.go#L182) | Check viewer scope before applying conversationId. Zero is allowed. |

<a name="3-đề-xuất-proposed"></a>
## 3. Implemented recovery

Resume with `after` set to the last applied stream ID. The server prefers it to Last-Event-ID. The stream retains at most 1,000 events or 24 hours. An invalid or no-longer-retained resume ID produces scope `all`; an initial connection starts at the latest ID and requires the normal initial snapshot. The server rechecks current permissions during replay. A temporary dependency error closes the connection without acknowledging an unprocessed durable frame; a confirmed filtered frame is not delivered. Clients must reconnect from their last applied cursor or reconcile a fresh snapshot when no cursor exists. Typing, presence and call signals are live only; do not assume ordering between transient and durable lanes or exactly-once delivery. Share one connection per tab. See [ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md).

## Verification and limitations

Run `uv run --python 3.12 docs/03-interfaces/verify-asyncapi-payload.py`. Fixtures validate the [minimum payload](realtime.asyncapi.json). Focused isolated PostgreSQL/Redis tests verify replay, terminal frame, recovery, and viewer scope; mobile session/reconnect tests use mocked transport. Full cross-device ordering, production traffic and hosted CI are not certified.

## Change history

- 1.2.2 (2027-01-01) - Reconciled implemented replay and transport recovery with source; no approval or rollout change.

- 1.2.1 (2026-12-31) — Recorded Contacts revision events and recovery contract; no rollout approval.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.1.1 (2026-12-15) — Clarified presence, known-type and future-type payload rules.
- 1.1.0 (2026-12-15) — Added presence and Feed publishers and documented SSE handling.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
