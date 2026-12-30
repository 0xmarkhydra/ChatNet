---
document_id: GOV-TERM-001
title: ChatNet Glossary
version: 2.0.1
status: Draft
owner: Engineering Governance
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 15289:2019"
---

# ChatNet Glossary

## Summary

Product, Development and QA share these terms. Distinguish Web/PWA from native Flutter, pilot from production, order creation from payment completion, and objects from viewer-specific relationships.

## 1. Scope and audience

These definitions apply throughout `docs/`. Each term has one meaning. Add new terms here before using them in requirements.

## 2. Products and components

| Term | Meaning |
|---|---|
| ChatNet / Sovo | The project and its product source code. Some packages retain the identifier `soco`. |
| Web | React application served by the Web deployment. |
| PWA | Installable Web application with updates and partial offline support. Its capabilities differ from a native application. |
| Desktop | Electron shell running the shared frontend with a restricted native bridge. |
| Flutter app | Source under `mobile/`, progressing toward a release candidate. Source availability does not establish store release. |
| Gateway | Go reverse proxy that routes `/api/*` to internal services and serves the frontend. |
| Auth | Service for registration, login, sessions, devices and E2EE key packages. |
| Chat | Service for messages, conversations, groups, social relationships, preferences, media access and realtime delivery. |
| Feed | Service for posts, comments, reactions, stories, moderation, marketplace and travel. |
| Call | Service for call lifecycle, LiveKit details, participants and call interpretation. |
| Translation | Service that forwards translation requests to providers while keeping provider keys off clients. |

<a id="3-dữ-liệu-và-đồng-bộ"></a>

## 3. Data and synchronization

| Term | Meaning |
|---|---|
| Has | Ordered IDs for a query scoped to an account and viewer, such as a friends list. |
| Object | Data keyed by type and ID. Global objects (user profiles) remain separate from viewer-specific relationships (friendship status). |
| State | Temporary state with an expiry, such as presence, typing and upload progress. Neither persistent nor versioned. |
| Sync | Synchronization metadata including versions, revisions, cursors and mutation results. |
| Envelope | Standard response structure with `has` / `object` / `changes` / `removed` / `meta`. See the [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md). |
| `version` | Monotonically increasing object number used to discard stale data. |
| `revision` | Monotonically increasing number for a list or relationship, distinct from object `version`. |
| Pagination cursor | Opaque string identifying the next page position. Clients do not parse it. |
| `syncCursor` | Position in a user’s event stream used to resume delivery. |
| Snapshot | Complete list response at a point in time. Unversioned snapshots stay outside the live store. |
| Delta | Response containing only changes since the client’s known cursor or version. |
| Tombstone | Versioned removal record that prevents older data from restoring an object. Reasons include `deleted` and `revoked`. |
| Revocation | A viewer loses access to an object. The client must remove all related projections. The object itself can still exist. |
| Projection | Viewer-specific client representation of server data. The server remains authoritative. |
| Session-scoped store | Client store bound to an authenticated session. Destroy it on logout, account change or access loss. |
| Generation | Number assigned to a load by the client adapter. Discard responses from older generations. |
| Live store | Store accepting only versioned objects. |
| Transactional outbox | Table recording events in the same transaction as business changes. A worker publishes the events to the realtime stream. |
| Resync | Reloading the affected scope when the client cannot resume the event stream. |
| Idempotency-Key | Header identifying a write operation so retries can avoid duplicate records. |

## 4. Process and quality

| Term | Meaning |
|---|---|
| ADR | Architecture Decision Record. Captures context, decision, alternatives and consequences. |
| SRS | Software Requirements Specification. |
| V&V | Verification and Validation. Checks conformance to specifications and fitness for intended use. |
| Baseline | Source commit used for verification. The previous baseline was `5e23db61`. |
| PASS / FAIL / NOT RUN / BLOCKED | Verification outcomes. BLOCKED indicates a prerequisite, environment, approval or dependency prevents verification or release. |
| Pilot | Limited trial without a production commitment. |

## 5. Verification and limitations

Section 3 draws on [ADR-0007](../09-decisions/0007-normalized-entity-contract.md), [ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md) and [ADR-0009](../09-decisions/0009-cursor-pagination-standard.md). Most concepts in section 3 remain unimplemented at the baseline.

## Change history

- 2.0.1 (2026-12-30) — Translated the document into English.

- 2.0.0 (2026-12-30) — Rewrote the glossary in Vietnamese, added data and synchronization terms, and updated the baseline.
- 1.0.0 (2026-11-19) — Standardized the content and verified the baseline.
