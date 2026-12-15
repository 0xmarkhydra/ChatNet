---
document_id: BE-FEED-001
title: Social Feed, Stories and Moderation
version: 1.1.0
status: Draft
owner: Social Platform Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Social Feed, Stories and Moderation

## Tóm tắt

Feed quản lý bài, bình luận, tương tác, Story và moderation. Quyền đọc cần nhất quán giữa danh sách, chi tiết và thao tác. Không gán tính năng chỉ thấy trong checkout đang sửa cho baseline.

## 1. Service ownership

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
- [Create receipt code](../../backend/cmd/feed/idempotency.go) and [receipt DDL](../../backend/internal/database/migrations/027_feed_create_receipts.sql) record idempotency for eligible write paths; consult the specific handler before retrying an ambiguous mutation.
- Travel Passport is a separate [Feed surface](TRAVEL_PASSPORT.md).

## Lịch sử thay đổi

- 1.0.0 (2026-11-19) — Chuẩn hóa nội dung và đối chiếu baseline.
- 1.1.0 (2026-12-15) — Reconciled implementation and scope against 16071abb.
