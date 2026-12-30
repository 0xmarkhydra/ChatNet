---
document_id: QA-STRAT-001
title: Risk-Based Test Strategy
version: 1.1.0
status: Draft
owner: Quality Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: ISO/IEC/IEEE 29119-1:2022; 29119-2:2021; 29119-3:2021; 29119-4:2021
---

# Risk-Based Test Strategy

## Summary

Select tests by the severity of failure and the evidence needed for acceptance.

## 1. Scope and audience

Test engineers, reviewers and release owners. Source reference: [scripts/check-openapi-routes.mjs:26](../../scripts/check-openapi-routes.mjs#L26).

<a name="1-test-levels"></a>
## 1.1. Test levels

| Level | Test focus | Evidence |
|---|---|---|
| Static | Types, lint, boundaries, registration and references | Logs with revision and baseline |
| Unit and component | Functions, hooks, widgets, reducers, loading, empty and failure states | Deterministic fixture results |
| Contract | Decode the same valid and invalid inputs in Go, TypeScript and Dart | Response, error and resulting state |
| Integration | Handlers, database, Redis and provider adapters | Before and after state, including rollback |
| End to end | Two authenticated clients, separate accounts and controlled connectivity | Redacted trace and authoritative server state |

## 2. Risk-based priorities

- P0 covers session revocation, permissions, blocking, media, messages, translation consent, IPC, secrets, migration safety and mandatory event delivery.
- P1 covers push, unread totals, visibility, moderation, search, groups, pins, offline recovery, order requests, accessibility and page limits.
- P2 covers presentation refinements and tuning after correctness. Follow the priority assigned by the SRS where more specific.

## 3. Boundary and negative testing

Exercise zero, one, maximum and maximum plus one. Distinguish omitted fields, null, Unicode, malformed and oversized inputs. Include expired sessions, wrong owners, removed members, stale cursors, reversed replies, partial outages and network loss before and after acknowledgement.

## 4. Data and concurrency

Use disposable PostgreSQL and Redis instances. Verify rollback, uniqueness, duplicate delivery, idempotency, membership transitions, unread aggregation and cleanup. Never reset a shared user database.

## 5. Platform coverage

Exercise Web/PWA on mobile and desktop viewports with permissions, offline fallback and service worker updates. Check packaged Electron on Windows x64 and macOS arm64/x64. Run Flutter widget tests and verify permissions, media and lifecycle on Android and iOS.

## 6. Visual and accessibility acceptance

Check all five locales, focus order, semantic output, keyboard operation and screen-reader announcements. Screenshots establish captured appearance only.

## 7. Reporting

Record PASS, FAIL, NOT RUN or BLOCKED by checkpoint. Include SHA, environment, input, expected and actual results, redacted evidence and retest status. Record exclusions and risk ownership. Keep unresolved P0 cases open.

## 8. Cross-domain regression

Cover [travel visibility](../../backend/cmd/feed/travel_privacy_integration_test.go), Story references in [Chat](../../backend/cmd/chat/story_reply_test.go) and [Feed](../../backend/cmd/feed/story_references_test.go), [interrupted Web writes](../../frontend/src/features/profile/lib/travelRecovery.test.ts) and [Flutter invitation rollback](../../mobile/test/contacts_screen_parity_test.dart).

## Verification and limitations

Review [cases](ACCEPTANCE_CASES.md) against the [matrix](TRACEABILITY_MATRIX.md). Test stale versions, missing objects, repeated IDs, empty lists, tombstones and late responses. Runtime acceptance: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
