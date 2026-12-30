---
document_id: ARC-DEP-001
title: ChatNet deployment architecture
version: 2.0.1
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# ChatNet deployment architecture

## Summary

The source contains two packaging configurations. First: Docker Compose with Nginx, one multi-process backend container, PostgreSQL and Redis. Second: one image for the Gateway plus SPA and one image per service. Which configuration production uses, which commit it runs and whether it is healthy must come from the hosting platform, not from the Dockerfiles. Diagrams are in [architecture diagrams section 4](ARCHITECTURE_DIAGRAMS.md#4-triển-khai).

## 1. Scope and audience

Describes the deployment mechanisms present in the source at the baseline. It does not claim that production is healthy, runs this commit or is fully monitored. Audience: Operators, Platform Engineering, Security.

## 2. Local Docker Compose

`docker-compose.yml` declares four services:

| Service | Image / build | Responsibility | Exposure |
|---|---|---|---|
| `postgres` | `postgres:16-alpine` | Durable database | Internal Compose network |
| `redis` | `redis:7-alpine` | Realtime, presence, short-lived coordination | Internal Compose network |
| `backend` | `Dockerfile.backend` | Builds and runs Auth, Chat, Feed, Translation, Call, Gateway | Internal Compose network |
| `frontend` | `Dockerfile.frontend` | Builds Vite, serves through Nginx | Host `8080:8080` |

PostgreSQL and Redis use named volumes and `healthcheck`s that gate backend startup. The frontend waits only for the backend to start, not for `/api/health`. Check readiness separately after startup.

<a id="3-container-backend-nhiều-tiến-trình"></a>
## 3. Multi-process backend container

`Dockerfile.backend` builds six binaries: `auth`, `chat`, `feed`, `translate`, `call`, `gateway`. `backend-run.sh` runs the services on ports 8081–8085 and points the Gateway's upstream URLs at `127.0.0.1`. The runner checks child processes about every 2 seconds (`backend-run.sh:48`). When a child stops, the runner exits non-zero so the platform can restart it (`backend-run.sh:44–45`). Restart depends on the platform policy. This is a multi-process topology inside one container ([ADR-0004](../09-decisions/0004-multi-process-backend-container.md)).

## 4. One image per service

| File | Content | Port |
|---|---|---|
| `Dockerfile` | Builds the frontend (runs `check:pwa`, `check:session`, `check:incoming-sound`, `check:onesignal`, `check:call-live`) and the Gateway. The Gateway serves the static SPA through `STATIC_DIR=/app/public`. | 8080 |
| `Dockerfile.auth` | `auth` binary | 8081 |
| `Dockerfile.chat` | `chat` binary | 8082 |
| `Dockerfile.feed` | `feed` binary | 8083 |
| `Dockerfile.translate` | `translate` binary | 8084 |
| `Dockerfile.call` | `call` binary | 8085 |

The Gateway finds services through `AUTH_URL`, `CHAT_URL`, `FEED_URL`, `TRANSLATE_URL`, `CALL_URL`, defaulting to `http://localhost:808x` (`backend/cmd/gateway/main.go:27–31`). Images run as a non-root user (`adduser -D -H app`). In this configuration no Nginx sits in front of the Gateway; security headers and unbuffered SSE depend on the Gateway and the platform ingress.

## 5. Frontend container (Compose)

`Dockerfile.frontend` installs dependencies, builds, runs the PWA/session/notification/call checks, then copies the bundle into Nginx. `frontend-nginx.conf.template` serves the SPA and proxies `/api/` to `BACKEND_URL`. The proxy forwards WebSocket upgrade headers, disables buffering and caching for the API stream and sets a long read timeout. The clipboard-image proxy route disables access logging because its URL may carry temporary signed object-storage parameters. `frontend-nginx-security-headers.conf` declares CSP, frame denial, `nosniff`, referrer policy, permissions policy and HSTS.

## 6. Port map

| Component | Default port | Notes |
|---|---:|---|
| Gateway | 8080 | Public API, SPA fallback |
| Auth | 8081 | |
| Chat | 8082 | Includes SSE `/api/events` |
| Feed | 8083 | Includes Marketplace, Travel |
| Translation | 8084 | |
| Call | 8085 | |
| Frontend Nginx | 8080 | Compose configuration only |

## 7. External dependencies

PostgreSQL, Redis, S3-compatible object storage, LiveKit, OneSignal, email and an AI provider, depending on the features enabled in the environment. A missing provider configuration must not be read as successful delivery; the application must report unavailability instead of faking success. Environment variables are in [ENVIRONMENT_CONFIGURATION](../08-operations/ENVIRONMENT_CONFIGURATION.md).

## 8. Operational security notes

- Production secrets MUST come from a secret-management mechanism and are never committed.
- Production S3 buckets and objects MUST be private.
- API and stream routes keep proxy headers and unbuffered behavior.
- Access logs must not expose signed URL queries or tokens. The SSE token travels in the query string (`frontend/src/app/hooks/useAppRealtime.ts:163`). The Nginx template disables access logging only for the clipboard-image route and has no rule for `/api/events`. In the per-service configuration, logging depends on the ingress. Environment evidence is needed. See the [THREAT_MODEL](../06-security/THREAT_MODEL.md).
- CSP and security headers need browser testing against a real environment.
- Database backup and restore, Redis durability (needed if Redis Streams are used per [ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md)) and object-store recovery targets need their own runbooks.

## 9. Deployment evidence still missing

- The running frontend and backend commit or build, and which packaging configuration is used (section 3 or 4).
- Domains and internal service mapping.
- Successful health checks and smoke tests.
- Secret rotation and access policy.
- Database backup and restore records.
- Rollback and recovery evidence.
- Availability of LiveKit, OneSignal, email and the AI provider.

## 10. Readiness and observability boundary

The Gateway health endpoint checks internal service health (`backend/cmd/gateway/main.go`). The runner checks that processes are alive. Application readiness, provider availability and stream delivery to clients need separate evidence. Check stream duration, restart count, reconnect load and latency on the real ingress.

## 11. Verification and limits

Read at `5e23db61`: `docker-compose.yml`, `Dockerfile`, `Dockerfile.{backend,frontend,auth,chat,feed,translate,call}`, `backend-run.sh`, `backend/cmd/gateway/main.go:27–31`. The merge to `a868c2c7` changed `backend/cmd/gateway/main.go` (two entity routes); lines 27–31 are unchanged. The `fix/web-proxy-dns` changes to `frontend-nginx.conf.template` and `Dockerfile.frontend` were already present at `5e23db61`, so the merge changed neither file. Images were not built or run (NOT RUN).

## Change history

- 2.0.1 (2026-12-30) — Translated to English. Noted the merged Gateway change.
- 2.0.0 (2026-12-30) — Rewritten for `5e23db61`. Added the per-service image configuration (section 4), SSE token note and Redis Streams note. Linked the diagrams.
- 1.0.1 (2026-12-15) — Reconciled architecture and security evidence at `16071abb`.
- 1.0.0 (2026-11-19) — Normalized content and reconciled with the baseline.
