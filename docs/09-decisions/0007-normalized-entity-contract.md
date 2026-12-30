---
document_id: ADR-0007
title: Normalized data contract — Has, Object, State, Sync
version: 0.2.0
status: Approved
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Normalized data contract — Has, Object, State, Sync

**Record type:** decision. **Decision status:** Accepted on 2026-12-30 by delegation of the project owner.

## Context

The same user, message or post appears on many screens. Today each API returns its own nested data and each client feature keeps its own copy. Example: every message carries the sender's `username` and `display_name` (`backend/cmd/chat/messages.go:221`, `:310`). The friend list joins `users` profiles with `friend_connections` relationships, but `updatedAt` comes from the relationship (`backend/cmd/chat/friend_store.go:56–63`). A user renaming themselves does not change the version of the friend row.

The project owner proposed the Has + Object model for Backend, Web, PWA and Flutter. PR #633 (merged into the documentation branch at `a868c2c7`) added two draft documents, the TypeScript and Dart `EntityStore`/`EntityClient` SDK, and two snapshot routes, `/api/v1/entities/friends` and `/api/v1/entities/friends/requests`. The two drafts describe two different envelopes. See the [review report](../archive/engineering/ENTITY_DATA_ARCHITECTURE_REVIEW.md) and the [upgrade proposal](../archive/engineering/ARCHITECTURE_AND_DOCS_UPGRADE_PROPOSAL.md).

## Decision

1. Client data has four layers. **Has**: ordered ID lists and relationships for one query. **Object**: data by type and ID. **State**: short-lived state with a TTL. **Sync**: versions, revisions and cursors.
2. The standard envelope builds on the PR #633 SDK shape: `has`, `object`, `changes`, `removed`, `meta`. Add `schema` (contract version) and per-list revisions in `meta.revisions`, which keeps the `has`/`changes` shapes accepted by SDK v1. `state` and `sync` are optional. Details are in the [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md).
3. IDs are positive JavaScript-safe integers (1..9007199254740991). One endpoint never mixes ID types. Moving to string IDs needs its own ADR.
4. Three version concepts stay separate. `version` belongs to an object. `revision` belongs to a list or relationship. `syncCursor` belongs to an event stream. `updated_at` stays a business field and is not a sync cursor, because two transactions can commit out of timestamp order.
5. Viewer-specific data (nickname, friendship state, mutual-friend count, visibility) never goes into the global `user` object. It is a separate relationship object or lives in `has`.
6. A client store belongs to one authenticated session. Logout, account switch or loss of access disposes the store before new data renders.
7. Objects without a `version` do not enter the live store. Unversioned snapshots go through `readSnapshot` and a cache keyed by session and query, replaced whole, with a generation check.
8. New routes are additive. Existing routes keep their status codes and bodies until an approved deprecation plan exists.
9. The current realtime transport is SSE ([ADR-0002](0002-sse-realtime-delivery.md)). The drafts mention WebSocket; WebSocket is only a future option and needs its own ADR.

## Options considered

| Option | Why it is not the base |
|---|---|
| Draft BA envelope (`schema`, `objects`, `state`, `sync`, IDs like `user:2`) | No code reads it. Changing the ID type affects every client. |
| Keep the current nested arrays | Does not solve duplication or stale data across screens. |
| GraphQL or an off-the-shelf cache library | Adds a large dependency. No measurement shows it is needed. |

## Consequences

- Changing the envelope does not reduce load by itself. Sample measurement in the PR review: 100 friends, snapshot 1,379 bytes gzip versus 919 bytes for the legacy array. Load drops only with `version` + `304`/delta and realtime events that carry enough data ([ADR-0008](0008-realtime-resume-and-outbox.md)).
- The backend needs `version` columns on tables with concurrent edits. Core tables have none today. Four tables use `version BIGINT`: `travel_trip_stages`, `travel_expenses`, `travel_trip_budgets`, `trusted_contacts` (`backend/internal/database/migrations/033_travel_journal.sql:11`, `066_travel_expenses.sql:12`, `:34`, `071_trusted_contacts.sql:12`). `profile_notes.version` is a UUID used for equality checks only (`003_profile_notes.sql:5`); it cannot order versions.
- Messages and posts carry only `authorId` on new routes. A batch route that loads user objects with per-ID authorization is needed.
- Every new route needs complete OpenAPI and shared fixtures for Go, TypeScript and Dart.

## Evidence

- PR #633 (merged): `backend/internal/httpx/entities.go`, `frontend/src/shared/api/entityStore.ts`, `mobile/lib/core/api/entity_store.dart`.
- Snapshot routes: `backend/cmd/chat/main.go:115`, `:124` (merged into the documentation branch at `a868c2c7`).

## Review triggers

Measurements on Contacts show no gain in bytes transferred, request count or render count. String IDs are needed. The realtime transport changes.

## Change history

- 0.2.0 (2026-12-30) — Accepted by delegation of the project owner. No change to the decision text.
- 0.1.2 (2026-12-30) — Cross-review fixes: revisions in `meta.revisions`; added `profile_notes` UUID version.
- 0.1.1 (2026-12-30) — Translated to English. Updated evidence after the PR #633 merge and corrected the list of tables with a `version` column.
- 0.1.0 (2026-12-30) — First proposal, merging the draft BA, the draft DATA_STANDARDS and the cross-review results.
