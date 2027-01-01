# ChatNet API and data standard

> **Superseded (2026-12-30).** Thay bằng [DATA_CONTRACT_STANDARD](../../03-interfaces/DATA_CONTRACT_STANDARD.md) và [ADR-0007](../../09-decisions/0007-normalized-entity-contract.md). Giữ lại làm bằng chứng của PR #633. Khi khác nhau, tài liệu thay thế thắng.


Status: v1 draft. New endpoints and adapters follow this contract. Existing endpoints stay readable during migration. Breaking response needs versioning, rollout, consumer verification.

## Scope

Covers REST, WebSocket, client SDK, normalized state, cache, offline writes, uploads and access-controlled data. Server stays authoritative for auth, authorization, validation, persistence, idempotency and conflict decisions.

## Entity response

```json
{
  "has": { "friendConnections:friends": [2, 1] },
  "object": { "friendConnections": { "1": { "id": 1, "version": 4 }, "2": { "id": 2, "version": 7 } } },
  "changes": { "friendConnections:recent": { "prepend": [2] } },
  "removed": { "friendConnections": [{ "id": 9, "version": 8 }] },
  "meta": { "nextCursor": "opaque", "hasMore": true, "syncCursor": "opaque" }
}
```

- `has` stores ordered unique IDs. Key is `kind:list`, scoped by account, tenant, viewer and query.
- `object` stores `kind -> id -> object`. References use IDs, never copied objects.
- `changes` supports `append`, `prepend`, `remove`. Use exactly one operation per list. For reorder send a fresh `has` snapshot. Never send both `has` and `changes` for the same key. Deltas for unloaded lists are ignored.
- `removed` carries tombstone version. Removing membership does not delete object.
- `meta` carries opaque pagination/sync data. Client never parses cursors.
- IDs are positive safe integers (1..9007199254740991). UUIDs and larger identifiers stay on existing adapters until a separate string-ID profile ships.
- `version` is monotonically increasing and required for mutation/realtime payloads.
- Unversioned objects do not enter live normalized store.

For compatibility, list endpoints may return existing arrays. Clients accept both during migration. Request entity format with `Accept: application/json; profile=entities-v1` or `?format=entities-v1`; server authorizes before projection.

## Rollout and limits

- Implemented: Go `httpx.EntityList` on GET /api/friends and /api/friends/requests. Both are complete **unversioned snapshots**: only has and object, type friendConnections, list friends or requests. Existing session, blocking, presence and mutual count projection run first. Web Contacts/Profile and Flutter ContactsRepository opt into friends. Other consumers keep arrays. Rollback: stop negotiating the profile.
- Use `readSnapshot` for these projections. Never invent a revision from current time or overwrite a global user with a relationship. Empty list means loaded and empty; absent means unknown. Legacy errors stay on existing decoders.
- Implemented separately: in-memory EntityStore and EntityClient for versioned APIs. Bind one client per resource to a shared session store and an authenticated adapter (action, input). The adapter maps actions to supported routes, checks status, validates domain fields and returns decoded success envelopes. No generic endpoint is implied. Keep authorization, paging, persistence, retry, deduplication and ordering in existing feature owners. The following requirements apply when migrating each feature; the SDK does not implement those policies automatically.
- Live envelopes require at least one of has/object/changes/removed. Each object is a complete replacement with matching numeric id and positive safe-integer version; never feed partial patches directly. Omission in PATCH means unchanged, explicit null clears only nullable fields. Treat nested data as immutable. A list may refer to known or supplied rows only. Unknown references reject the entire commit: fetch missing IDs in batch and replay or reload. Versions at or below current row or tombstone are ignored. Do not reuse deleted IDs.
- Store.getMany preserves input order including missing slots. Store.watch notifies after a whole commit; use selectors for narrow subscriptions. Dispose on session change, cancel pending requests and isolate old callbacks. Only load bounded working sets: v1 copies maps and checks all loaded lists per commit. Measure cost before adopting for long histories.

## HTTP contract

| Operation | HTTP | Success | Required behavior |
|---|---|---|---|
| `getList` | `GET` | `200` entity response + `meta` | bounded limit, cursor, stable order |
| `get` | `GET /resources/{id}` | `200` object response | hide existence with `404` where policy requires |
| `getMany` | `POST /resources/batch` | `200` entity response | bounded, deduplicated IDs, per-ID access filtering |
| `create` | `POST` | `201` response + `Location` | validate, transaction, idempotency for retryable writes |
| `update` | `PATCH` | `200` response | allowlisted fields, `If-Match`/version when conflict-sensitive |
| `remove` | `DELETE` | `204` or tombstone response | distinguish membership removal from entity deletion |
| `remote` | SDK force refresh | same as `get*` | never bypass auth/cache policy |
| `sync` | `POST /sync` or WebSocket | `200` delta | opaque cursor; resync on gap/expired cursor |

Writes need risk-appropriate idempotency. Client never retries ambiguous writes unless server contract makes it safe. `401` session recovery, `403` authorization, `404` missing/inaccessible, `409` conflict, `412` stale version, `422` validation, `429` rate limit, `5xx` server failure.

```json
{ "error": { "code": "POST_NOT_FOUND", "message": "Post not found", "requestId": "..." } }
```

Messages are safe for users; secrets, tokens and provider details never appear.

