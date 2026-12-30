---
document_id: OPS-DEPLOY-001
title: Deployment and Operations
version: 1.2.1
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Deployment and Operations

## Summary

Use the release revision and effective routing to isolate failures before restarting services.

## 1. Scope and audience

Operators, service owners and release engineers. Source reference: [backend/cmd/gateway/main.go:41](../../backend/cmd/gateway/main.go#L41).

## 2. Deployment paths

[Compose](../../docker-compose.yml#L1) declares local dependencies. [The backend launcher](../../backend-run.sh) starts service processes. [Nginx](../../frontend-nginx.conf.template#L17) uses a resolver with a 10-second validity window, [forwards requests](../../frontend-nginx.conf.template#L29) and [disables buffering](../../frontend-nginx.conf.template#L37) on the streaming path. Test resolution again after a backend replacement.

## Runbook

| Trigger | Investigation and containment | Recovery evidence |
|---|---|---|
| Web or health failure | Pause rollout. Correlate release ID with Nginx, Gateway, upstream health and dependencies. | Healthy components and a successful authenticated test transaction |
| Missing chat updates | Compare stored messages with acknowledgements. Check SSE reconnects, Redis and proxy buffering. | Two clients converge without duplicate messages |
| Media, calls or translation | Check permissions, network, provider and consent with test accounts. Redact signed URLs. | Authorized flow works and a denied operation stays denied |
| Migration failure | Stop rollout. Identify the failed transaction and database compatibility. | Reviewed fix or rollback tested against a representative copy |
| Data restoration | Restore a backup in isolation, measure recovery time and inspect integrity. | Recorded recovery point, elapsed time and owner approval |

## 3. Image boundaries

[React/PWA](../../Dockerfile.frontend) and [Flutter Web](../../mobile/Dockerfile#L19) use separate builds. Confirm the effective API endpoint for each. [Backend startup](../04-backend/DATABASE_MIGRATIONS.md) follows embedded SQL execution order. Do not infer the deployment topology from image names alone.

## 4. Contacts entity route monitoring

Scope: `GET /api/v1/entities/friends` and `/api/v1/entities/friends/requests`, compared to corresponding `/api/friends` and `/api/friends/requests` reads. Keep the same fixture size, account state, client, compression, network and observation interval for both groups. Record release SHA, route family and cohort; never log authorization headers, SSE query strings, user IDs or response bodies.

| Metric | Measurement and rollback signal |
|---|---|
| Bytes per response | Record encoded payload bytes per route and load type (initial, unchanged, one change), sample size and compression; compare with the legacy control and agreed byte budget. |
| p95 latency | Measure end-to-end response duration per route and load type, with p50/p99 and request count for context; compare against the agreed p95 budget. |
| Resync and requests | Count refresh/reconnect resyncs, requests per initial load and per 20-second interval; distinguish full reloads from actual replay. Compare with legacy cohort; investigate increases. |
| 4xx/5xx | Record status-class counts and rates (denominator: route requests), separately track 404 legacy fallback, 401/403 and 5xx. Never convert authentication/authorization errors into fallback success. |
| Memory | Measure client working set and Redis load under the approved replay ceiling only if that feature is implemented; report unavailable metrics as NOT RUN. |

AGENT-189 supplies the measured baseline; thresholds require owner approval. The present snapshot is unversioned, full-list, without 304, delta or SSE replay support; do not report those mechanisms as deployed. For a rollback, pause the rollout and use the approved control in [Release Management](RELEASE_MANAGEMENT.md#4-contacts-entity-route-pilot-agent-191). Confirm the effective client route, ordered list and request parity, mutation behavior, account isolation and reconnect convergence with synthetic accounts. Compare metrics before and after; record reason, release SHA and evidence. Do not change production without approval.

## Verification and limitations

Compare the running release, health, API origin and a representative flow. Deployment and recovery rehearsal: NOT RUN.

## Change history

- 1.2.1 (2026-12-30) — Added the Contacts pilot metrics and recovery plan (AGENT-191); runtime rollout NOT RUN.
- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Initial baseline draft.
- 1.1.0 (2026-12-15) — Distinguished React/PWA and Flutter Web deployment, proxying, health and migration paths.
