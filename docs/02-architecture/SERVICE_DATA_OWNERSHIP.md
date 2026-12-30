---
document_id: ARC-OWN-001
title: Table ownership by service
version: 1.1.1
status: Draft
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Table ownership by service

## Summary

Each table has one service responsible for writing it. Direct SQL access from other services still exists. It must be resolved in phase 3, before services are deployed separately.

## 1. Scope and audience

Scope of SOCCO-231, re-reconciled at `5e23db61` (first version at `fc932eb0`). Audience: backend engineers, architecture reviewers.

## 2. Owned tables and cross-service access

| Table | Owning service | Write evidence | Cross-service access to resolve |
| --- | --- | --- | --- |
| `users` | Auth | `backend/cmd/auth/session_store.go:99` creates accounts | Chat updates the profile at `backend/cmd/chat/profile.go:170`, `:236` and privacy at `backend/cmd/chat/privacy.go:74`. Chat and Feed read profiles. |
| `auth_sessions` | Auth | `backend/cmd/auth/session_store.go:116` creates sessions | `backend/internal/authx/session.go:54` reads sessions for every service. Keep the session check when the access path changes. |
| `conversation_members` | Chat | `backend/cmd/chat/groups.go:287` adds members | Call and Feed read membership, for example `backend/cmd/call/callback_reminders.go:23`, `backend/cmd/feed/activity_notifications.go:23`. |
| `user_blocks` | Chat | `backend/cmd/chat/moderation.go:112` writes blocks | Feed reads them to enforce access, for example `backend/cmd/feed/activity_notifications.go:16`. |
| `push_subscriptions` | Chat | `backend/cmd/chat/push.go:39` registers devices | The shared library `backend/internal/onesignalx/preferences.go`, `safety.go` reads the table. Feed and Call no longer query it directly in `backend/cmd`. |
| `activity_notifications` | Feed | `backend/cmd/feed/activity_notifications.go:39` creates post notifications | Chat writes group activity notifications at `backend/cmd/chat/group_activities.go:498`. |

## 3. Phase 3 work

1. Move profile and privacy updates to a contract owned by Auth.
2. Chat provides membership and block checks to readers. The receiving service still checks authorization itself.
3. Move the notification-device lookup to a contract owned by Chat instead of reading the table in a shared library.
4. Move group notification writes to a contract owned by Feed. Keep de-duplication and consistency when the activity transaction completes. This is also a candidate for the transactional outbox ([ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md)).
5. Replace shared-SQL session access with an Auth contract after measuring session revocation latency. Keep failing closed when a session cannot be verified.

## 4. Verification and limits

Each cited line was found again with `grep` for the matching `INSERT INTO`, `UPDATE` or `FROM` statement at `5e23db61`; the merge to `a868c2c7` did not change these files. Cross-access examples are partial, not a full inventory.

## Change history

- 1.1.1 (2026-12-30) — Translated to English; content unchanged.
- 1.1.0 (2026-12-30) — Added front matter. Re-reconciled every line number at `5e23db61`. Updated `push_subscriptions`: Feed and Call no longer read it directly.
- 1.0.0 — First version at `fc932eb0`.
