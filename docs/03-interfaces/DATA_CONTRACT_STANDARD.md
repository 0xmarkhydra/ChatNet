---
document_id: API-DATA-001
title: Normalized data contract standard
version: 0.2.0
status: Approved
owner: API Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "IETF RFC 9110; OpenAPI Specification 3.2.1; ADR-0007, ADR-0008, ADR-0009"
---

# Normalized data contract standard

## Summary

New routes return data in the `has` / `object` / `changes` / `removed` / `meta` envelope. The server decides authorization, validation, persistence, idempotency and conflicts. The client keeps a per-session store that is only a projection. This document supersedes [`DATA_STANDARDS.md`](../archive/engineering/DATA_STANDARDS.md) and [`ENTITY_DATA_BA.md`](../archive/engineering/ENTITY_DATA_BA.md) (merged from PR #633). Where they differ, this document wins. The underlying decision is [ADR-0007](../09-decisions/0007-normalized-entity-contract.md).

## 1. Scope and audience

Applies to new HTTP routes, new SSE events, and the `EntityStore`/`EntityClient` SDK on Web, PWA and Flutter. It does not apply retroactively to existing routes. Audience: backend engineers, client engineers, QA, API reviewers.

MUST, SHOULD and MAY in capitals follow RFC 2119/8174.

## 2. Implementation status

| Item | Status | Evidence |
|---|---|---|
| `httpx.EntityList` builds `has` + `object` | Experimental/Pilot, merged from PR #633 | `backend/internal/httpx/entities.go` |
| `GET /api/v1/entities/friends`, `GET /api/v1/entities/friends/requests` | Experimental/Pilot. Full snapshot, no version, no pagination. | `backend/cmd/chat/main.go:115`, `:124`; Gateway `backend/cmd/gateway/main.go` |
| `EntityStore`, `EntityClient` (TS, Dart) | Experimental/Pilot. Unit tests exist. No screen uses the store yet. | `frontend/src/shared/api/entityStore.ts`, `mobile/lib/core/api/entity_store.dart` |
| `schema`, list `revision`, `state`, `sync` | Proposed. The SDK does not read them. | — |
| Cursor deltas, `304`, SSE resume | Proposed | [ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md) |

**Correction to the drafts.** The draft `DATA_STANDARDS.md` describes negotiation with `Accept: application/json; profile=entities-v1` on `GET /api/friends`. The final PR commit uses separate `/api/v1/entities/*` routes. This standard adopts separate routes as the only mechanism.

## 3. Envelope

```json
{
  "schema": "chatnet.entities.v1",
  "has": { "friendConnections:friends": [2, 1] },
  "object": { "friendConnections": { "1": { "id": 1, "version": 4 }, "2": { "id": 2, "version": 7 } } },
  "changes": { "friendConnections:recent": { "prepend": [2] } },
  "removed": { "friendConnections": [{ "id": 9, "version": 8, "reason": "deleted" }] },
  "meta": { "nextCursor": "opaque", "hasMore": true, "syncCursor": "opaque", "revisions": { "friendConnections:friends": 19, "friendConnections:recent": 20 } }
}
```

Rules:

1. A response MUST contain at least one of `has`, `object`, `changes`, `removed`.
2. `schema` MUST be present on new routes. Incompatible structural changes bump the schema version.
3. `has` maps a `kind:list` key to an array of unique, ordered IDs, scoped by account, viewer and query. A missing key means unknown. An empty array means loaded and empty. This is the shape SDK v1 accepts (`frontend/src/shared/api/entityStore.ts:81`, `mobile/lib/core/api/entity_store.dart:91`).
4. List revisions travel in `meta.revisions` (`kind:list` → integer), so the `has` and `changes` shapes stay compatible with SDK v1. A revision increases monotonically per list. The client MUST drop a `has` replacement or a `changes` delta whose revision is lower than the one it holds. Pages appended within one paginated snapshot carry that snapshot's revision; they are accepted by cursor and generation (section 6), not rejected for having an equal revision. Snapshots without a revision rely on the adapter-side generation only. Reading `meta.revisions` needs an SDK upgrade; SDK v1 ignores it.
5. `object` is `kind -> id -> object`. Each object is a full replacement with an `id` that matches its key and a positive `version`. Partial patches never go into `object`.
6. Objects reference other objects by ID (`authorId`, `conversationId`). No nesting.
7. `changes` supports `append`, `prepend`, `remove`, exactly one operation per list (SDK v1 rejects more, `entityStore.ts:84`). A reorder sends a fresh `has`. A response never sends both `has` and `changes` for the same key. Deltas for lists that are not loaded are ignored.
8. `removed` is a tombstone. `reason` is `deleted` or `revoked`. Removing an ID from a list does not delete the object. Versions less than or equal to the tombstone are ignored.
9. Access revocation (`revoked`) MUST remove related projections from every list and cache, including on disk. A late content event never restores access. Restoring access needs a new server response after an authorization check.
10. `meta` holds opaque pagination and sync data. Clients never parse cursors.
11. `state` (optional) holds short-lived state with `expiresAt`. It has no version and is not persisted.

## 4. Data classification

| Layer | Location | Examples | Versioning |
|---|---|---|---|
| Global object | `object.user`, `object.post` | Display name, avatar, post body | Object `version` |
| Viewer-specific relationship object | `object.friendConnections` | Friendship state, nickname, mutual-friend count | Its own `version`, never merged into `user` |
| List | `has` | Friends, messages in a conversation, feed | `revision` |
| Short-lived state | `state` | Online, typing, upload progress | TTL |
| Sync | `meta.syncCursor`, SSE `id` | Position in the event stream | `syncCursor` |

For the current `friendConnections`, `id` is the `users.id` of the other party. The key is only meaningful within the viewing account.

## 5. HTTP contract

| Operation | HTTP | Success | Requirements |
|---|---|---|---|
| List | `GET` | `200` + `meta` | Capped `limit`, `cursor`, stable order ([ADR-0009](../09-decisions/0009-cursor-pagination-standard.md)) |
| One object | `GET /resources/{id}` | `200` | Hide existence with `404` when policy requires |
| Many objects | `POST /resources/batch` | `200` | Capped ID count, de-duplicated, per-ID authorization |
| Create | `POST` | `201` + `Location` | Validation, transaction, `Idempotency-Key` for retryable writes |
| Update | `PATCH` | `200` | Field allowlist. `If-Match` or `version` when conflict-sensitive. An absent field means unchanged; `null` clears only nullable fields. |
| Delete | `DELETE` | `204` or tombstone | Distinguish removal from a list from object deletion |
| Conditional reread | `GET` + `If-None-Match` | `304` | Proposed. Only when the route sends a version-based `ETag`. |

Current errors are `{"error":"<message>"}` (`backend/internal/httpx/httpx.go:40–41`). **Proposed:** new routes add sibling fields without changing the `error` string, so existing decoders keep working: `{"error":"<message>","code":"<CODE>","requestId":"..."}`. Codes are defined in the [ERROR_CATALOG](ERROR_CATALOG.md) before use; none is defined yet. Status codes: `401` session, `403` authorization, `404` missing or not visible, `409` conflict, `412` stale version, `422` invalid data, `429` rate limit, `5xx` server failure. Messages are safe for users and contain no secrets.

## 6. Client rules

1. One store per authenticated session. Logout, account switch or loss of access MUST dispose the store, cancel pending requests and drop callbacks from the old session.
2. `applyResponse()` is the only path for REST, SSE and offline reconciliation. It applies atomically. Malformed data or references to unknown IDs apply nothing.
3. Objects without a `version` MUST NOT enter the live store. Unversioned snapshots use `readSnapshot` and a cache keyed by session and query, replaced whole while the generation is current.
4. Each load carries a generation. Refresh, filter change or sort change invalidates the old generation. Responses from an old generation are dropped.
5. Missing objects: fetch in bounded batches. The UI shows a not-yet-loaded state and never invents data.
6. Bound the in-memory working set. SDK v1 copies maps and scans every loaded list on each commit. Measure the cost before using it for long histories.
7. Mutations: create a mutation ID; apply optimistically only when safe; send `Idempotency-Key` and the expected version; on `409`/`412` reload or report the conflict; on timeout keep the change unconfirmed and reconcile before retrying. Reuse the existing chat outbox (`frontend/src/features/chat/lib/chatOutbox.ts`).

## 7. Special data

- Uploads use a separate binary or presigned contract. Bytes never go into `object`.
- Search returns ranked IDs plus objects.
- Presence and typing are short-lived, expiring events.
- E2EE payloads stay opaque.
- UI translation keys stay separate from user content.
- Auth tokens, export streams, redirects, aggregate counts and webhooks keep their own contracts and are not forced into entities.

## 8. Required record for each new route

Owner, method, path, auth scope, input limits, response examples, pagination, error codes, retry policy, event ordering, legacy fallback, rollback. Record them in [OpenAPI](openapi.json) before merge.

## 9. Verification and limits

Each new contract MUST have tests for:

- Valid envelopes and legacy-route compatibility.
- Malformed, duplicate and missing IDs or objects.
- Stale versions, tombstones, stale revisions, out-of-order events.
- The applicable `401/403/404/409/412/422/429/5xx` codes.
- Cursor and authorization scope. Duplicate writes and writes with unknown outcome.
- Account switch and late responses.
- The same fixtures for Go, TypeScript and Dart.

Limits: this document describes the target contract. Most items are Proposed. No load measurements exist yet.

## Change history

- 0.2.0 (2026-12-30) — Approved by delegation of the project owner together with ADR-0007 to ADR-0009. Implementation status of each item is unchanged.
- 0.1.2 (2026-12-30) — Cross-review fixes: list revisions moved to `meta.revisions` to keep SDK v1 compatibility; revision rule separated from pagination; error envelope marked Proposed and made additive.
- 0.1.1 (2026-12-30) — Translated to English. Status updated after the PR #633 merge.
- 0.1.0 (2026-12-30) — Merged the draft `ENTITY_DATA_BA.md` and `DATA_STANDARDS.md` from PR #633. Fixed the conflicts in envelope, route mechanism, transport and revocation tombstones.
