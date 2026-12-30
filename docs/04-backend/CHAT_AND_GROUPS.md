---
document_id: BE-CHAT-001
title: Messaging, Conversations and Groups
version: 1.2.0
status: Draft
owner: Messaging Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Messaging, Conversations and Groups

## Summary

Chat controls membership, delivery, read position and access to history.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/chat/messages.go:263](../../backend/cmd/chat/messages.go#L263).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| Message | editedAt, expiresAt | Conversation and channel | message, message.updated, message.expired | before, after, limit |
| Member | Current authorization | Group roster | conversation.updated, conversation.removed | Roster array, distinct from ID pages |

### Proposed changes

Persist durable delivery work in the write transaction. Reuse clientId. Keep history pagination separate from syncCursor. Typing expires locally. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

## 1.1. Scope

The Chat service owns direct and group conversations, membership, messages, read state, reactions, pins, shared content, search, channels, invites, join requests, group activities, category labels, push subscriptions and realtime delivery.

## 2. Conversation and message model

The base schema defines conversations, conversation_members, messages, message_reactions and message_attachments. The schema and handlers support direct and group conversations, message replies/forwards, edit/delete timestamps, client identifiers and request fingerprints.

Message mutations must be authorized against the conversation and current membership. Duplicate submission and retry behavior should be verified through the existing idempotency tests before client retry policies change.

## 3. Read state and unread summaries

The service exposes conversation list, unread summary, membership list and mark-read operations. Group channel read tracking is added by migration. Client badges and unread totals should use the account-level authoritative summary rather than only the currently loaded page.

## 4. Reactions, pins and shared content

The service exposes message reactions and reaction-user listing, message pin/unpin, conversation pin/unpin, pinned-message listing and shared-content listing. The UI must not imply a mutation succeeded until the server confirms it.

## 5. Group governance and channels

The group domain includes:
- group creation and update;
- member listing, add/remove and role changes;
- group settings;
- invite creation/list/revoke/preview/join;
- join-request listing and review;
- admin audit listing;
- public community listing/join;
- community profile and group avatar;
- channel creation/update/delete, channel read state and notification settings;
- group activities, votes and pins.

Administrative routes must verify the caller's role and membership on the server.

## 6. Conversation categories

The retained feature specification states:
- a user can create up to 50 private categories;
- category names are 1–40 characters and case-insensitively unique;
- a conversation can have at most one category per user;
- category deletion removes classification, not conversation history;
- server-side filtering applies before pagination;
- category updates are private to the owning user and synchronized through SSE.

Recheck categories.go and its tests when changing these limits or semantics. See docs/archive/features/CONVERSATION_CATEGORIES.md for the original feature note.

## 7. Realtime

GET /api/events uses Server-Sent Events. The server emits a generic update event carrying a JSON payload with an internal event type and a separate session-revoked event. Redis Pub/Sub is used internally for per-user delivery.

See [Realtime event catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md). The catalog identifies known event types but is not yet a complete versioned event schema.

## 8. E2EE boundary

The Chat service contains MLS pilot status, event, consent and bootstrap routes. This is an opt-in experimental path, not a blanket encryption guarantee. See [E2EE/MLS status](../06-security/E2EE_MLS_STATUS.md).

## 9. Test references

The Chat service contains tests for categories, communities, contact metadata, conversation history, E2EE MLS, friends, group activities, governance, group security, idempotency, link preview, media access, media relay, moderation, nearby discovery, pins, preferences, privacy, profile, quick search, reactions and unread behavior.

Test file presence does not imply execution for the current baseline. See [Test catalog](../07-quality/TEST_CATALOG.md).

## Additional behavior at this baseline

[Scheduled-message handlers](../../backend/cmd/chat/scheduled_messages_http.go) mount GET/POST for the conversation queue and PATCH/DELETE for individual scheduled items. The [worker](../../backend/cmd/chat/scheduled_messages_worker.go) and [migration](../../backend/internal/database/migrations/019_scheduled_messages.sql) are part of the server implementation. Time-based mutes, manual unread and saved quick replies are represented in [migration 023](../../backend/internal/database/migrations/023_chat_timed_mute.sql). [Redis presence leases](../../backend/cmd/chat/presence.go) are tied to connected Chat streams; [friend list visibility](../../backend/cmd/chat/friends.go) and block state constrain what peers see.

Sources: [Chat routes and message handlers](../../backend/cmd/chat/main.go), [message pinning](../../backend/cmd/chat/pins.go), [shared schema](../../backend/internal/database/schema.sql).

## Verification and limitations

Repeat the same [clientId](../../backend/cmd/chat/message_send.go#L355) after losing an acknowledgement. Verify a single stored message. Test [membership](../../backend/cmd/chat/groups.go#L94) after removal. Runtime tests: NOT RUN.

## Change history

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Reconciled scope with 16071abb.
