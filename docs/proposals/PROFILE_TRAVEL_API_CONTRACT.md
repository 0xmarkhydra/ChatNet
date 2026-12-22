# Travel Passport API — Backend / Frontend handoff

Status: backend implementation with bundled geographic data; frontend integration and deployment are separate steps on feat/profile-travel-backend. No changes to existing post/profile APIs, frontend or mobile. All routes use the existing authenticated Feed gateway prefix, Bearer token and the project's error envelope.

## Endpoints

| Method | Path | Result |
|---|---|---|
| GET | /api/feed/travel/catalog | version, countryCode (VN), provincesTotal, provinces[{code,name}] |
| GET | /api/feed/travel/passports/{username} | TravelPassport summary |
| GET | /api/feed/travel/passports/{username}/trips?limit=20&after=UUID | {trips: TravelTrip[], nextCursor: string or null}; limit 1–100; owner includes private trips |
| PUT | /api/feed/travel/me/settings | body and response {visibility: "private" or "counts" or "details"} |
| PUT | /api/feed/travel/me/trips/{id} | TravelTrip; client generates UUID once per trip, retries same ID; returns canonical trip |
| DELETE | /api/feed/travel/me/trips/{id} | 204, including repeated deletion |

## Summary fields

- isOwner: boolean; visibility: private/counts/details (default counts).
- catalogVersion: string ("VN-2025-07-01"); geographyVersion?: string; geographyStatus: ready/partial/unavailable/limit_exceeded/hidden.
- provincesVisited, provincesTotal, countriesCount, tripsCount, tripsThisMonth: number or null. null is hidden/unavailable, NOT zero. Province count is Vietnamese provinces only. Country counts are ISO alpha-2 distinct. tripsCount counts explicit shared trips; tripsThisMonth counts shared trips created in the UTC month.
- provinces, countries: array of {code: string, firstVisitedAt: RFC3339 date-time} or null. Code maps to catalog / locale region names. Sort by first recorded evidence then code; don't infer an actual route from the list.
- trips: up to 3 newest shared TravelTrip objects (or null); currentTrip: TravelTrip or null.
- badges: machine codes (first_checkin, ten_provinces, all_vietnam, three_countries, five_shared_trips), array or null. Derived from current eligible data; no permanent badge awards.
- badgeLevels: 30 leveled badges as {code, level: 0–5, value, goals: five ascending integers}, array or null. value counts distinct units (days, sites, provinces, countries, posts or companions) from the same eligible check-ins; the rules live in backend/cmd/feed/travel_badge_levels.go. The owner receives all 30; a details visitor receives only earned badges. Null for private/counts visitors and when geography is unavailable. Levels drop when evidence is deleted or hidden. Clients ignore unknown codes.
- Friends count, presence, biography, languages and profile data remain on existing APIs; no duplication in this service.

TravelTrip: id UUID, title string <=120, destination string <=160, startDate/endDate ISO YYYY-MM-DD, shared/current/lookingForCompanion boolean. Only one non-expired current flag per owner (409 on conflict; clear or delete the previous non-expired trip). After the inclusive UTC end date, summary/list responses expose current=false and lookingForCompanion=false; writing a past trip returns these canonical false flags. A new current-trip write releases any expired flag atomically. The currentTrip summary is only present within inclusive UTC dates and visible to guests only when shared and passport details are enabled. Trips are user-declared and never count as geographic evidence.

## Privacy and status

Owner sees details, even if private. Visitors: private -> null fields; counts -> numbers only (no denominator, codes, badges, trip details); details -> eligible public check-ins, shared trips. Bidirectional block/unknown username -> 404. No raw GPS coordinates are exposed. GET summary no-store, scoped before aggregation; catalog is system-level data. Missing boundary data -> geographyStatus unavailable, null counts, no invented visit; partial means some eligible coordinates did not resolve. limit_exceeded -> no inaccurate truncated counts; the synchronous scan is capped at 10,000 candidate posts with stored GPS or a first-line map marker, not 10,000 unique places. Text-only labels without GPS or a map marker are excluded before the cap; malformed candidate data is still validated by the service. Revisit materialized aggregates only when production load or real over-limit profiles justify it, preserving privacy and deletion reconciliation. Existing API retains current behavior: only public original posts store publication GPS; community, private, friends-only, reposts and deleted posts are excluded; free-text labels alone never count. Historical valid GPS requires coordinates, reported accuracy <=1km, capture near publication. GPS is client-reported, not device attestation. Explicit map pins in the existing first-line `📍 name [map:latitude,longitude]` format are self-declared evidence, validated for coordinate range and resolved against the same boundaries. A valid pin takes precedence over device GPS so one post contributes only one location; its evidence timestamp is the publication time, not the actual travel date. Invalid or free-text pins fall back to eligible GPS only. Neither source proves physical presence.

## Geography data and deployment

