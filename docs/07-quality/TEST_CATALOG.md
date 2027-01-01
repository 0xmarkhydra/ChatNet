---
document_id: QA-CAT-001
title: Test and Check Catalog
version: 1.7.0
status: Draft
owner: Quality Engineering
baseline_commit: 63969c2bd40f0df742e870a57695280e0d3aafaf
last_updated: 2027-01-02
normative_basis: "ISO/IEC/IEEE 29119-3:2021"
---

# Test and Check Catalog

## Summary

Package manifests and platform workflows own the executable checks.

## 1. Scope and audience

Test engineers, reviewers and release owners. Source reference: [frontend/package.json:18](../../frontend/package.json#L18).

## 1.1.Frontend commands

Run from frontend/. The scripts below are defined in frontend/package.json at the stated baseline.

### Build and static quality

| Command | Scope |
|---|---|
| npm run lint | Lint ratchet |
| npm run lint:report | ESLint report |
| npm run test:unit | Vitest unit/component tests |
| npm run build | TypeScript check and Web Vite build |
| npm run check:architecture | Feature dependency boundary checks |

### Authentication, session and PWA

- check:session
- check:cache
- check:pwa — simulated worker lifecycle and cache-policy cases.
- check:pwa-cache-browser — built service worker in loopback Chromium with synthetic public/private responses; requires a prior Web build and installed Chrome.
- check:offline-browser
- check:onesignal
- check:push-deeplink
- check:incoming-sound
- check:incoming-sound-browser
- check:incoming-sound-sse
- check:desktop-session
- check:desktop-notifications

### Messaging and conversations

- check:chat
- check:outbox
- check:optimistic
- check:chat-layout
- check:message-search
- check:message-search-ui
- check:message-readers
- check:chat-file-transfer
- check:message-clipboard
- check:message-clipboard-ui
- check:message-clipboard-browser
- check:chat-copy-image-proxy
- check:conversation-search
- check:categories
- check:chat-messaging-flow
- check:chat-conversation-flow
- check:scoped-state
- check:chat-scoped-ui-state

### Media, voice and translation

- check:media
- check:voice
- check:message-translation
- check:call-translation
- check:call-live
- check:call-room-display

### Feed, social and UI

- check:feed-api
- check:feed-requests
- check:social-ui
- check:smart-composer
- check:friends-redesign
- check:groups-redesign
- check:auth-redesign
- check:ui
- check:app-notifications
- check:call-ux

### E2EE

- check:e2ee-poc
- check:e2ee-pilot
- check:e2ee-auto
- check:e2ee-legacy-cutover

The E2EE commands cover different proof-of-concept and pilot paths. Their names do not imply production cryptographic acceptance.

## 2. Desktop commands

Run from desktop/ or use npm --prefix desktop:
- npm test — Node test runner over desktop/test/*.test.cjs.
- npm run build:web — build shared frontend in desktop mode.
- npm run build — build renderer and Electron directory package.
- npm run dist:mac / dist:win — distribution build commands requiring signing configuration.
- npm run dist:internal:mac / dist:internal:win — internal-only package builds.
- npm run manifest:internal — internal artifact manifest.

Desktop tests cover auth broker/vault, IPC policy, media permission, native notifications, screen capture, window lifecycle and packaging policies.

## 3. Backend commands

- `go test ./...` from `backend/` — full Go package suite. `-short` is a deliberately narrower regression and must not be labeled integration acceptance.
- For captured `go test -json` output, use `node scripts/go-test-summary.mjs <log-file>` from the repository root. Count terminal events (including subtests and repeated runs) separately from top-level tests and packages. `ok` means the stream completed without failures; `allTestsPassed` additionally requires executed tests and zero skips. Preserve SKIP and incomplete outcomes; never convert them to PASS. Keep raw execution logs outside version-controlled sources.
- Web/PWA and Desktop CI use the shared Go integration runner with fresh disposable PostgreSQL and Redis. Its primary database is `test_d`; auth upgrade uses `chatnet_auth_upgrade`. Both mock-storage integration cases are required and use loopback mocks; native application endpoints are not inherited or provisioned by this runner. Report native-service tests separately when they cannot run.
- From the repository root, `node --test scripts/ci/go-integration.test.mjs scripts/go-test-summary.test.mjs scripts/api-contract-check.test.mjs scripts/check-openapi-routes.test.mjs` checks CI runner and contract-check logic.
- `node scripts/api-contract-check.mjs` checks source/OpenAPI operations and static Web, Flutter and Desktop paths.
- `node docs/03-interfaces/verify-inventory.cjs` checks documented routing, event, error, migration, table, package and environment-name inventories and exact catalog-to-OpenAPI source locations. Requires Node 24 and Go on PATH; no database access.
- Desktop CI includes backend contract and disposable-database integration checks. The existing Web/PWA integration runner uses the shared JSON counter and blocks incomplete streams, unapproved top-level skips or any unreviewed subtest skip.
- The [integration runner](../../scripts/ci/go-integration.mjs) must run against a fresh, dedicated disposable PostgreSQL/Redis cluster. Explicit service flags are limited to IPv4 loopback (`127.0.0.1`) addresses and a dedicated `test_*` PostgreSQL base database; the checked-in GitHub Actions service uses its own `chatnet` base. The runner creates fresh integration databases and must never delete an existing database to prepare a run. Existing fixture names block the run; use a fresh isolated cluster. A local address alone is not proof of isolation. Check required executables before creating or starting fixtures; missing tools must produce BLOCKED without attempting database operations.

## 4. Mobile commands

From mobile/:
- dart analyze
- flutter test
- flutter build web --release

The current source inventory includes contact, chat, Story and other widget tests under [mobile/test/](../../mobile/test/). Physical-device acceptance remains separate.

## 5. Test evidence state

This catalog records available commands and test areas only. It does not report any of these commands as PASS for the documentation workstream. Record actual run results in a dated execution report with SHA, environment and logs.

## 6. Maintenance

When package scripts or workflow commands change, update this catalog from package.json, Go test packages, pubspec and workflow source. Do not keep removed scripts as active instructions.

## 7. Commit-pinned regression sources

| Area | Test source or workflow | Evidence scope |
|---|---|---|
| Travel | [Passport unit tests](../../backend/cmd/feed/travel_passport_test.go), [privacy integration](../../backend/cmd/feed/travel_privacy_integration_test.go), [scale integration](../../backend/cmd/feed/travel_scale_integration_test.go), [Web recovery](../../frontend/src/features/profile/lib/travelRecovery.test.ts) | Repository coverage candidates; scale test presence is not a production capacity claim. |
| Realtime and Chat | [Presence](../../backend/cmd/chat/presence_test.go), [Story reply](../../backend/cmd/chat/story_reply_test.go), [Web outbox](../../frontend/src/features/chat/hooks/useOutboxDelivery.test.ts) | Service and client regression sources. |
| Flutter Web and policy | [Flutter workflow](../../.github/workflows/flutter-web-ci.yml), [mobile policy workflow](../../.github/workflows/mobile-policy-ci.yml) | Workflow definitions; execution evidence is separate. |
| Web static and localization | [Package manifest](../../frontend/package.json) | Also includes `check:i18n`, `check:design-system`, `check:tailwind-policy` and `check:authedapp-growth`. |

## Verification and limitations

Verify command availability and tool versions. Report skipped tests separately from passing tests. Runtime checks: NOT RUN.

## Change history

- 1.6.0 (2026-12-31) — Recorded required tool readiness before creating disposable fixtures.

- 1.5.0 (2026-12-31) — Recorded disposable fixture boundaries and fail-closed creation without dropping existing databases.

- 1.4.0 (2026-12-31) — Recorded the shared Go test result counter, short-versus-integration scope and incomplete-result gate.

- 1.3.0 (2026-12-31) — Distinguished the PWA fixture check and built-worker browser smoke; no execution status assigned.

- 1.2.0 (2026-12-31) — Reconciled the full Go job and static inventory commands with the workflow; no execution or release status assigned.

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
