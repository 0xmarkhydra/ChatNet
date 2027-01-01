---
document_id: ARC-DATA-001
title: ChatNet data architecture
version: 2.0.3
status: Draft
owner: Data and Backend Engineering
baseline_commit: c0a73e51710db95f4b95f40bd2726fa0fcf22ec3
last_updated: 2027-01-01
normative_basis: "ISO/IEC/IEEE 42010:2022; ADR-0007, ADR-0008, ADR-0009"
---

# ChatNet data architecture

## Summary

PostgreSQL holds the authoritative records. Redis serves short-lived state, realtime and rate limiting. Object storage holds media. Clients keep only a per-session projection. The target client data model is Has / Object / State / Sync ([ADR-0007](../09-decisions/0007-normalized-entity-contract.md)). The source implements record versions for selected entities, resumable SSE backed by Redis Streams, a transactional outbox and a Contacts-specific normalized pilot. Legacy endpoints and feature-local lists remain; generalized entity synchronization and uniform pagination are not complete.

## 1. Scope and audience

Describes the data stores, relational domains, client data model, versioning and sync. Table and migration details are in the [database schema](../04-backend/DATABASE_SCHEMA.md) and [migrations](../04-backend/DATABASE_MIGRATIONS.md). Audience: backend engineers, client engineers, architecture reviewers.

## 2. Store responsibilities

| Store | Role | Data |
|---|---|---|
| PostgreSQL | Primary durable store | Accounts, sessions, conversations, messages, social graph, feed, calls, marketplace, travel |
| Redis | Short-lived coordination and realtime | Presence, transient Pub/Sub signals, capped Redis Streams, cache, rate limits |
| S3-compatible object storage | Media | Images, video, audio, files |
| Client storage | Local state | Session, drafts, message outbox, settings. Web uses `localStorage` and IndexedDB for E2EE keys. Flutter uses platform secure storage for selected client state (`mobile/lib/api.dart`, `mobile/pubspec.yaml`); this does not mean a durable normalized entity database exists. |
| LiveKit | Realtime media plane | Call rooms and media sessions; not a system of record |

## 3. Relational domains

At this baseline, the migration directory contains 113 tracked SQL files, including migrations 108–111. The existing ownership scanner recognizes 143 distinct schema table declarations across `schema.sql` and those migrations; 141 have recognized runtime access and two require ownership review. These are static source counts, not the live database inventory. See the [database schema](../04-backend/DATABASE_SCHEMA.md) and [ownership rules](SERVICE_DATA_OWNERSHIP.md).

| Domain | Main tables in the base schema |
|---|---|
| Identity and sessions | `users`, `auth_sessions` |
| Conversations and membership | `conversations`, `conversation_members` |
| Social graph and safety | `friend_connections`, `user_blocks`, `user_reports`, `friend_request_events`, `friend_contact_metadata` |
| Messaging | `messages`, `message_reactions`, `message_attachments` |
| Feed and moderation | `posts`, `post_mentions`, `saved_posts`, `feed_reports`, `feed_moderators`, `post_attachments`, `stories`, `post_likes`, `comments`, `feed_create_receipts` |
| Preferences and translation | `user_preferences`, `message_translations` |
| Push | `push_subscriptions` |
| Calls | `call_sessions`, `call_participants` |
| Marketplace | `market_products`, `market_cart_items`, `market_orders`, `market_order_items` |

Table ownership per service and cross-service access are in [SERVICE_DATA_OWNERSHIP](SERVICE_DATA_OWNERSHIP.md).

```mermaid
erDiagram
    USERS ||--o{ CONVERSATION_MEMBERS : participates
    CONVERSATIONS ||--o{ CONVERSATION_MEMBERS : contains
    CONVERSATIONS ||--o{ MESSAGES : holds
    USERS ||--o{ MESSAGES : sends
    MESSAGES ||--o{ MESSAGE_ATTACHMENTS : includes
    USERS ||--o{ FRIEND_CONNECTIONS : "user_low / user_high"
    USERS ||--o{ POSTS : writes
    POSTS ||--o{ COMMENTS : has
```

Simplified diagram. Foreign keys and `ON DELETE` rules in `schema.sql` and the migrations are the source of truth.

<a id="4-mô-hình-dữ-liệu-client"></a>
## 4. Client data model

### 4.1 Current state

| Aspect | Current state | Evidence |
|---|---|---|
| Response shape | Arrays of nested objects. User data repeats in every element. | `backend/cmd/chat/messages.go:221` returns `username`, `display_name` per message |
| Objects mixed with relationships | Friends join `users` with `friend_connections`; `updatedAt` comes from the relationship | `backend/cmd/chat/friend_store.go:56–63` |
| Web store | Feature-local arrays coexist with a session-scoped entity store for the Contacts pilot. | `frontend/src/shared/context/EntityStoreContext.tsx`, `frontend/src/features/contacts/hooks/useContactData.ts` |
| Flutter store | Riverpod plus session-scoped entity store and Contacts adapter; other features retain legacy repositories. | `mobile/lib/features/contacts/state/entity_store_providers.dart`, `mobile/lib/features/contacts/data/live_contacts_repository.dart` |
| Normalized SDK | TypeScript and Dart implement atomic envelopes, generation and revision checks. Contacts is a feature-flagged pilot with versioned objects and presence TTL; legacy friends snapshots and batch user route coexist. | `frontend/src/shared/api/entityStore.ts`, `mobile/lib/core/api/entity_store.dart`, `backend/cmd/chat/entity_contacts.go`, `backend/cmd/chat/entity_users.go`, `backend/cmd/chat/entity_contacts_sync.go` |