## SDK contract

One store per authenticated session. Logout, account or tenant switch, or authorization loss disposes it before new data renders.

```ts
sdk.entity.getList(query)
sdk.entity.get(id)
sdk.entity.getMany(ids)
sdk.entity.remote(action, input)
sdk.entity.create(data)
sdk.entity.update(id, data)
sdk.entity.remove(id)
sdk.entity.sync(cursor)
const unsubscribe = sdk.entity.store.watch(onChange)
sdk.entity.store.get(kind, id)
sdk.entity.store.getList(key)
unsubscribe()
```

Web uses `EntityStore`/`EntityClient` in `frontend/src/shared/api/entityStore.ts`. Flutter uses matching classes in `mobile/lib/core/api/entity_store.dart`. Both validate IDs, list uniqueness, object completeness, version order and tombstones. `applyResponse()` is the only path for REST, WebSocket and offline reconciliation.

Reads deduplicate by session/resource/query and batch missing objects. Selectors preserve `has` order and expose missing-object state; never invent data.

## Examples of independent commits

```json
{"object":{"posts":{"7":{"id":7,"version":1,"text":"Hello"}}},"changes":{"posts:feed":{"prepend":[7]}}}
```
```json
{"object":{"posts":{"7":{"id":7,"version":2,"text":"Updated"}}}}
```
```json
{"changes":{"posts:saved":{"remove":[7]}}}
```
```json
{"removed":{"posts":[{"id":7,"version":3}]}}
```

## Mutation lifecycle

1. Create client mutation ID for retryable write.
2. Validate locally for UX; server validates again.
3. Record inverse patch and pending state.
4. Apply optimistic change only when safe.
5. Send auth, idempotency key and expected version when required.
6. Apply authoritative response atomically.
7. On `409`/`412`, refetch or show conflict; never overwrite newer data.
8. On known rejection, roll back inverse patch.
9. On timeout/disconnect with unknown result, keep unconfirmed and reconcile by mutation ID before retry.

## Pagination, cache and offline

Use cursor pagination for changing feeds and message history; offset only for stable bounded data. Cache key includes query scope, viewer/account, locale where response varies and cursor. Cache only authorized data. Bound RAM/disk, evict LRU, keep tombstones long enough to reject stale events, clear sensitive data on logout/account switch/authorization loss. Realtime gaps trigger resync; message order follows server sequence.

## Adapter decisions before applying a response

| Case | Required action |
|---|---|
| Refresh, filter/sort change, new query | Cancel earlier request or reject obsolete generation. Isolate list keys by filter and sort. First page replaces; later pages append in cursor order. Never append a late page to a refreshed list. |
| Empty or partial batch | Empty has array clears that list only. Missing IDs do not imply deletion. Return safe per-item outcomes in meta; purge on confirmed revocation. Check limits and permissions before counting. |
| Client cancellation, offline, malformed JSON | No partial commit. Keep last authorized snapshot only while permitted. A canceled write is not proof of rollback. |
| Concurrent devices | Serialize list events by stream sequence, not entity version. Discard duplicates. Pause on a gap, reload authoritative state then resume. Save cursor only after commit. |
| Create and event race | Pending temporary IDs stay outside server ID space. Match mutation ID, replace optimistic reference once, keep subsequent edits. |
| Rank or membership changes | Return authoritative has or invalidate affected queries. Do not guess a filtered or personalized feed position. |
| 202, 204, 304, HEAD | No empty body goes to applyResponse. Track job until confirmed, reconcile bodyless success, reuse matching authorized cache on 304. |
| 400, 413, 415, 422 | Reject malformed, oversized, wrong media type or invalid fields; no automatic retry. |
| 401, 403, 404, 410 | Reuse session recovery. Never replay unsafe writes across sessions. Purge inaccessible projections and related offline data. Do not expose hidden resource existence. |
| 429, 503, timeout | Honor Retry-After, cap backoff and attempts for safe reads. Reconcile unknown writes first. |
| Non-entity success | Auth tokens, export streams, redirects, scalar aggregates, commands and provider webhooks retain explicit typed contracts. Do not manufacture entities or cache credentials. |

For every new route record owner, method, path, auth scope, input limits, response examples, pagination, error codes, retry policy, event ordering, legacy fallback and rollback. Keep existing error decoder until a negotiated replacement is available. Never log secrets, chat bodies or raw private projections.

## Special data

Uploads use separate binary/presigned contracts; bytes never enter `object`. Search returns ranked IDs plus objects. Presence and typing are ephemeral expiring events. Calls and notifications use explicit event IDs and sequence/ack. E2EE payloads stay opaque. Localization keys and user content remain separate.

## Security and tests

Each endpoint checks session, resource authorization, tenant/account scope, input bounds, rate limits and safe errors. Viewer-specific projections never enter another viewer's store.

Each new contract tests valid entity response and legacy compatibility; malformed/duplicate/missing IDs; stale update/tombstone/realtime order; applicable 401/403/404/409/412/422/429/5xx; cursor and authorization scope; duplicate and ambiguous writes; logout/account isolation; Web/Flutter parity.

Before handoff run relevant Go, Web and Flutter checks plus mobile policy checks. Report PASS, FAIL, NOT RUN and BLOCKED with exact commands.
