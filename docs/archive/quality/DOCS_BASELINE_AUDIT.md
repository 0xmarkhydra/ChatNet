---
document_id: QA-DOC-BASE-001
title: Historical Documentation Audit at 16071abb
version: 1.0.1
status: Draft
owner: Build and Quality Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-30
normative_basis: "ChatNet Document Control and Contract Governance"
---

# Historical Documentation Audit at 16071abb

## Summary

This historical audit retains source baseline 16071abb because its findings compare that revision with 40c1f1b35958ee22c1278986bf82ff57520137a1. It is not a current inventory.

## 1. Scope and audience

Test engineers, reviewers and release owners. Historical audit only.

## 2. Recorded differences

The previous OpenAPI inventory omitted 39 operations, including Stories, topics, Travel, scheduled messages, quick replies, common groups and interpretation. The revised set contained 216 inventory entries and three modeled operations. The Gateway catalog also lacked the link-preview mapping.

The review identified undocumented SSE types and error codes, missing migrations after 015, a separate scheduled-message runner, Feed receipts, Travel settings and trips. The earlier count of 30 base table names should have been 31. Client findings covered Web outbox versus SSE, presence recovery, Flutter Web, call interpretation and Travel metadata. Operations findings included Flutter and mobile checks, environment variables and API origin selection.

## 3. Missing operations before reconciliation

```text
DELETE /api/chat/quick-replies/{key}
DELETE /api/conversations/{id}/scheduled-messages/{scheduleId}
DELETE /api/feed/travel/me/trips/{id}
DELETE /api/posts/{id}/comments/{commentId}/like
DELETE /api/posts/{id}/repost
DELETE /api/stories/{id}/highlight
DELETE /api/stories/{id}/like
GET /api/calls/interpretation/stream
GET /api/chat/quick-replies
GET /api/contacts/{id}/common-groups
GET /api/conversations/{id}/scheduled-messages
GET /api/feed/topics
GET /api/feed/travel/catalog
GET /api/feed/travel/passports/{username}
GET /api/feed/travel/passports/{username}/trips
GET /api/posts/{id}/comments
GET /api/posts/{id}/comments/{commentId}/reactions
GET /api/stories/highlights
GET /api/stories/references
GET /api/stories/{id}/like
GET /api/stories/{id}/views
PATCH /api/conversations/{id}/scheduled-messages/{scheduleId}
POST /api/calls/interpretation/session
POST /api/chat/stickers/create
POST /api/conversations/{id}/scheduled-messages
POST /api/feed/mentions/read-all
POST /api/feed/mentions/{id}/hide
POST /api/feed/mentions/{id}/unread
POST /api/posts/nearby
POST /api/posts/{id}/repost
PUT /api/chat/quick-replies/{key}
PUT /api/conversations/{id}/read-state
PUT /api/conversations/{id}/wallpaper
PUT /api/feed/travel/me/settings
PUT /api/feed/travel/me/trips/{id}
PUT /api/posts/{id}/comments/{commentId}/like
PUT /api/stories/{id}/highlight
PUT /api/stories/{id}/like
PUT /api/stories/{id}/view
```

## 4. Historical verification

The original scan recorded 219 public operations, 218 Gateway mappings, 18 event types, six error inventories, 32 shared migrations and one Chat migration. It found 31 base and 30 added table names, 12 internal packages and 44 literal Go environment names. The reported zero difference applied to that extraction only. The historical checks also included [OpenAPI schema](https://spec.openapis.org/oas/3.2/schema/2026-11-12), [AsyncAPI schema](https://github.com/asyncapi/spec-json-schemas/blob/1ae5c69d7679f1925a20ab93fd2c7faeef0916cf/schemas/3.1.0-without-%24id.json), metadata, links and whitespace.

## Verification and limitations

Use the [current catalog](../../03-interfaces/API_CATALOG.md) for new work. This archived audit cannot establish runtime behavior.

## Change history

- 1.0.1 (2026-12-30) — Translated the original audit while preserving its historical scope.
- 1.0.0 (2026-12-15) — Recorded differences, reproduction steps and assurance limits.
