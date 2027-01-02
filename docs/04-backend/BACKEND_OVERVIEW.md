---
document_id: BE-OVW-001
title: Backend Services and Ownership
version: 1.2.0
status: Draft
owner: Backend Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Backend Services and Ownership

## Summary

Gateway routes traffic. Each service enforces the permissions and data rules for its resources.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/gateway/main.go:41](../../backend/cmd/gateway/main.go#L41).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| Health | Read time | Upstream components | None | Single response |

### Delivery contract

See the [realtime catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md) for delivery and recovery, and the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md) for HTTP behavior.

## 1.1. Technology baseline

- Language: Go 1.23.
- HTTP stack: standard library net/http ServeMux with method/path patterns.
- Database: PostgreSQL through pgx/v5.
- Cache/realtime primitives: Redis through go-redis/v9.
- Authentication: JWT v5 and shared auth/session middleware.
- Calling: LiveKit protocol integration.
- Cryptography helpers: golang.org/x/crypto and client-side noble/MLS libraries.
- Object storage: S3-compatible adapter.
- Push: OneSignal adapter.
- Email: configured Resend-compatible mail provider.
- AI: server-configured translation provider integrations.

## 2. Executable services

| Service | Default port | Main source | Responsibility |
|---|---:|---|---|
| Gateway | 8080 | backend/cmd/gateway | Reverse proxy, health endpoint and SPA fallback |
| Auth | 8081 | backend/cmd/auth | Registration, login, sessions and E2EE device/key-package endpoints |
| Chat | 8082 | backend/cmd/chat | Messaging, conversations, profile, contacts, privacy, media, groups and SSE |
| Feed | 8083 | backend/cmd/feed | Posts, comments, reactions, stories, topics, Travel Passport, moderation and marketplace |
| Translation | 8084 | backend/cmd/translate | Text and UI translation |
| Call | 8085 | backend/cmd/call | Calls, LiveKit credentials, participant state and call translation |

In the Docker deployment source, these binaries are built separately but launched as child processes in one backend container by backend-run.sh. The Gateway is the container-facing HTTP entrypoint.

## 3. Shared packages

| Package | Purpose |
|---|---|
| devseed | Local development seed data |
| routecontract | Go route extraction and contract comparison |
| authx | JWT claims, session middleware and cached session checks |
| config | Environment variable helpers |
| database | PostgreSQL pool, base schema and embedded migrations |
| httpx | JSON/error response helpers |
| languagecatalog | Language metadata |
| mailer | Email delivery |
| mediax | Media helpers and clipboard-image proxy |
| objectstore | S3-compatible storage |
| observability | Changed snapshot reporting for backend metrics |
| onesignalx | Push notifications |
| ratelimit | Redis-backed request limiting |
| redisx | Redis connection and helpers |
| searchx | Search support |

Service-local business rule packages are Chat [contacts](../../backend/cmd/chat/internal/contacts) and [profile](../../backend/cmd/chat/internal/profile), and Feed [marketplace](../../backend/cmd/feed/internal/marketplace), [travel](../../backend/cmd/feed/internal/travel) and [social](../../backend/cmd/feed/internal/social). Their production dependencies are Go standard-library packages only. The HTTP handlers retain authorization, database transactions and external I/O; these modules are not independent deployable services.

## 4. Service-to-service and data dependencies

All services use the configured PostgreSQL database and Redis as required by their handlers. Gateway proxies public paths to each service. Media flows use objectstore; call flows use LiveKit; push and email use provider adapters; translation uses a configured AI provider.

Chat durable delivery uses a [PostgreSQL transactional outbox](../../backend/cmd/chat/realtime_outbox.go) and bounded [Redis Streams](../../backend/cmd/chat/realtime_stream.go) for SSE replay; transient signals use Redis Pub/Sub. No separate message broker is introduced by this implementation.

## 5. API ownership

The Gateway route map is maintained in backend/cmd/gateway/main.go. Service route registrations are in each service's main.go and, for marketplace, backend/cmd/feed/marketplace.go.

See [API catalog](../03-interfaces/API_CATALOG.md). The catalog is source-derived and not a complete OpenAPI contract.

## 6. Backend quality evidence

Backend Go tests are organized alongside service packages. The Web/PWA workflow contains a backend job using PostgreSQL and Redis services for an integration test. The Desktop foundation workflow also contains a backend contract/disposable-database job.

The existence of tests and workflow definitions does not establish that they passed for the current branch or that production dependencies are available. See [CI quality gates](../07-quality/CI_QUALITY_GATES.md).

## 7. Known architecture risks

- Chat service currently contains many domain responsibilities.
- Gateway and service route declarations are manually maintained.
- Realtime event payloads lack a complete versioned contract.
- Several security and cross-service policies need real provider/device acceptance.
- Production SLOs, tracing, backup and restore objectives are not established by source inspection alone.

## Source inventory

The package table above covers every direct package under `backend/internal` at this commit. Feed also owns public topics, nearby posts, activity notifications and Travel Passport. Non-`main.go` registrations include [scheduled messages](../../backend/cmd/chat/scheduled_messages_http.go), [Travel Passport](../../backend/cmd/feed/travel_routes.go) and [Marketplace](../../backend/cmd/feed/marketplace.go); consult the [Gateway](../../backend/cmd/gateway/main.go) independently for reachability.

Sources: [Go modules](../../backend/go.mod), [container launcher](../../backend-run.sh), [shared packages](../../backend/internal), [Feed entry point](../../backend/cmd/feed/main.go).

## Verification and limitations

Compare routing with the API catalog. Disable one upstream in a test environment and verify health recovery. Runtime tests: NOT RUN.

## Change history

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Reconciled scope with 16071abb.
