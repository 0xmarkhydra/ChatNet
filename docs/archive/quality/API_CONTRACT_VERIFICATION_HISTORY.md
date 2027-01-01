# API and event contract verification history

**Historical evidence only.** Extracted on 2026-12-31 from `API-GOV-001` version 1.3.1 (Draft, source baseline `a868c2c7182a1fbb1321e57047820b256cd67005`). The dates, results and limitations below remain tied to their original checkpoints. Relative links have been adjusted for this archive location. For current rules see [Contract governance](../../03-interfaces/CONTRACT_GOVERNANCE.md).

## Historical inventory note

Version 1.2.x of this document recorded 216 inventoried operations, which disagreed with the 177 in the API catalog; the re-inventory at `a868c2c7` establishes the current figure (497 public operations, `node docs/03-interfaces/verify-inventory.cjs`).

## 5. Verification record and future quality gates

Checked on 2026-11-19 against both contracts at version `0.1.1` of baseline `40c1f1b`, using Python `jsonschema` 4.26.0. Publisher schemas were used only for checking; no dependency or CI was added to the repository.

| Artifact | Validator / source | Result |
|---|---|---|
| [OpenAPI 3.2.1](../../03-interfaces/openapi.json) | JSON Schema Draft 2020-12. [OAS 3.2 schema-base](https://spec.openapis.org/oas/3.2/schema-base/2026-11-12) and its schema/dialect/meta references. | PASS for JSON structure and Schema Objects within the file |
| [AsyncAPI 3.1.0](../../03-interfaces/realtime.asyncapi.json) | JSON Schema Draft 7. [Bundled schema 3.1.0 without $id at e27a97f](https://github.com/asyncapi/spec-json-schemas/blob/e27a97f/schemas/3.1.0-without-%24id.json) from the AsyncAPI Initiative. | PASS for JSON structure within the file |

Nine synthetic fixture checks also passed. They cover health with a missing component, Checkout with an extra `status` field, SSE `friend.updated` with `conversationId` 0, optional Call fields and the empty `session-revoked` payload.

A schema and fixture PASS does not prove runtime payload match, authorization, code-generation fitness or full route and event coverage. Those still need separate evidence.

<a id="51-bản-ghi-lịch-sử-openapi-020-không-áp-dụng-cho-rebaseline-16071abb"></a>
### 5.1 Historical record: OpenAPI 0.2.0 (does not apply to the 16071abb rebaseline)

Checked on 2026-11-19 at baseline `40c1f1b`. Version `0.2.0` added 177 inventoried operations taken from the [API catalog](../../03-interfaces/API_CATALOG.md). Each has an `operationId`, a service tag, unverified `string` path parameters and a `default` response marked as not modeled. No schema, status code or auth requirement was inferred. The three reconciled operations from `0.1.1` were unchanged.

| Check | Method | Result |
|---|---|---|
| OAS 3.2 structure | `jsonschema` with [schema-base 2026-11-12](https://spec.openapis.org/oas/3.2/schema-base/2026-11-12), installed in a temporary directory, not added to the repository | PASS, 0 errors |
| Internal consistency | Unique `operationId`. Every `{x}` path parameter declared. No two pattern-equivalent paths | PASS (180 operations) |
| Source routes versus catalog | Compare `"METHOD /path"` in `backend/cmd/*` (tests excluded) with the per-service catalog tables | Auth 22/22, Call 19/19, Translation 4/4, Chat 108/108, Feed 31/31. No route differs |
| Catalog versus OpenAPI | Count `/api/*` operations | 180/180 |
| Gateway versus OpenAPI | Every `/api/*` path (except `/api/health`, handled by the Gateway) must match a `mux.Handle` pattern in the [Gateway](../../../backend/cmd/gateway/main.go), longest pattern wins, and the target proxy matches the service tag | PASS, 179 operations, 0 differences |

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

Run `uv run --script docs/03-interfaces/verify-asyncapi-payload.py` from the repository root. This validates payloads using the JSON Schema in [AsyncAPI](../../03-interfaces/realtime.asyncapi.json), independently from the source inventory. Cases cover all observed discriminators, the type-only presence frame, future discriminators without a conversation ID, and the empty session-revoked payload. See the [Chat SSE writer](../../../backend/cmd/chat/main.go) and [presence publisher](../../../backend/cmd/chat/presence.go). Publisher-schema validation is a separate document-structure check.
