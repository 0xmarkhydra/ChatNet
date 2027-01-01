---
document_id: BE-FEED-001
title: Feed, Comments, Stories and Notifications
version: 1.2.1
status: Draft
owner: Social Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Feed, Comments, Stories and Notifications

## Summary

Visibility and ordering must remain consistent across lists, detail views and reconnects.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/feed/posts.go:312](../../backend/cmd/feed/posts.go#L312).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| Post | updatedAt | Ranked page | No global event assumed | nextCursor or before |
| Comment | updatedAt | Post and reply thread | Reconcile on read | nextCursor |
| Story | expiresAt | Up to 100 entries | Local expiry | No list cursor |
| Notification | readAt | items and unreadCounts | feed.notification.updated | nextCursor |

### Proposed changes

Replace the first page. Append only for the expected cursor and generation. Deduplicate by ID. Invalidate the generation on visibility or friendship changes. A fixed timestamp does not freeze ranking. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

## 1.1. Service ownership

Feed is implemented as backend/cmd/feed and is routed through the public Gateway. It owns posts, visibility, attachments, mentions, saved posts, reactions, comments, stories, reports, moderation and the marketplace foundation.

## 2. Core data model

The base schema defines:
- posts and post_attachments;
- post_mentions and saved_posts;
- post_likes and comments;
- stories;
- feed_reports and feed_moderators.

The schema uses user and content foreign keys and indexes for feed ordering, visibility, mention recipients, saved posts, report review and active stories.

## 3. HTTP operations

The service exposes post list/create/detail/update/delete, save, like, reaction and reaction-user operations; comment create/update/delete; mention list/read; report submission; moderation identity/report list/review; and story list/create/delete.

The exact method/path inventory is in [API catalog](../03-interfaces/API_CATALOG.md).

## 4. Visibility and authorization

Post visibility and moderation decisions must be enforced in service handlers. A hidden client control is not an access-control boundary. Ownership, moderation role, block policy and content visibility must be checked for read and mutation operations.

## 5. Stories

Stories include photo, video and text stories, with optional music metadata. In addition to list/create/delete, the service exposes references, likes, views and highlights. The active list excludes expired stories and opportunistically removes expired, non-highlighted entries. Highlights have a separate list with visibility checks. Do not equate feed expiry with object-storage retention. Sources: [Story handlers](../../backend/cmd/feed/main.go), [views](../../backend/cmd/feed/story_views.go), [highlights](../../backend/cmd/feed/story_highlights.go), [music validation](../../backend/cmd/feed/story_music.go).

## 6. Moderation

The Feed service exposes report submission and moderator review routes. feed_moderators represents moderator authorization data; feed_reports stores report state and reviewer metadata.

A production moderation policy still needs an approved taxonomy, escalation/appeal process, reviewer audit requirements, abuse response times and retention rules.

## 7. Privacy and cross-service policy

Feed visibility must honor user blocking and privacy requirements. The retained block policy states that blocked users' authored content should be hidden according to the policy while unrelated authorized users retain access. Verify this across list, detail, comments, reactions, search and moderation surfaces.

## 8. Verification

Relevant test files include Feed main, manage, moderation, mentions, reactions, privacy, display name, following, visitor and block-policy tests. Their presence does not establish a PASS for the current documentation baseline.

See [Test catalog](../07-quality/TEST_CATALOG.md) for verification grouping.

## Topics and new write contracts

- [Topics source](../../backend/cmd/feed/topics.go): `GET /api/feed/topics` aggregates public non-community posts visible to the viewer. Discovery requires two distinct visible authors; `suggest=1` permits one. The endpoint accepts `q`, `limit` (1–100; default 10), `offset` (0–1,000,000), and `paged=1` for `items`, `hasMore` and `nextOffset` instead of an array. A post accepts at most five submitted topic labels; labels are cleaned, normalized and deduplicated. Topics are not Chat group membership.
- [Feed router](../../backend/cmd/feed/main.go), [reposts](../../backend/cmd/feed/reposts.go), [comment pages](../../backend/cmd/feed/comment_pages.go), and [activity notifications](../../backend/cmd/feed/activity_notifications.go) cover nearby/content discovery, reposts, comment paging and activity notification state.
- [Create receipt code](../../backend/cmd/feed/idempotency.go) and [receipt DDL](../../backend/internal/database/migrations/027_feed_create_receipts.sql) support an optional `Idempotency-Key` on Post, Comment and Story creation. Preserve legacy behavior when the key is absent. Reuse only the same authenticated account, operation, key and effective payload; changed payload is a conflict. The receipt and business write must finalize in the same transaction. Store the payload digest and resource identity, not the full content or signed media URLs.
- An acknowledged retry must be reconciled against current authoritative state and permissions; do not treat a cached list or matching text as acknowledgement. Receipt retention/expiry requires an explicit policy, and account deletion follows its separately approved rules. Do not enable automatic replay on unrelated mutations or imply permanent exactly-once delivery. Follow the [client rollout gate](../08-operations/ENVIRONMENT_CONFIGURATION.md#4-client-build-and-proxy).
- Travel Passport is a separate [Feed surface](TRAVEL_PASSPORT.md).

## Verification and limitations

Change friendship between [ranked pages](../../backend/cmd/feed/ranking.go#L31). Compare a fresh read. Check [comments](../../backend/cmd/feed/comment_pages.go#L193), [stories](../../backend/cmd/feed/stories.go#L45) and [notifications](../../backend/cmd/feed/notification_center.go#L231). Runtime tests: NOT RUN.

## Change history

- 1.2.1 (2026-12-31) — Consolidated stable receipt and retry safeguards; no API, runtime or acceptance status changed.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Reconciled scope with 16071abb.
