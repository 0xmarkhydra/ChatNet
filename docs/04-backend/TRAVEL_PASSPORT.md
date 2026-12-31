---
document_id: BE-TRAVEL-001
title: Travel Passport
version: 1.1.0
status: Draft
owner: Social Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Travel Passport

## Summary

Trip visibility varies by viewer, sharing choice and bilateral blocks.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/feed/travel_routes.go:110](../../backend/cmd/feed/travel_routes.go#L110).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| Trip | UUID identity | Owner or visitor | travel.updated | after and limit |

### Proposed changes

Isolate owner and visitor projections. Refresh only the authorized travelScope. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

See the [private journey contract](TRAVEL_PRIVATE_API.md).

| Method and path | Purpose |
|---|---|
| GET /api/feed/travel/catalog | Geography catalog |
| GET /api/feed/travel/passports/{username} | Ownership-aware Passport summary |
| GET /api/feed/travel/passports/{username}/trips | List owner trips or shared trips visible to a visitor |
| PUT /api/feed/travel/me/settings | Change own visibility |
| PUT /api/feed/travel/me/trips/{id} | Write an own trip identified by UUID |
| DELETE /api/feed/travel/me/trips/{id} | Delete an own trip |

[Route registration and paging](../../backend/cmd/feed/travel_routes.go) require a cached authenticated session. Trip reads default to 20, permit 1–100, and use UUID `after` with `nextCursor` in the response. Both reads check bilateral blocks. No visitor trip list is available unless the owner chooses details, and only shared trips are returned to visitors. Default visibility is counts; private summaries for visitors omit travel details. Summary trip counts use shared trips, even for an owner; the owner's dedicated list includes unshared trips. Summary and list use no-store and Repeatable Read, read-only transactions.

[Passport SQL](../../backend/internal/database/migrations/028_travel_passport.sql) defines settings and per-user trips with a composite primary key, ordered dates, one current trip per user and supporting indexes. [Check-in parsing](../../backend/cmd/feed/travel_checkin.go) and [geography](../../backend/cmd/feed/travel_geography.go) handle travel evidence; Passport does not make private post locations public. See [summary and write handlers](../../backend/cmd/feed/travel_passport.go), [privacy tests](../../backend/cmd/feed/travel_privacy_integration_test.go), [scale test](../../backend/cmd/feed/travel_scale_integration_test.go) and the [migration runner](../../backend/internal/database/migrate.go). Test presence is not evidence of production validation.

## Verification and limitations

Check [travel invalidation](../../backend/cmd/feed/travel_realtime.go#L31). Make the passport private and request details as another user. Runtime tests: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-12-15) — Documented the baseline Passport surface and the boundary with PR #493.
