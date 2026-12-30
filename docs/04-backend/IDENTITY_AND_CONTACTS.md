---
document_id: BE-ID-001
title: Profiles, Contacts and Relationships
version: 1.1.1
status: Draft
owner: Identity and Backend Engineering
baseline_commit: df711347df997560d1be2131dd4f02d898563f98
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Profiles, Contacts and Relationships

## Summary

Profile fields and viewer-specific relationships have different update clocks.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/chat/friend_store.go:56](../../backend/cmd/chat/friend_store.go#L56).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| User | profile_updated_at | Authorized profile | Independent of friend.updated | Single profile |
| FriendConnection | fc.updated_at | Friends and requests | friend.updated | Full array or snapshot |

### Proposed changes

Replace only the snapshot for the current account, query and generation. Keep unversioned rows outside the live store. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

## 1.1. Responsibilities

Chat owns profile reads, discovery, relationships, viewer preferences and blocking. Profile timestamps come from [users](../../backend/cmd/chat/profile.go#L84). Relationship timestamps come from [friend_connections](../../backend/cmd/chat/friend_store.go#L56).

## 2. Data and API surface

### Experimental Contacts pilot

[Gateway](../../backend/cmd/gateway/main.go#L80) forwards GET /api/v1/entities/friends and GET /api/v1/entities/friends/requests to Chat. [The list handler](../../backend/cmd/chat/friends.go#L162) returns a snapshot on these paths and an array on legacy paths. [EntityList](../../backend/internal/httpx/entities.go#L6) returns private, no-store, ordered IDs in has and authorized rows in object. IDs must be unique positive JavaScript-safe integers. Neither a version nor a list revision is supplied.

The live route `GET /api/v1/entities/contacts?sync=1` returns a session-authorized snapshot, or a delta with `since`. The list revision binds cursor pages. An expired cursor requires a new snapshot. An unchanged ETag returns 304. The [contact journal](../../backend/internal/database/migrations/111_contact_sync.sql) records removals and changes. Realtime events carry the authorized projection and revision. Revoked access removes the contact from the viewer list. The server enables the route only with `CHATNET_CONTACTS_ENTITY_PILOT=1`. Legacy routes remain available.

| Operation | Contract |
|---|---|
| [Read friends and invitations](../../backend/cmd/chat/friends.go#L115) | Filter presence by viewer. A list query failure returns 500. Mutual-count failure returns 503. Never treat either as an empty list. |
| [Send, accept or remove](../../backend/cmd/chat/friends.go#L169) | Reconcile both views after friend.updated. Removing membership does not delete a user profile. |

## 3. Blocking policy

The [cross-service policy](../archive/features/BLOCK_USER_CROSS_SERVICE_POLICY.md) records directional blocks with bilateral communication restrictions. A block ends friendship and cancels requests. Unblocking does not restore friendship. Existing direct chat text remains readable. Check group permissions separately.

The policy aims to apply to existing content, not only future writes, except the old text of an existing direct chat, which both people keep reading while new messages, edits and files stay blocked. Group membership and administrative rights remain separate from blocking. Group history and media visibility, replies, unread state, search, preview, SSE and push must be tested for both sides. An unrelated third participant should continue to see content they are authorized to access.


## 4. Known residual risks

Previously downloaded files and delivered notifications cannot be recalled. Verify outstanding LiveKit credentials and open rooms independently from new join requests.

## 5. Required verification

Use A, B and an unrelated group member C. Test both block directions across sends, history, quotations, reactions, search, previews, SSE, push, files and call admission. Preserve C's authorized view. Use isolated PostgreSQL and Redis and a real LiveKit test environment for teardown claims.

## 6. Related documents

[Security overview](../06-security/SECURITY_OVERVIEW.md), [threat model](../06-security/THREAT_MODEL.md), [media authorization](../06-security/MEDIA_ACCESS_CONTROL.md).

## Verification and limitations

Rename a user without changing the relationship. Switch accounts during the request, then block a peer. Verify that delayed responses cannot restore earlier permissions. Runtime tests: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-25) — D-01: Earlier direct chat text remains readable after blocking.
- 1.0.2 (2026-12-26) — Blocking ends a friendship. Unblocking does not restore it.
