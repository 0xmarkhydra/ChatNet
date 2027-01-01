---
document_id: OPS-DEPLOY-001
title: Deployment and Operations
version: 1.2.3
status: Draft
owner: Platform Engineering
baseline_commit: 3a8264654e6b3cf62ba623b3e51f43814152b18c
last_updated: 2026-12-31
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

Scope: `GET /api/v1/entities/contacts` compared to legacy Contacts reads. The separate friends and requests routes remain unversioned snapshots. Keep the same fixture size, account state, client, compression, network and observation interval for both groups. Record release SHA, route family and cohort; never log authorization headers, SSE query strings, user IDs or response bodies.

| Metric | Measurement and rollback signal |
|---|---|
| Bytes per response | Record encoded payload bytes per route and load type (initial, unchanged, one change), sample size and compression; compare with the legacy control and agreed byte budget. |
| p95 latency | Measure end-to-end response duration per route and load type, with p50/p99 and request count for context; compare against the agreed p95 budget. |
| Resync and requests | Count refresh/reconnect resyncs, requests per initial load and per 20-second interval; distinguish full reloads from actual replay. Compare with legacy cohort; investigate increases. |
| 4xx/5xx | Record status-class counts and rates (denominator: route requests), separately track 404 legacy fallback, 401/403 and 5xx. Never convert authentication/authorization errors into fallback success. |
| Memory | Measure client working set and Redis load under the approved replay ceiling only if that feature is implemented; report unavailable metrics as NOT RUN. |

AGENT-189 supplies the measured baseline; thresholds require owner approval. The Contacts pilot supports versions, keyset pagination and conditional 304 responses. SSE supports replay and resync. Local fixtures measure Contacts deltas, client request counts and memory. Physical-device and production measurements remain unverified. See the [pilot measurements](../archive/quality/CONTACTS_PILOT_MEASUREMENTS.md). For a rollback, pause the rollout and use the control in [Release Management](RELEASE_MANAGEMENT.md#4-contacts-entity-route-pilot-agent-191). Confirm route selection, list parity, mutation behavior, account isolation and reconnect convergence with synthetic accounts. Record reason, release SHA and evidence. Do not change production without approval.

## Verification and limitations

Compare the running release, health, API origin and a representative flow. Deployment and recovery rehearsal: NOT RUN.

## Change history

- 1.2.3 (2026-12-31) — Recorded C local Contacts evidence and preserved archive link; physical devices, production and rollout remain unverified.

- 1.2.1 (2026-12-30) — Added the Contacts pilot metrics and recovery plan (AGENT-191); runtime rollout NOT RUN.
- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Initial baseline draft.
- 1.1.0 (2026-12-15) — Distinguished React/PWA and Flutter Web deployment, proxying, health and migration paths.