Vietnam current 34 provincial codes: Decision 19/2025/QD-TTg, effective 2025-07-01. The denominator comes from catalog length. Feed loads a bundled, checksum-verified compressed WGS84 dataset by default (34 province codes, 237 ISO alpha-2 country/territory codes). Version: hdx-vnm-2026-12-08_ne-datahub-2026-12-10. No external requests or raw coordinate uploads at runtime. Source, licenses, limitations, checksums and rebuild steps: backend/cmd/feed/traveldata/README.md. A reviewed replacement can be supplied via TRAVEL_BOUNDARIES_PATH (JSON or gzip); missing/invalid override returns unavailable, not a fake zero. The expected format is FeatureCollection with version and catalogVersion; properties countryCode (ISO alpha-2), provinceCode (Vietnam two-digit code, optional); Polygon/MultiPolygon with closed antimeridian-cut rings. At least 190 country codes including VN and all 34 provinces required.

Use only ISO region labels; omitted special/non-ISO areas and ambiguously overlapping areas are unresolved, not assigned arbitrarily. Natural Earth is generalized, especially at coastlines. Passport counts do not prove citizenship, sovereignty, actual GPS authenticity or an exact itinerary. Map attribution: GSO / OCHA HDX (CC BY-IGO) and Natural Earth / datasets-geo-countries (public domain/PDDL). The boundaries and designations do not imply United Nations endorsement.

## Frontend integration

- Query summary by encoded username; same endpoint for self and visitor. Reuse existing authenticated request transport and session lifecycle.
- Query catalog independently, use code (two-character string; preserve leading zero) as the province key. Catalog is stable per version, not tied to viewer privacy. Do not calculate a hidden denominator/progress bar from the catalog when summary.provincesTotal is null.
- geographyStatus ready -> render numbers or true empty state. partial -> render known counts with an incomplete-data note. unavailable / limit_exceeded -> show unavailable, never substitute zero. hidden -> do not fetch/render geographic details for a visitor.
- provinces and countries are null when hidden or unavailable; [] means no resolved visits. Highlight the map by codes using the existing map visual, not raw GPS or an inferred travel route. ProfileTravelPlaces currently derives pins from paged posts; gate any existing explicit-pin visualization by visibility/details and use server totals, not the loaded post count. A manually selected destination wins over the publishing device location, which avoids counting a second location just because a user posted after returning. Localize badge codes and region names using FE i18n. Do not use demo travel numbers.
- Refetch summary and trip pages after post create/delete/visibility change, trip write or privacy change; never display a cached visitor passport after block/logout/account switch. Trip list uses UUID cursor order, featured summary uses newest shared trips.
- Error statuses: 400 invalid inputs, 401 invalid/expired session, 404 blocked/not found or hidden trip collection, 409 another current trip exists, 429 rate limit, 503 temporarily unavailable. Existing auth middleware may return plain text for 401; don't assume all error responses are JSON.
- The backend intentionally does not modify the existing profile, friends or preferences contracts. The frontend branch owns its integration.

## Ownership

Backend agent: backend/cmd/feed/travel_*.go, backend/cmd/feed/main.go (mount only), backend/internal/database/migrate.go (new migration registration only), backend/internal/database/migrations/028_travel_passport.sql, this contract. Frontend agent owns feat/profile-travel-passport and all frontend paths. No self-merge.

## Verification — 2026-12-10

- Docker Go 1.23: `go build ./...` PASS; `go test ./...` PASS (default environment).
- Disposable PostgreSQL 16 + Redis 7: `go test -p 1 -count=1 ./...` PASS. Initial parallel package run caused a deadlock between existing migration/test workloads sharing a database; sequential package execution resolved this without changing legacy production code.
- All six Travel test groups PASS, including distinct province/country aggregation with isolated geometry fixtures, stale/private check-in exclusion, visibility changes, deletion reconciliation, current-trip conflict, replay and cross-owner isolation.
- Legacy opt-in tests requiring hardcoded localhost DSNs were not enabled. No production DB or production release was touched.
- Catalog uses stable two-digit codes and short names from Decision 19/2025/QD-TTg. Quang Ninh changed administrative type (city) on 2026-09-01 under Resolution 36/2026/QH16, without changing geographic area. Resolution 62/2026/QH16 changes the Hanoi/Phu Tho boundary from 2027-01-01; refresh boundary dataset before that date.
- HDX updated its resource on 2026-12-08; the old ZIP URL returned 404. The new ZIP and Natural Earth GeoJSON were downloaded, verified by SHA256 and normalized to the bundled snapshot. No runtime network dependency.
- Real-data coordinate tests and performance checks are in travel_real_geography_test.go and travel_scale_integration_test.go.
### Measured geographic verification

- Representative coordinates for every one of the 34 province codes, 8 formerly separate provinces/cities after consolidation, five international cities, and an unresolved ocean point: PASS.
- Indexed ray casting equivalence with linear scanning: PASS. Real dataset benchmark: 11,928 ns/op, 0 B/op, 0 allocs/op (Ryzen 7 8845H, Docker; not an SLA).
- Real dataset + PostgreSQL + Redis + actual mounted authenticated routes, 10,000 distinct coordinate check-ins: 448.79 ms before manual pin support, 357.24 ms in the subsequent integration run; correct deduplication, over-limit response and revoked session handling. These are local samples, not service-level guarantees. Manual pin precedence, legacy published pins without GPS, text-only exclusion and private-post exclusion passed integration testing.