---
document_id: ARC-SYS-001
title: ChatNet system architecture
version: 2.0.2
status: Draft
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# ChatNet system architecture

## Summary

One monorepo, three client lines (Web/PWA, Electron Desktop, Flutter) and five Go services behind a Gateway. Logical ownership is separate from packaging: the backend container runs several binaries, which does not prove each service is deployed independently. The main upgrade direction is a normalized data contract, resumable realtime and uniform pagination ([ADR-0007](../09-decisions/0007-normalized-entity-contract.md) to [ADR-0009](../09-decisions/0009-cursor-pagination-standard.md)).

## 1. Scope and audience

Describes source decomposition, service boundaries, client architecture, infrastructure dependencies, constraints, risks and the ISO/IEC/IEEE 42010 views. Audience: engineers, architecture reviewers, Security, Operators.

## 2. Overview

Clients call the public API through the Go Gateway. The Gateway forwards to Auth, Chat, Feed, Call and Translation. PostgreSQL holds durable data. Redis serves realtime and short-lived state. Media lives in S3-compatible object storage. LiveKit carries call media.

## 3. Source decomposition

| Area | Path | Main responsibility |
|---|---|---|
| Service | `backend/cmd/auth` | Registration, login, sessions, E2EE devices and key packages |
| Service | `backend/cmd/chat` | Conversations, messages, contacts, profile, privacy, media, groups, preferences, SSE |
| Service | `backend/cmd/feed` | Posts, comments, reactions, stories, topics, Travel Passport, moderation, marketplace |
| Service | `backend/cmd/call` | Call lifecycle, LiveKit, consent and call translation |
| Service | `backend/cmd/translate` | Text and UI translation, provider health |
| Service | `backend/cmd/gateway` | Public routing, health, SPA fallback |
| Library | `backend/internal/authx` | Authentication and session middleware |
| Library | `backend/internal/config` | Environment configuration |
| Library | `backend/internal/database` | PostgreSQL connection, schema, migrations |
| Library | `backend/internal/httpx` | HTTP helpers, response conventions, `EntityList` |
| Library | `backend/internal/routecontract` | Route contract checks |
| Library | `backend/internal/languagecatalog`, `mailer`, `mediax`, `objectstore`, `onesignalx`, `ratelimit`, `redisx`, `searchx`, `devseed` | Language catalog, email, media, object store, push, rate limiting, Redis, search, seed data |
| Web | `frontend/src/app`, `frontend/src/features`, `frontend/src/shared` | App shell, feature modules, shared code |
| Desktop | `desktop/src` | Electron Main, Preload, IPC, vault, notifications, screen capture |
| Mobile | `mobile/lib` | Flutter app. Target structure is in `docs/engineering/FLUTTER_STRUCTURE.md`; many screens are still in the `mobile/lib/` root. |

<a id="4-ranh-giới-dịch-vụ"></a>
## 4. Service boundaries

| Service | Owns | Notes |
|---|---|---|
| Gateway | Routing URL families to target services, SPA fallback | Does not replace authorization in the target service ([ADR-0006](../09-decisions/0006-per-service-authorization.md)) |
| Auth | Accounts, email verification, sessions, E2EE devices | |
| Chat | The largest domain surface: conversations, messages, read state, reactions, pins, groups, channels, invites, profile, contacts, friendships, privacy, blocks, preferences, media, push, SSE | Splitting bounded contexts needs its own ADR |
| Feed | Posts, visibility, comments, reactions, saves, mentions, stories, moderation, marketplace, travel | Marketplace and Travel are Feed subdomains, not separate services |
| Call | Calls, participants, LiveKit, call translation, call E2EE keys | |
| Translation | Text and UI bundle translation. Provider URL, model and key are configured on the server. | [ADR-0003](../09-decisions/0003-server-side-ai-provider-secrets.md) |

Table ownership and cross-service SQL access are in [SERVICE_DATA_OWNERSHIP](SERVICE_DATA_OWNERSHIP.md).

## 5. Client architecture

**Web/PWA.** React and TypeScript, built with Vite. Feature modules hold API, hooks, components and types. No shared state library; each feature keeps its own data. The PWA checks updates, session, push and offline behavior. The service worker caches only static assets.

**Desktop.** Electron Main holds privileges. Preload exposes a narrow bridge through `contextBridge`. The shared renderer calls typed APIs from `frontend/src/platform/desktop.ts`. Main checks the trusted frame before native IPC.

**Flutter.** Riverpod and Dio. No durable storage. Being built to a release candidate with five tabs: Chat, Contacts, Explore, Feed, Profile. Source presence does not prove parity with Web or store publication.

