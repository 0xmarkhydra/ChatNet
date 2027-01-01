# ChatNet Entity Data Architecture — BA v1

> **Superseded (2026-12-30).** Thay bằng [DOMAIN_BUSINESS_ANALYSIS](../../01-product/DOMAIN_BUSINESS_ANALYSIS.md), [DATA_CONTRACT_STANDARD](../../03-interfaces/DATA_CONTRACT_STANDARD.md) và [ADR-0007](../../09-decisions/0007-normalized-entity-contract.md). Giữ lại làm bằng chứng của PR #633. Khi khác nhau, tài liệu thay thế thắng.


Status: proposed baseline. Goal: one expandable data contract for Web, PWA and Flutter while keeping current APIs unchanged.

## Business goal

ChatNet shows same user, conversation, message, post and media in many surfaces. Duplicated payloads create stale avatars, conflicting edits, extra requests and offline races. Separate:

- `object`: canonical fields for one entity.
- `has`: ordered membership and relationship IDs.
- `state`: temporary status such as online, typing, pending or failed.
- `sync`: version, cursor and mutation result.

PostgreSQL remains source of record. Client store is session-scoped projection, never authority.

## Rules

1. One entity has one canonical object per authenticated session and permission scope.
2. Lists contain IDs, order and metadata; never copied entities.
3. Objects reference other objects by ID (`authorId`, `conversationId`, `lastMessageId`).
4. Server decides visibility. Missing data does not mean permission denied.
5. Durable mutable objects have `version`; streams have `sequence` or `cursor`.
6. Relationship data belongs in `has`; transient data belongs in `state`; durable fields belong in `object`.
7. Removing membership does not remove an object. Delete only on confirmed deletion or revocation.
8. Apply response atomically. Malformed or unauthorized data applies nothing.
9. Existing contracts remain readable. New entity routes are additive and versioned.
10. Legacy array, complete snapshot and delta can coexist during rollout.

## Storage model

```json
{
  "lists": { "friends": { "ids": ["user:2", "user:7"], "cursor": "opaque", "hasMore": false } },
  "entities": { "user:2": { "id": "2", "version": 5, "displayName": "An" } },
  "states": { "user:2:presence": { "value": "online", "expiresAt": "..." } },
  "pending": {}
}
```

Architecture uses opaque IDs. Existing numeric IDs stay at API edges until a separate string-ID profile ships. Do not mix ID types inside one endpoint.

Entity types: `user`, `conversation`, `message`, `post`, `comment`, `group`, `media`, `notification` and feature-owned `travel/*`. Use relationship objects only when relationship has fields, such as nickname or favorite.

## API envelope

```json
{
  "schema": "chatnet.entities.v1",
  "has": { "friends": { "ids": ["user:2"], "mode": "replace", "revision": 19, "hasMore": false } },
  "objects": { "user": { "2": { "id": "2", "version": 5, "displayName": "An" } } },
  "removed": [{ "type": "user", "id": "7", "version": 6, "reason": "revoked" }],
  "state": { "user:2:presence": { "value": "online", "expiresAt": "..." } },
  "sync": { "cursor": "opaque", "sequence": 204, "complete": true }
}
```

`has` supports `replace`, `append`, `prepend`, `remove`. `objects` contains only new or newer versions. `removed` is a tombstone and cannot be undone by older data. `state` expires and is not durable. `sync` is opaque.

Legacy contract remains unchanged:

```http
GET /api/friends
-> [ ...existing friend objects... ]
```

New route is additive:

```http
GET /api/v1/entities/friends
```

No existing URL silently changes format.

## Read and write behavior

- Cold read: authorize, return ordered IDs and required objects, commit atomically.
- Warm read: send cursor and known versions; return changed membership and newer objects only.
- Missing object: bounded batch fetch; UI exposes unresolved state, never fake data.
- Reconnect: resume cursor; on gap or expiry, reload affected lists.
- Create: temporary reference, server ID, object and list changes.
- Update: expected version; `412` on stale data.
- Remove membership: list change only.
- Delete entity: tombstone plus visible list removals.
- Timeout: unknown result; reconcile by mutation ID, never blind retry.

## Cache and realtime

Cache key includes account, permission scope, type, query/filter/sort and locale when output varies. Never share private cache between accounts. Bound RAM and IndexedDB/SQLite; clear sensitive data on logout. REST and WebSocket use same applier. Sequence gaps trigger resync; entity versions reject stale updates. Presence, typing, calls and upload progress are expiring state events.

## Rollout and acceptance

1. Freeze contract and endpoint inventory.
2. Validate envelopes in Web and Flutter.
3. Add entity routes; leave legacy routes untouched.
4. Migrate Users/Contacts with feature flag and legacy fallback.
5. Measure request count, payload bytes, cache hit rate, stale data and render count.
6. Migrate Conversations/Messages, then Feed/Comments, then remaining modules.
7. Remove duplicate caches only after two releases and rollback evidence.

Acceptance: old endpoint status/body behavior unchanged; auth and ordering preserved; same update appears in every subscriber; membership removal preserves visible object; revocation purges projections; stale data cannot overwrite newer data; reconnect handles duplicate/gap; logout prevents old-session render; Web and Flutter fixture tests match.
