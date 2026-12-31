---
document_id: API-ERR-001
title: HTTP Error Catalog
version: 1.3.0
status: Draft
owner: API Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: RFC 9110
---

# HTTP Error Catalog

## Summary

Inspect Content-Type before parsing a failure. An interrupted write may have committed. Reconcile it before retrying.

## 1. Scope and audience

API maintainers, client developers and QA engineers. Source reference: [backend/cmd/chat/media_access.go:149](../../backend/cmd/chat/media_access.go#L149).

## 2. Response formats

| Source | Representation | Required client behavior |
|---|---|---|
| [httpx.Error](../../backend/internal/httpx/httpx.go) | JSON string field error | Treat the message as display text. It is not a stable programmatic code. |
| [JWT](../../backend/internal/authx/jwt.go) and [session checks](../../backend/internal/authx/session.go) | 401 or 503 may be plain text | Distinguish invalid credentials from an unavailable session service. |
| [Gateway health](../../backend/cmd/gateway/main.go#L41) | 503 with status, service and components | Use the dedicated health decoder. |
| [Marketplace](../../backend/cmd/feed/marketplace.go#L91) | 400, 409 or 503 | Keep the original idempotency key for the same checkout. An optional `cartSignature` rejects a changed cart before creating an order. |
| [Realtime](REALTIME_EVENT_CATALOG.md) | Named frames after opening the stream | Treat session-revoked separately from a transport failure. |

## 3. Observed status codes

The scanner collects literal status values and net/http constants in production handlers. Middleware, computed values and external providers may add outcomes.

| Service | Observed HTTP errors |
|---|---|
| Auth | 400, 401, 403, 404, 409, 410, 429, 500, 502, 503 |
| Chat | 400, 401, 403, 404, 409, 410, 413, 415, 416, 423, 428, 429, 500, 502, 503 |
| Feed | 400, 401, 403, 404, 409, 410, 413, 416, 429, 500, 502, 503 |
| Call | 400, 401, 403, 404, 409, 429, 500, 503 |
| Translation | 400, 404, 409, 502, 503 |
| Gateway | 502, 503 |

## 4. Handling rules

| Status | Interpretation and response |
|---|---|
| 400, 413, 415, 416 | Check input, body size, media type or byte range. Correct the request before retrying. |
| 401, 403, 404 | Check session and permissions. A missing resource may be hidden by policy. Only use a legacy fallback where the adapter explicitly supports it. |
| 409, 428 | Reconcile conflicts or missing preconditions. Never overwrite a newer record blindly. |
| 410 | A verification challenge or referenced resource may have expired. Re-read authoritative state. |
| 423 | Check the [conversation lock](../../backend/cmd/chat/media_access.go#L149). Do not expose locked data. |
| 429 | Honor Retry-After if present. Back off with a bound when the header is absent. |
| 500, 502, 503 | Separate handler failure, upstream failure and temporary unavailability. Reconcile ambiguous writes. |

[Call interpretation](../../backend/cmd/call/interpretation.go) can emit an error frame after upgrade. [Feed receipts](../../backend/cmd/feed/idempotency.go) can refer to expired or deleted resources. Check each operation in [OpenAPI](openapi.json).

## 5. New entity routes

New entity routes add `code` and `requestId` beside the existing `error` string. Codes are `INVALID_REQUEST`, `INVALID_CURSOR`, `CURSOR_EXPIRED`, `NOT_FOUND` and `SERVICE_UNAVAILABLE`. The batch POST reads data and performs no write. Legacy routes retain their error format.

## 6. Proposed contract

Introduce stable machine-readable codes through a compatible rollout. Do not branch on localized messages or infer that all handlers already emit the same envelope.

## Verification and limitations

Run `node docs/03-interfaces/verify-inventory.cjs`. Test authentication, malformed requests, throttling, dependencies and uncertain write outcomes separately. Runtime checks: NOT RUN.

## Change history

- 1.3.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.2.0 (2026-12-15) — Reconciled HTTP codes, Gateway failures and WebSocket error signals.
- 1.1.0 (2026-11-19) — Added per-service status codes, observed meanings, throttling and contract limitations.
- 1.0.0 (2026-11-19) — Compared middleware, Gateway, SSE and Marketplace failures.
