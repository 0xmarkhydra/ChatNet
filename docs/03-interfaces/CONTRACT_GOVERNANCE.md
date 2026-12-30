---
document_id: API-GOV-001
title: ChatNet API and Event Contract Governance
version: 1.3.1
status: Draft
owner: API Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "IETF RFC 9110; OpenAPI Specification 3.2.1; AsyncAPI 3.1.0; ADR-0007, ADR-0009"
---

# ChatNet API and Event Contract Governance

## Summary

When a handler changes, review method, path, auth, error codes, retry safety and client impact. Never put guessed schemas into a contract that may be used for code generation. New routes MUST follow the [data contract standard](DATA_CONTRACT_STANDARD.md) and have complete OpenAPI before merge. The current operation count comes from the [API catalog](API_CATALOG.md); other documents do not copy it.

## 1. Current state

The current backend uses Go net/http ServeMux route registrations and handler-defined request/response behavior. The Gateway route table and service route registrations are the source of truth for the committed baseline.

The [route catalog](API_CATALOG.md) and [realtime catalog](REALTIME_EVENT_CATALOG.md) describe the baseline. [OpenAPI](openapi.json) and [AsyncAPI](realtime.asyncapi.json) record which parts are reconciled and which are inventory only. Coverage figures live in those two files and the API catalog. Version 1.2.x of this document recorded 216 inventoried operations, which disagreed with the 177 in the API catalog; the re-inventory at `a868c2c7` establishes the current figure (497 public operations, `node docs/03-interfaces/verify-inventory.cjs`). These specifications do not yet cover every API, nested payload, provider transport or runtime compatibility.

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

## 5. Verification record and future quality gates

Checked on 2026-11-19 against both contracts at version `0.1.1` of baseline `40c1f1b`, using Python `jsonschema` 4.26.0. Publisher schemas were used only for checking; no dependency or CI was added to the repository.

