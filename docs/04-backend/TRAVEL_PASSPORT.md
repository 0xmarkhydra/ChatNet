---
document_id: BE-TRAVEL-001
title: Travel Passport Backend
version: 1.0.0
status: Draft
owner: Social Platform Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Travel Passport Backend

At this baseline the Feed service exposes an authenticated Passport catalog, summary, paginated trips, visibility settings and trip writes. These are distinct from the private notes/wishlist/import and yearly analysis under open PR #493.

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

## Lịch sử thay đổi

- 1.0.0 (2026-12-15) — Documented the baseline Passport surface and the boundary with PR #493.