### 4.2 Target model

| Layer | Content | Versioning |
|---|---|---|
| Has | Ordered ID lists per query and viewer | List `revision` |
| Object | Data by type and ID. Global objects stay separate from viewer-specific relationship objects. | Object `version` |
| State | Presence, typing, upload progress | TTL, no version |
| Sync | Pagination cursors, event-stream cursors, mutation results | `syncCursor`, `nextCursor` |

The envelope and its rules are in the [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md).

## 5. Versioning, ordering and sync

| Foundation | Current state | Target |
|---|---|---|
| Record versions | Migration 108 adds positive BIGINT versions to `users`, `posts`, `comments`, `conversations`, `messages`, `friend_connections`; migration 110 adds contact metadata version and page indexes. Per-viewer Contact revisions are in migration 111. Older domain versions remain, including the equality-only UUID for `profile_notes`. Presence of a column does not imply every API returns a versioned object. | A `version BIGINT` column on tables with concurrent edits, incremented in the same transaction. `updated_at` stays a business field, not a sync cursor. |
| Event order | Durable event classes use Redis Streams and the PostgreSQL outbox (`migrations/109_realtime_outbox.sql`, `backend/cmd/chat/realtime_outbox.go`). SSE supports explicit resume cursor and resync (`backend/cmd/chat/realtime.go`, `realtime_stream.go`); transient Pub/Sub remains. Failure/replay and client application guarantees still require verification. | Redis Streams + transactional outbox per event class ([ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md)) |
| Pagination | Legacy offset/before/after routes coexist with cursor pages; Contacts pilot uses an opaque scoped cursor with a stable order (`backend/cmd/chat/entity_contacts.go`, `entity_contacts_sync.go`). Uniform migration is incomplete. | Opaque keyset cursors ([ADR-0009](../09-decisions/0009-cursor-pagination-standard.md)) |
| HTTP caching | Contacts and Travel offline implement conditional rereads (`backend/cmd/chat/entity_contacts.go`, `entity_contacts_sync.go`, `backend/cmd/feed/travel_offline.go`). Not every entity response is cacheable. | Version-based `ETag` on entity routes, returning `304` |
| Idempotency | Feed uses `Idempotency-Key` (`backend/cmd/feed/idempotency.go`). Messages use `client_id`. | `Idempotency-Key` on every retryable write |

## 6. Redis and short-lived state

The `redisx` and `ratelimit` packages provide Redis access and rate limiting. Chat uses Redis for presence and per-user event fan-out. Short-lived state MUST NOT replace durable authorization records such as identity, group membership or blocks. Key names, TTLs and payloads need their own inventory before they count as a stable contract.

## 7. Media lifecycle

Media uses a private object store, presigned uploads, relay and authenticated reads. Access tickets expire. Already-signed URLs and bytes already transferred cannot be recalled. See [media access control](../06-security/MEDIA_ACCESS_CONTROL.md). Distributed peer storage is a proposal only.

## 8. Data protection requirements

1. Never store secrets or provider keys in business tables.
2. Media buckets are private, with no public ACLs.
3. Restrict access to personal data and message metadata by role and purpose.
4. Client caches are keyed by session and viewer. Account A's cache is never used for account B. Clear on logout or loss of access.
5. Define retention and deletion per domain before any production-readiness claim.
6. Backups, replicas and object versions follow the same privacy policy.
7. Never claim E2EE for data stored in plaintext or only relayed by the backend.

## 9. Open decisions

- Data retention and account deletion policy.
- Backup frequency, RPO, RTO, restore verification.
- Redis durability and recovery targets, especially when Streams are used.
- Measure effective SSE retention and outbox delivery/recovery for the event classes in ADR-0008 (the approved retention cap is 1,000 events or 24 hours).
- Data allowed offline on Web/PWA (IndexedDB) and Flutter (SQLite).
- Lifecycle of E2EE ciphertext and key packages for multi-device and groups.
- Ledger design before Point/Coin or real money.

## 10. Verification and limits

Current-state claims are source observations at the stated baseline. Static ownership and migration wiring tests, client entity tests and focused outbox scheduling tests passed; coverage of the target model is partial. The independent PostgreSQL/Redis fixture, restore and production load measurements were not run for this review. Production readiness, physical grants and general platform-wide synchronization are not inferred from source or pilot tests.

## Change history

- 2.0.3 (2027-01-01) — Updated draft implementation facts for entity versions, Contacts pilot, outbox, SSE and source ownership inventory; target requirements and approved ADRs unchanged.

- 2.0.2 (2026-12-30) — Added `profile_notes` UUID version.
- 2.0.1 (2026-12-30) — Translated to English. Updated after the PR #633 merge and corrected the list of tables with a `version` column.
- 2.0.0 (2026-12-30) — Rewritten for baseline `5e23db61`. Added the client data model (section 4) and versioning and sync (section 5). Linked ADR-0007 to ADR-0009.
- 1.0.1 (2026-12-15) — Reconciled architecture and security evidence at `16071abb`.
- 1.0.0 (2026-11-19) — Normalized content and reconciled with the baseline.
