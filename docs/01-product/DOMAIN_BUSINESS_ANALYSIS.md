---
document_id: BA-DOM-001
title: Domain business and data analysis
version: 0.1.1
status: Draft
owner: Product and Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 29148:2018; ADR-0007"
---

# Domain business and data analysis

## Summary

Each business domain is described with the same frame: actors, objects, lists, short-lived state, sync events and visibility rules. The "Target classification" row maps the data onto the Has / Object / State / Sync model of [ADR-0007](../09-decisions/0007-normalized-entity-contract.md). It is a proposal and not implemented unless the evidence row says otherwise. This document supersedes the business part of the draft `ENTITY_DATA_BA.md` from PR #633.

## 1. Scope and audience

Covers the main domains of Web/PWA and Flutter. Testable requirements are in the [SRS](SOFTWARE_REQUIREMENTS_SPECIFICATION.md). This document explains why and by which rules data is separated. Audience: Product, backend and client engineers, QA.

A new feature MUST add or update its domain section before API design ([document control section 8](../00-governance/DOCUMENT_CONTROL.md#8-tài-liệu-bắt-buộc-theo-giai-đoạn-phát-triển)).

## 2. General rules

1. PostgreSQL is the record source. The server decides visibility. Clients keep only a per-session projection.
2. Each object has one canonical copy within a session and permission scope. Lists hold IDs only.
3. Viewer-specific data never goes into a global object. Examples: nickname, friendship state, mutual-friend count, read state.
4. Removing an ID from a list does not delete the object. Delete only when the server confirms deletion or revocation.
5. Missing data does not mean access was denied. The UI shows a not-yet-loaded state.

## 3. Identity and profiles

| Item | Content |
|---|---|
| Actors | User, other viewers, administrators |
| Objects | `user`: username, display name, avatar, bio, privacy settings |
| Lists | Followers, following (`backend/cmd/chat/user_follows.go`, `before` pagination) |
| Short-lived state | Online, last active (Redis presence) |
| Events | `privacy.updated` |
| Visibility | Privacy settings and blocks decide which fields a viewer sees |
| Target classification | Global `user` Object. Private fields are filtered per viewer before packaging. Presence is State. |
| Gaps | `users` has no `version` column. Messages carry `username` and `display_name` (`backend/cmd/chat/messages.go:221`), so a rename does not update copies already loaded. |

## 4. Friendships and contacts

| Item | Content |
|---|---|
| Actors | Request sender, recipient, blocked user |
| Objects | `friend_connections` relationship (`user_low`, `user_high`, `status`, `updated_at`). Contact metadata `friend_contact_metadata`. |
| Lists | Friends, incoming requests, outgoing requests |
| Short-lived state | Friends' online status |
| Events | `friend.updated` |
| Visibility | Only the two parties. A block hides the relationship and the profile. |
| Target classification | Has `friendConnections:friends`, `friendConnections:requests`. A viewer-specific `friendConnections` relationship Object keyed by the other party's `users.id`. `user` Object kept separate. Mutual-friend count is viewer-specific data. |
| Evidence | Pilot snapshot `/api/v1/entities/friends` (`backend/cmd/chat/main.go:115`, Pilot). The old route `GET /api/friends` (`backend/cmd/chat/main.go:114`) reads the whole list. |
| Gaps | The list's `updatedAt` comes from the relationship (`backend/cmd/chat/friend_store.go:56–63`). A profile change does not change the relationship's version. |

## 5. Conversations and messages

| Item | Content |
|---|---|
| Actors | Conversation members, sender, group administrators |
| Objects | `conversation`, `message`, `message_reactions`, `message_attachments` |
| Lists | A user's conversations. Messages in a conversation. Pinned messages. Scheduled messages. |
| Short-lived state | Typing (`conversation.typing`), upload progress, send state in the client outbox |
| Events | `message`, `message.updated`, `message.expired`, `conversation.created`, `conversation.updated`, `conversation.removed`, `conversation.read`, `pins.updated` |
| Visibility | Members only. `cleared_through_message_id` hides messages the viewer cleared. |
| Target classification | Has of conversations per user, Has of messages per conversation (paginated by `id`). The `message` Object carries only `userId`. Read state is viewer-specific. Typing is State. |
| Evidence | Messages have `client_id` for de-duplication (`messages.go:221`). Web outbox (`frontend/src/features/chat/lib/chatOutbox.ts`). |
| Gaps | The conversation list is unbounded by default (`backend/cmd/chat/conversations.go:234`), and Web reloads it every 20 seconds while the tab is visible (`frontend/src/app/hooks/useAppRealtime.ts:466–471`). Gap between commit and publish (`backend/cmd/chat/message_send.go:383`, `:403`). Belongs to the must-deliver event class ([ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md)). |

## 6. Groups and community channels

| Item | Content |
|---|---|
| Actors | Group owner, administrators, members |
| Objects | Group (conversation of type `group`), `group_channels`, group activities |
| Lists | Members, channels, activities (`backend/cmd/chat/groups.go`, `after` pagination) |
| Events | `group.activity`, `conversation.updated` |
| Visibility | By member role. Losing membership is access revocation. |
| Target classification | Member Has with a revision. Membership changes are in the must-deliver class. Leaving a group is `removed` with `reason: revoked`; the client removes the group's projections. |

## 7. Feed, comments and reactions

| Item | Content |
|---|---|
| Actors | Author, viewer, moderator |
| Objects | `post`, `comment`, likes, saved posts, reports |
| Lists | Ranked Feed, a user's posts, saved posts, a post's comments |
| Events | `feed.notification.updated` |
| Visibility | Post audience, friendships, blocks |
| Target classification | Feed Has per viewer: first page `replace`, later pages `append` within the same generation ([ADR-0009](../09-decisions/0009-cursor-pagination-standard.md)). `post` and `comment` Objects carry `authorId`. Like counts are an object field or a separate aggregate. |
| Evidence | Ranked Feed cursor (`backend/cmd/feed/posts.go:256`, `ranking.go:31–51`). Comment cursor (`comment_pages.go:28`). `Idempotency-Key` on post and comment creation (`backend/cmd/feed/idempotency.go`). |
| Gaps | Ranked Feed `priority` changes when friendships change (`posts.go:63–70`). Feed is in the resync-allowed class. |

## 8. Stories

| Item | Content |
|---|---|
| Objects | `story` with `expires_at` defaulting to 24 hours (`backend/internal/database/schema.sql:319`), highlights, views, likes |
| Lists | Friends' active stories (`LIMIT 100`, `backend/cmd/feed/stories.go:45`), viewers (`after` pagination) |
| Visibility | Story privacy settings |
| Target classification | `story` Object with `expiresAt`. The client drops expired stories without an event. Resync-allowed class. |

## 9. Notifications

| Item | Content |
|---|---|
| Objects | `activity_notifications` (migration 025), mentions |
| Lists | Notification center, `cursor` pagination |
| Events | `feed.notification.updated` |
| Gaps | The backend has `/api/feed/notifications` (`backend/cmd/feed/main.go:110`). Web still builds notifications itself from requests, conversations and mentions (`frontend/src/features/notifications/NotificationsPage.tsx:58`). One canonical source must be chosen. |
| Target classification | Notification Has per user. The `notification` Object references the source object's ID. |

## 10. Calls

| Item | Content |
|---|---|
| Objects | `call_sessions`, `call_participants` |
| Short-lived state | Ringing, in call, interpretation |
| Events | `call.reminder`, `call.ended` |
| Target classification | Live call state is State. Call history is Object. The media plane belongs to LiveKit and stays out of the store. |
| Gaps | Web opens a separate SSE connection for calls (`frontend/src/features/calls/components/CallManager.tsx:100`). |

## 11. Media

Media bytes never go into `object`. Objects hold only metadata and references. Uploads use a separate presigned contract. See [media access control](../06-security/MEDIA_ACCESS_CONTROL.md).

## 12. Travel and Marketplace

Travel has its own routes (`backend/cmd/feed/travel_*.go`), already uses `ETag` for offline data (`travel_offline.go:265`) and `version` for trip stages (`migrations/033_travel_journal.sql:11`). For Marketplace and Point/Coin see the [FEATURE_STATUS_REGISTER](FEATURE_STATUS_REGISTER.md). Neither domain is in the first normalization wave.

## 13. Proposed adoption order

1. Friendships and contacts: pilot, measure before and after.
2. Identity and profiles: separate the `user` object, add a batch route.
3. Conversations, messages, groups: after `version`, Streams and the outbox exist.
4. Feed, comments, stories, notifications.
5. Other domains when needed.

## 14. Verification and limits

Events were listed from the `Type:` values in `backend/cmd`. The full catalog is in the [REALTIME_EVENT_CATALOG](../03-interfaces/REALTIME_EVENT_CATALOG.md). The "Target classification" rows are proposals. No run evidence exists.

## Change history

- 0.1.1 (2026-12-30) — Translated to English. Updated the contacts evidence after the PR #633 merge; added the 20-second conversation reload.
- 0.1.0 (2026-12-30) — First draft at baseline `5e23db61`.
