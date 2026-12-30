---
document_id: PRD-STAT-001
title: ChatNet feature status register
version: 2.0.1
status: Draft
owner: Product and Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 29148:2018; ISO/IEC/IEEE 15289:2019"
---

# ChatNet feature status register

## Summary

Read the evidence column within the scope of each row. Web/PWA, Electron and Flutter are not at the same acceptance level. Source presence does not mean tested, released or in production. There are 2,109 commits between `16071abb` and `5e23db61`; the rows below were rechecked for source presence, and no tests were rerun.

## 1. Scope and audience

Records the status of each product capability at the baseline. Audience: Product, Engineering, QA, release decision makers. A new feature MUST get a row here from the idea stage ([document control section 8](../00-governance/DOCUMENT_CONTROL.md#8-tài-liệu-bắt-buộc-theo-giai-đoạn-phát-triển)).

## 2. Status meanings

| Status | Meaning |
|---|---|
| Source implemented | The code exists at the baseline |
| Partial | Part of the flow exists; significant gaps remain in acceptance, policy or integration |
| Pilot / experimental | Limited or flagged use; no production commitment |
| Proposed | A specification or proposal exists; no code |
| Blocked | A prerequisite prevents release or acceptance |
| Not verified | No test or deployment evidence in this documentation pass |

## 3. Capability register

| Capability | Source evidence at the baseline | Status | Key limits |
|---|---|---|---|
| Authentication and sessions | Auth routes: register, verify, login, refresh, logout, session management | Source implemented | Email behavior depends on provider configuration |
| Direct and group chat | Chat routes: conversations, messages, membership, group governance, channels | Source implemented | Real-world acceptance must be tied to named tests and devices |
| Scheduled messages | `backend/cmd/chat/scheduled_messages_http.go:17`, worker `scheduled_messages_worker.go` | Source implemented | No evidence of the worker running in a real environment |
| Quick replies, stickers, AI stickers | `backend/cmd/chat/main.go:117–120`, `stickers.go`, `sticker_ai.go` | Source implemented | AI stickers depend on the AI provider |
| Realtime | `GET /api/events` (`backend/cmd/chat/realtime.go:53`), Redis Pub/Sub | Source implemented | No resume, no delivery guarantee ([ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md)) |
| Contacts, friends, discovery, trusted contacts | Chat routes for users, friends, privacy, blocking; `GET /api/users/trusted-contacts` (`backend/cmd/chat/trusted_contacts.go:46`) | Source implemented | Cross-service block limits remain |
| Normalized data contract | `GET /api/v1/entities/friends`, `GET /api/v1/entities/friends/requests` (`backend/cmd/chat/main.go:115`, `:124`), `httpx.EntityList` (`backend/internal/httpx/entities.go`), TS and Dart `EntityStore`. Merged from PR #633. | Pilot / experimental | Full snapshot, no version, no pagination. Web Contacts and Flutter contacts call the new route and fall back to the old route on `404`. No screen uses a shared store yet. See [ADR-0007](../09-decisions/0007-normalized-entity-contract.md). |
| Feed and Stories | Feed routes, Ranked Feed cursor (`backend/cmd/feed/posts.go:256`), story replies (`backend/cmd/chat/story_reply.go`) | Source implemented | Production moderation, media and policy are accepted separately |
| Places and reviews | `backend/cmd/feed/places.go`, `place_reviews.go`, `GET /api/places/saved` (`backend/cmd/chat/saved_places.go:37`) | Source implemented | No acceptance evidence |
| Travel Passport and journeys | `backend/cmd/feed/travel_*.go` (passport, trips, journal, expenses, badges, offline, community), Web `frontend/src/features/profile/components/JourneyPassportBook.tsx`, Flutter `mobile/lib/features/travel/` | Source implemented, partly Partial | Commit `e55b1d8d` added Travel utility handlers that are not mounted on routes. No release evidence. |
| Message and media transfer | Presign, relay, media reads, object store | Source implemented | Expiry and revocation have limits ([MEDIA_ACCESS_CONTROL](../06-security/MEDIA_ACCESS_CONTROL.md)) |
| Text and UI translation | Translation service, AI keys on the server | Source implemented | Depends on provider availability and quota |
| LiveKit calls | Call service, LiveKit configuration | Source implemented | Multi-device and device-permission acceptance not done |
| Live call translation | Consent, session and stream routes; Flutter `mobile/lib/features/interpretation/` | Partial | Needs multi-participant and adversarial consent testing |
| Web/PWA | React/Vite, PWA scripts, install guide `/cai-app` (commit `3bab2f49`) | Source implemented | Per-browser install, update and offline acceptance is separate |
| Desktop Electron | Main/Preload, IPC, vault, notifications, media permissions, screen capture | Source implemented | Not a signed and notarized release |
| Flutter iOS/Android | `mobile/lib/features/` (chat, contacts, discover, feed, interpretation, map, market, media, places, profile, search, settings, travel), workflow `flutter-web-ci.yml` | Source implemented, being built to a release candidate | Owner approved building the RC on 2026-12-22. Not published to stores. TestFlight invitations exist (commit `f1e023d1`); no build evidence. |
| E2EE/MLS | Flagged opt-in pilot, device, key-package and relay routes | Pilot / experimental | Not default; gaps remain in group rekey and device lifecycle |
| Marketplace | Product drafts and publishing, cart with optional cursor pagination (`backend/cmd/feed/marketplace.go:167`), pending orders, seller order confirmation | Partial | No payment, fulfilment, refunds or AI seller flow |
| Point / Coin | Product specification | Proposed | No ledger tables in the schema |
| Distributed media storage | BA, RFC, QA proposal | Proposed | No storage nodes |
| Desktop updates | Packaging scripts | Blocked / Not verified | No signed update channel and no N→N+1 acceptance |
| Hosted CI | `.github/workflows/{web-pwa-ci,desktop-foundation-ci,flutter-web-ci,mobile-policy-ci}.yml` | Workflow defined | GitHub Actions is blocked by billing on the owner account. Run results are not claimed here. |

## 4. Non-equivalences

- Code exists ≠ tests passed.
- Tests passed locally ≠ GitHub Actions passed.
- A build artifact exists ≠ a signed release.
- An API returns an order ID ≠ payment completed.
- An MLS library or UI exists ≠ every conversation is end-to-end encrypted.
- A presigned URL expires ≠ access to an issued URL or an in-flight transfer is revoked immediately.
- Client source exists ≠ the platform is officially supported or published.
- `/api/v1/entities/*` routes exist ≠ the system's data is normalized.

## 5. Update rule

Update this register when the baseline changes. For each changed row, record source files, tests run, environment, commit or build, and open limits. Older status reports stay as history.

## 6. Verification and limits

The files and lines in the table were checked for presence at `5e23db61`; files changed by the merge to `a868c2c7` were rechecked. The commit count comes from `git log --oneline 16071abb..5e23db61 | wc -l`. No tests were run. [Feature regression cases](../07-quality/ACCEPTANCE_CASES.md) have no run records.

## Change history

- 2.0.1 (2026-12-30) — Translated to English. Normalized data contract moved to Pilot after the PR #633 merge.
- 2.0.0 (2026-12-30) — Rewritten for `5e23db61`. Added scheduled messages, quick replies and stickers, trusted contacts, places, the normalized data contract. Updated Travel, Flutter, Marketplace, CI.
- 1.0.1 (2026-12-15) — Reconciled sources and evidence scope at `16071abb`.
- 1.0.0 (2026-11-19) — Normalized content and reconciled with the baseline.