**Target client data model.** A per-session store with Has / Object / State / Sync. The `EntityStore` SDK exists (Pilot) but no screen uses it yet. See [data architecture section 4](DATA_ARCHITECTURE.md#4-mô-hình-dữ-liệu-client).

<a id="6-phụ-thuộc-dữ-liệu-và-hạ-tầng"></a>
## 6. Data and infrastructure dependencies

PostgreSQL, Redis, S3-compatible object storage, LiveKit, OneSignal (push), an email provider and an AI provider (translation). Details are in the [data architecture](DATA_ARCHITECTURE.md) and [deployment architecture](DEPLOYMENT_ARCHITECTURE.md).

## 7. Realtime and client reconciliation

Chat serves SSE at `GET /api/events`, reading from a per-user Redis Pub/Sub channel (`backend/cmd/chat/realtime.go:53`). The `update` frame has no `id:` (`realtime.go:102`, `:161`). The server does not read `Last-Event-ID`. SSE is not a durable message store and does not guarantee delivery.

Web compensates with a window of seen IDs and reloads on reconnect. While the tab is visible, a 20-second timer reloads conversations and reloads contacts when the last load is older than 60 seconds (`frontend/src/app/hooks/useAppRealtime.ts:155–161`, `:466–471`). This periodic reload is a load source in its own right. The outbox reconciles confirmed messages by conversation, sender and client ID (`frontend/src/features/chat/hooks/useChatOutboxReceiptReconciliation.ts`). Web opens two SSE connections per tab: `useAppRealtime.ts:163` and `frontend/src/features/calls/components/CallManager.tsx:100`. Flutter receives presence events through `mobile/lib/state/app_providers.dart`.

Target: Redis Streams, `Last-Event-ID`, a transactional outbox for the must-deliver event class, one connection per tab ([ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md)).

<a id="8-ràng-buộc-kiến-trúc"></a>
## 8. Architecture constraints

1. Authorization is enforced in backend handlers and middleware. Hiding things on the client is not enough.
2. The Gateway route table and service route registrations stay consistent.
3. Cross-service policy such as blocks and call membership is checked in every service involved.
4. Schema changes go through the existing migration mechanism and keep their order.
5. AI provider keys never ship in Web, PWA, Desktop or Mobile bundles.
6. Electron native capabilities are reachable only through trusted IPC.
7. The E2EE pilot and the distributed-storage proposal stay separate from production commitments.
8. New routes follow the [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md). Existing routes keep their behavior until an approved deprecation plan exists.
9. Client caches are keyed by session and viewer. One account's cache is never used for another account.

## 9. Risks and open questions

- Chat owns too many domains. Splitting services needs an ADR and a compatibility plan.
- Several services read and write each other's tables directly ([SERVICE_DATA_OWNERSHIP](SERVICE_DATA_OWNERSHIP.md)).
- The Gateway route table is maintained by hand. The Level A inventory detects drift between source and documents; it does not check handler behavior.
- Realtime payloads have no complete versioned schema. No resume.
- Unbounded lists on existing routes (`backend/cmd/chat/conversations.go:234`). Core tables have no `version` column; four tables use `version BIGINT` and `profile_notes` uses a UUID version.
- Several Go services run as child processes in one container; process supervision and health need monitoring.
- No SLOs, observability stack or recovery targets confirmed by the owner (TBD-01, TBD-06).

<a id="10-mô-tả-kiến-trúc-theo-isoiecieee-42010"></a>
## 10. Architecture description per ISO/IEC/IEEE 42010

Using the 42010 structure is not a conformance claim.

<a id="101-stakeholder-và-mối-quan-tâm"></a>
### 10.1 Stakeholders and concerns

Stakeholders come from the [product overview](../01-product/PRODUCT_OVERVIEW.md#4-stakeholder). Concerns are not yet confirmed by each stakeholder.

| ID | Concern | Main stakeholders | Related requirements |
|---|---|---|---|
| C-01 | Server-enforced authorization and authentication | Security reviewer, Backend | REQ-AUTH-003/008, NFR-SEC-001 |
| C-02 | Privacy and blocking across services | End user, Security reviewer | REQ-ID-004/008, NFR-PRIV-001 |
| C-03 | Reliable messaging, no duplicates, no false success | End user, Client | NFR-REL-001/002 |
| C-04 | Realtime convergence after disruption, consistent client data | End user, Client | REQ-CHAT-006/014, NFR-SYNC-001…005 |
| C-05 | Protection of AI provider secrets | Security reviewer, Operator | REQ-AI-001/002, REQ-CALL-003/004 |
| C-06 | Data and migration integrity | Backend, Operator | NFR-DATA-001/002 |
| C-07 | Deployment, operations, observability and recovery | Operator | NFR-OBS-001/002 |
| C-08 | Maintainability, module boundaries, scalability | Backend, Client | NFR-MAINT-001, NFR-SCALE-001, NFR-NET-001 |
| C-09 | Accessibility and usability on Web/PWA | End user, Client, QA | NFR-ACC-001/002/003 |
| C-10 | Isolation of Desktop native privileges | Security reviewer, Client | NFR-PLAT-001 |
| C-11 | Honest E2EE boundaries | Security reviewer, Product | [E2EE/MLS](../06-security/E2EE_MLS_STATUS.md). No REQ yet (TBD-03) |

### 10.2 Viewpoints

| Viewpoint | Concerns | Model type | Existing view |
|---|---|---|---|
| Context | C-01, C-02, C-05 | Boundaries, actors, data flows | [System context](SYSTEM_CONTEXT.md), [diagrams](ARCHITECTURE_DIAGRAMS.md) |
| Structure | C-01, C-03, C-08 | Source decomposition, service boundaries, routes | Sections 3–4, [API catalog](../03-interfaces/API_CATALOG.md) |
| Data | C-03, C-04, C-06, C-08 | Stores, tables, client data model, versions | [Data architecture](DATA_ARCHITECTURE.md), [data contract standard](../03-interfaces/DATA_CONTRACT_STANDARD.md) |
| Deployment | C-07 | Container topology, ports, proxies | [Deployment architecture](DEPLOYMENT_ARCHITECTURE.md) |
| Security | C-01, C-02, C-05, C-10, C-11 | Trust boundaries, threats | [Threat model](../06-security/THREAT_MODEL.md) |
| Realtime | C-04 | Channels, event types, delivery classes, resume | Section 7, [event catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md) |
| Client | C-04, C-09, C-10 | Modules, platforms, per-session store | [Frontend architecture](../05-clients/FRONTEND_ARCHITECTURE.md), [Flutter](../05-clients/MOBILE_FLUTTER.md), [Desktop](../05-clients/DESKTOP_ELECTRON.md) |

### 10.3 Correspondence rules between views

1. Service names and ports match across context, routes, runner and deployment.
2. Relationships in the data view have a foreign key or are marked as logical.
3. Every service in the Structure view appears in the Deployment view and has a Gateway entry.
4. Every concern has at least one SRS requirement, or a stated reason why not.
5. Changing a privilege boundary, deployment or data contract updates the related views and has an ADR.

### 10.4 Decision rationale

| ADR | Decision | Concerns | Status |
|---|---|---|---|
| [ADR-0001](../09-decisions/0001-electron-desktop-shell.md) | Electron for Desktop | C-10 | Recorded |
| [ADR-0002](../09-decisions/0002-sse-realtime-delivery.md) | SSE and Redis Pub/Sub | C-04 | Retrospective |
| [ADR-0003](../09-decisions/0003-server-side-ai-provider-secrets.md) | AI keys on the server only | C-05 | Policy |
| [ADR-0004](../09-decisions/0004-multi-process-backend-container.md) | Several services in one container | C-07, C-08 | Retrospective |
| [ADR-0005](../09-decisions/0005-mls-e2ee-opt-in-pilot.md) | Opt-in MLS pilot | C-11 | From existing documents |
| [ADR-0006](../09-decisions/0006-per-service-authorization.md) | Per-service authorization | C-01, C-02 | Policy |
| [ADR-0007](../09-decisions/0007-normalized-entity-contract.md) | Normalized data contract | C-04, C-08 | Proposed |
| [ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md) | SSE resume, outbox | C-04 | Proposed |
| [ADR-0009](../09-decisions/0009-cursor-pagination-standard.md) | Cursor pagination | C-04, C-08 | Proposed |

## 11. Verification and limits

Checked at `5e23db61`, with files changed by the merge to `a868c2c7` rechecked:

- The six entrypoints in `backend/cmd` match section 3. Ports 8080–8085 appear in `backend-run.sh`.
- The `backend/internal` directory matches the table in section 3.
- The lines cited in sections 7 and 9 were read directly.

The public operation count and Gateway mapping are recorded in [CONTRACT_GOVERNANCE](../03-interfaces/CONTRACT_GOVERNANCE.md) and the [API catalog](../03-interfaces/API_CATALOG.md). Foreign keys in the data view were not rechecked against `schema.sql`.

## Change history

- 2.0.2 (2026-12-30) — Cross-review fixes: version columns, polling description.
- 2.0.1 (2026-12-30) — Translated to English. Updated after the PR #633 merge.
- 2.0.0 (2026-12-30) — Rewritten for baseline `5e23db61`. Added realtime and client reconciliation, constraints 8–9, ADR-0007 to ADR-0009, NFR-SYNC/SCALE/NET in the concerns table.
- 1.1.2 (2026-12-15) — Reconciled architecture and security evidence at `16071abb`.
- 1.1.1 (2026-11-19) — Updated the Gateway route check result.
- 1.1.0 (2026-11-19) — Added stakeholders, concerns, viewpoints, correspondence rules and decision rationale per 42010.
- 1.0.0 (2026-11-19) — Normalized content and reconciled with the baseline.
