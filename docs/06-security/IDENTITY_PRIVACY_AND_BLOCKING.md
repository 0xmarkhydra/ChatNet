---
document_id: SEC-ID-001
title: Identity, Privacy and Blocking
version: 1.1.0
status: Draft
owner: Security and Identity Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Identity, Privacy and Blocking

## Summary

The message delivery path checks blocks and reloads content in the recipient's scope.

## 1. Scope and audience

Service owners, security reviewers and client developers. Source reference: [backend/cmd/chat/realtime.go:135](../../backend/cmd/chat/realtime.go#L135).

## 1.1.Scope

This document summarizes the identity, privacy and blocking policy across Auth, Chat, Feed and Call. The original cross-service policy and acceptance matrix remain at docs/BLOCK_USER_CROSS_SERVICE_POLICY.md.

## 2. Identity and authorization principles

- A user ID or conversation ID supplied by a client is an identifier, not proof of authorization.
- Every protected read and mutation must verify the authenticated actor, current membership, ownership and role required by that operation.
- Privacy settings must be enforced by server-side queries and handlers.
- Cached or realtime state must be invalidated or rechecked when the session, membership or block state changes.

## 3. Block semantics

The retained policy models user_blocks as a directional database record but treats the relationship symmetrically for communication and visibility: if either party blocks the other, both sides are treated as blocked for the specified interaction surfaces.

The intended effect covers:
- direct conversation writes: new messages, edits, reactions, pins, shared files/links and media downloads. The old text of an existing direct chat stays readable to both people and the chat stays in the conversation list (decision D-01, 25/12/2026);
- user search/discovery and friend actions. A block ends the friendship and cancels pending friend requests in either direction; an unblock does not restore it (decision 26/12/2026);
- group content visibility for the blocked pair;
- replies and reaction visibility;
- shared media and link previews;
- unread state and realtime SSE;
- push notifications;
- call creation/join credential issuance.

Unblocking restores access according to current membership and visibility rules; it does not erase historical content.

## 4. Group semantics

Blocking does not automatically remove either user from a group or change group administrator roles. The policy aims to hide content authored by the blocked peer from the blocked pair while unrelated group members retain access to content they are authorized to view.

The implementation must not accidentally hide a whole group or expose a blocked user's content through search, preview, reply, attachment, reaction or notification side channels.

## 5. Call-token limitation

The retained policy records that an already issued LiveKit credential may remain valid for up to five minutes. Blocking prevents new credential issuance where the guard applies, but does not itself revoke an existing bearer token or forcibly disconnect an already established media session.

Do not promise instant call termination without a verified LiveKit participant eviction/reconciliation path.

## 6. Non-revocable effects

- Push notifications already delivered cannot be recalled.
- Files already downloaded cannot be remotely erased.
- Data copied or screenshotted by a recipient cannot be clawed back.
- Historical aggregate counts may remain where policy allows.

## 7. Verification matrix

For each pair A/B, test A blocks B and B blocks A. Include:
- direct conversation: still listed and old text still readable for both people; new messages, edits, reactions, pins, shared files/links and media downloads denied;
- group list/history/channels and third-member visibility;
- reply, reaction and shared attachment paths;
- search, suggestions, nearby and link preview;
- unread count, SSE and push;
- new call credential and active-call behavior;
- unblocking and restored visibility;
- simultaneous membership/block changes.

Run tests against isolated PostgreSQL and Redis. Use a real LiveKit environment for token and participant revocation claims.

## Travel visibility and presence

[Passport summary](../../backend/cmd/feed/travel_passport.go) applies both directions of blocking and the owner's visibility. The default `counts` setting is not public trip-detail access. The [trips endpoint](../../backend/cmd/feed/travel_routes.go) returns only shared records to eligible non-owners and denies that listing unless visibility is `details`. Private notes and wishlist are not part of this baseline. [Chat presence](../../backend/cmd/chat/presence.go) publishes an invalidation, not a full presence record; clients must refetch permitted contact state.

## Verification and limitations

Remove revoked projections from lists, memory, storage and pending renders. Deliver an old response and check that access stays revoked. Runtime checks: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Reconciled architecture and security evidence with source at commit 16071abb.
- 1.0.2 (2026-12-25) — D-01: Recorded the owner decision to retain earlier direct chat text and listed the operations that remain blocked.
- 1.0.3 (2026-12-26) — Recorded the owner decision to end friendships on block and keep them ended after unblock.
