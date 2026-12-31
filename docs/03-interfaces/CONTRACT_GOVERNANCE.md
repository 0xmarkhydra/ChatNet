---
document_id: API-GOV-001
title: ChatNet API and Event Contract Governance
version: 1.4.0
status: Draft
owner: API Architecture
baseline_commit: 0960fc273f8d1160b4c1edb239a8b469f15613ab
last_updated: 2026-12-31
normative_basis: "IETF RFC 9110; OpenAPI Specification 3.2.1; AsyncAPI 3.1.0; ADR-0007, ADR-0009"
---

# ChatNet API and Event Contract Governance

## Summary

When a handler changes, review method, path, auth, error codes, retry safety and client impact. Never put guessed schemas into a contract that may be used for code generation. New routes MUST follow the [data contract standard](DATA_CONTRACT_STANDARD.md) and have complete OpenAPI before merge. The current operation count comes from the [API catalog](API_CATALOG.md); other documents do not copy it.

## 1. Current state

The current backend uses Go net/http ServeMux route registrations and handler-defined request/response behavior. The Gateway route table and service route registrations are the source of truth for the committed baseline.

The [route catalog](API_CATALOG.md) and [realtime catalog](REALTIME_EVENT_CATALOG.md) describe the baseline. [OpenAPI](openapi.json) and [AsyncAPI](realtime.asyncapi.json) record which parts are reconciled and which are inventory only. Coverage figures live in those two files and the API catalog. Route presence does not establish modeled schemas for all operations, nested payloads, provider transport or runtime compatibility.

## 2. Target contract format

- New routes return entity data in the [DATA_CONTRACT_STANDARD](DATA_CONTRACT_STANDARD.md) envelope. Exceptions (tokens, export streams, redirects, aggregate counts, webhooks) are stated in OpenAPI.
- New list routes paginate per [ADR-0009](../09-decisions/0009-cursor-pagination-standard.md).
- New realtime events state their delivery class (must deliver, resync allowed, no replay) per [ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md).

- Use OpenAPI Specification 3.2.1 for HTTP request/response contracts.
- Use AsyncAPI for the verified message shape. Explicitly mark transport, ordering, authentication and recovery details outside the modeled scope.
- Keep schemas reusable and split by domain where that improves ownership.
- Keep security schemes and server URLs environment-neutral; do not commit credentials or production-only hostnames as defaults.

## 3. Contract generation rules

1. Extract the actual handler request decoder, validation, status codes and response structure.
2. Record authentication and authorization requirements per operation.
3. Record path/query/header parameters and pagination limits.
4. Record idempotency behavior and retry safety where implemented.
5. Record error codes and failure behavior from source/tests.
6. Add examples only from fixtures or safe synthetic values.
7. Validate the contract against handlers and frontend API clients.
8. Do not claim contract coverage until all public routes are represented or explicitly excluded.

## 4. Change process

An API change MUST identify:
- owning service and handler;
- request/response schema impact;
- client compatibility impact;
- authorization and privacy impact;
- migration/backfill requirements;
- tests and rollout/rollback plan.

Breaking changes SHOULD use a versioning or compatibility strategy approved by the API owner. Additive fields still require client compatibility review.

## 5. Verification and limitations

### Quality gates for integration

- Re-run structural schema validation and add parser/linter validation where the supported tooling allows it.
- Contract diff against the previous approved version.
- Route-to-spec completeness check.
- Handler-to-schema conformance tests.
- Authentication/authorization negative tests.
- Realtime event compatibility checks.
- Client API type generation or contract tests where appropriate.

### Static verification commands

Run from the repository root:

- `node scripts/api-contract-check.mjs` checks the shared source/OpenAPI public operation inventory and literal client paths for Web, Flutter and Desktop. A differing inventory or unmatched client path fails the check.
- `node scripts/check-openapi-routes.mjs` checks the source/OpenAPI operation inventory, using the same route extraction.
- `node docs/03-interfaces/verify-inventory.cjs` checks source routing and event inventory, including operation provenance.
- `uv run --script docs/03-interfaces/verify-asyncapi-payload.py` checks synthetic SSE payloads against the JSON Schema in [AsyncAPI](realtime.asyncapi.json), independently of route extraction. See the [Chat SSE writer](../../backend/cmd/chat/main.go) and [presence publisher](../../backend/cmd/chat/presence.go).

Static checks approximate source patterns. They do not establish actual route availability, client HTTP method compatibility, runtime payload conformance, authorization, code-generation fitness or full event coverage. Publisher-schema validation and runtime tests require separate evidence.

<a id="51-bản-ghi-lịch-sử-openapi-020-không-áp-dụng-cho-rebaseline-16071abb"></a>

[Historical verification records](../archive/quality/API_CONTRACT_VERIFICATION_HISTORY.md) are retained for optional reference; do not use their dated results as current release evidence.

## 6. Prohibited shortcuts

- Do not infer response schemas from handler names.
- Do not add endpoints to the spec that are not registered in source or explicitly approved as future contracts.
- Do not describe a provider's external behavior as guaranteed by ChatNet.
- Do not publish secrets, bearer tokens, signed URLs or real user data in examples.

## Change history

- 1.4.0 (2026-12-31) — Moved dated verification evidence to the archive, retained quality gates, and documented the shared static inventory check and its limitations. Draft; no approval or runtime status changed.

- 1.3.1 (2026-12-30) — Translated to English. Recorded the re-inventory figure at `a868c2c7`.
- 1.3.0 (2026-12-30) — Updated baseline. New routes must follow the data contract standard, ADR-0008, ADR-0009 and have complete OpenAPI. Stopped copying the operation count into this document.

- 1.2.1 (2026-12-15) — Added payload tests for presence and new event types.

- 1.2.0 (2026-12-15) — Recorded the Level A scope, how to rerun the inventory and the differences before the fix.
- 1.1.0 (2026-11-19) — Added the OpenAPI 0.2.0 check record, route-to-catalog and Gateway-to-service checks.
- 1.0.0 (2026-11-19) — Normalized content and reconciled with the baseline.
