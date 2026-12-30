---
document_id: OPS-DEPLOY-001
title: Deployment and Operations
version: 1.2.0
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

## Verification and limitations

Compare the running release, health, API origin and a representative flow. Deployment and recovery rehearsal: NOT RUN.

## Change history

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Initial baseline draft.
- 1.1.0 (2026-12-15) — Distinguished React/PWA and Flutter Web deployment, proxying, health and migration paths.