| Artifact | Validator / source | Result |
|---|---|---|
| [OpenAPI 3.2.1](openapi.json) | JSON Schema Draft 2020-12. [OAS 3.2 schema-base](https://spec.openapis.org/oas/3.2/schema-base/2026-11-12) and its schema/dialect/meta references. | PASS for JSON structure and Schema Objects within the file |
| [AsyncAPI 3.1.0](realtime.asyncapi.json) | JSON Schema Draft 7. [Bundled schema 3.1.0 without $id at e27a97f](https://github.com/asyncapi/spec-json-schemas/blob/e27a97f/schemas/3.1.0-without-%24id.json) from the AsyncAPI Initiative. | PASS for JSON structure within the file |

Nine synthetic fixture checks also passed. They cover health with a missing component, Checkout with an extra `status` field, SSE `friend.updated` with `conversationId` 0, optional Call fields and the empty `session-revoked` payload.

A schema and fixture PASS does not prove runtime payload match, authorization, code-generation fitness or full route and event coverage. Those still need separate evidence.

<a id="51-bản-ghi-lịch-sử-openapi-020-không-áp-dụng-cho-rebaseline-16071abb"></a>
### 5.1 Historical record: OpenAPI 0.2.0 (does not apply to the 16071abb rebaseline)

Checked on 2026-11-19 at baseline `40c1f1b`. Version `0.2.0` added 177 inventoried operations taken from the [API catalog](API_CATALOG.md). Each has an `operationId`, a service tag, unverified `string` path parameters and a `default` response marked as not modeled. No schema, status code or auth requirement was inferred. The three reconciled operations from `0.1.1` were unchanged.

| Check | Method | Result |
|---|---|---|
| OAS 3.2 structure | `jsonschema` with [schema-base 2026-11-12](https://spec.openapis.org/oas/3.2/schema-base/2026-11-12), installed in a temporary directory, not added to the repository | PASS, 0 errors |
| Internal consistency | Unique `operationId`. Every `{x}` path parameter declared. No two pattern-equivalent paths | PASS (180 operations) |
| Source routes versus catalog | Compare `"METHOD /path"` in `backend/cmd/*` (tests excluded) with the per-service catalog tables | Auth 22/22, Call 19/19, Translation 4/4, Chat 108/108, Feed 31/31. No route differs |
| Catalog versus OpenAPI | Count `/api/*` operations | 180/180 |
| Gateway versus OpenAPI | Every `/api/*` path (except `/api/health`, handled by the Gateway) must match a `mux.Handle` pattern in the [Gateway](../../backend/cmd/gateway/main.go), longest pattern wins, and the target proxy matches the service tag | PASS, 179 operations, 0 differences |

Comparison scope: Chat also has an internal `GET /health` and Translation has `GET /health/provider`. Both are outside OpenAPI as internal service health endpoints. The Gateway has `GET /__chatnet_copy_image`, a media helper outside `/api/*`, excluded on purpose. Marketplace routes are registered through `add()` in `backend/cmd/feed/marketplace.go` and were reconciled separately.

**Not proven:** runtime match, schema, authorization or code-generation fitness. The 9 fixtures of `0.1.1` were not rerun for this version. In 0.2.0, rule 8 is not met: 177 operations have no schema, status codes or auth requirements.

### Quality gates for integration

- Re-run structural schema validation and add parser/linter validation where the supported tooling allows it.
- Contract diff against the previous approved version.
- Route-to-spec completeness check.
- Handler-to-schema conformance tests.
- Authentication/authorization negative tests.
- Realtime event compatibility checks.
- Client API type generation or contract tests where appropriate.

## 5.2 Rebaseline 16071abb (Level A)

Run `node docs/03-interfaces/verify-inventory.cjs` from the repository root. It checks routing logic, detects new or missing routes and events, and confirms the source of each entry. The source scope is Go production handlers, extended for the Marketplace, Travel and Scheduled Messages helpers and dynamic Feed actions. Regex does not replace runtime, schema or authorization analysis.

- Before the fix: 39 public operations missing; 0 extra operations in OpenAPI; an SSE model error required conversationId on every payload, and the catalog lacked presence.changed / feed.notification.updated.
  - DELETE /api/chat/quick-replies/{key}
  - DELETE /api/conversations/{id}/scheduled-messages/{scheduleId}
  - DELETE /api/feed/travel/me/trips/{id}
  - DELETE /api/posts/{id}/comments/{commentId}/like
  - DELETE /api/posts/{id}/repost
  - DELETE /api/stories/{id}/highlight
  - DELETE /api/stories/{id}/like
  - GET /api/calls/interpretation/stream
  - GET /api/chat/quick-replies
  - GET /api/contacts/{id}/common-groups
  - GET /api/conversations/{id}/scheduled-messages
  - GET /api/feed/topics
  - GET /api/feed/travel/catalog
  - GET /api/feed/travel/passports/{username}
  - GET /api/feed/travel/passports/{username}/trips
  - GET /api/posts/{id}/comments
  - GET /api/posts/{id}/comments/{commentId}/reactions
  - GET /api/stories/highlights
  - GET /api/stories/references
  - GET /api/stories/{id}/like
  - GET /api/stories/{id}/views
  - PATCH /api/conversations/{id}/scheduled-messages/{scheduleId}
  - POST /api/calls/interpretation/session
  - POST /api/chat/stickers/create
  - POST /api/conversations/{id}/scheduled-messages
  - POST /api/feed/mentions/read-all
  - POST /api/feed/mentions/{id}/hide
  - POST /api/feed/mentions/{id}/unread
  - POST /api/posts/nearby
  - POST /api/posts/{id}/repost
  - PUT /api/chat/quick-replies/{key}
  - PUT /api/conversations/{id}/read-state
  - PUT /api/conversations/{id}/wallpaper
  - PUT /api/feed/travel/me/settings
  - PUT /api/feed/travel/me/trips/{id}
  - PUT /api/posts/{id}/comments/{commentId}/like
  - PUT /api/stories/{id}/highlight
  - PUT /api/stories/{id}/like
  - PUT /api/stories/{id}/view
- Other errors or gaps: the old Gateway table lacked GET link-preview routing; the error scan missed Gateway 502/503, Chat 416 and Feed 410; the new source route table lists the file path for each operation.

### SSE payload fixtures

Run `uv run --script docs/03-interfaces/verify-asyncapi-payload.py` from the repository root. This validates payloads using the JSON Schema in [AsyncAPI](realtime.asyncapi.json), independently from the source inventory. Cases cover all observed discriminators, the type-only presence frame, future discriminators without a conversation ID, and the empty session-revoked payload. See the [Chat SSE writer](../../backend/cmd/chat/main.go) and [presence publisher](../../backend/cmd/chat/presence.go). Publisher-schema validation is a separate document-structure check.

## 6. Prohibited shortcuts

- Do not infer response schemas from handler names.
- Do not add endpoints to the spec that are not registered in source or explicitly approved as future contracts.
- Do not describe a provider's external behavior as guaranteed by ChatNet.
- Do not publish secrets, bearer tokens, signed URLs or real user data in examples.

## Change history

- 1.3.1 (2026-12-30) — Translated to English. Recorded the re-inventory figure at `a868c2c7`.
- 1.3.0 (2026-12-30) — Updated baseline. New routes must follow the data contract standard, ADR-0008, ADR-0009 and have complete OpenAPI. Stopped copying the operation count into this document.

- 1.2.1 (2026-12-15) — Added payload tests for presence and new event types.

- 1.2.0 (2026-12-15) — Recorded the Level A scope, how to rerun the inventory and the differences before the fix.
- 1.1.0 (2026-11-19) — Added the OpenAPI 0.2.0 check record, route-to-catalog and Gateway-to-service checks.
- 1.0.0 (2026-11-19) — Normalized content and reconciled with the baseline.
