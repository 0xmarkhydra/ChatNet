---
document_id: QA-PLAN-001
title: Quality Assurance Plan
version: 1.1.0
status: Draft
owner: Quality Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: IEEE 730-2026; ISO/IEC/IEEE 12207:2026
---

# Quality Assurance Plan

## Summary

Separate automated build evidence from business acceptance and operational readiness.

## 1. Scope and audience

Test engineers, reviewers and release owners. Source reference: [.github/workflows/web-pwa-ci.yml:23](../../.github/workflows/web-pwa-ci.yml#L23).

## 1.1.Purpose

This plan defines how quality activities are selected, executed, evidenced and reported for ChatNet. It is tailored to the Web/PWA, Electron Desktop, Flutter client and Go backend.

## 2. Quality objectives

- Functional correctness and requirement coverage.
- Security and privacy enforcement across services and clients.
- Data integrity and safe migrations.
- Realtime reliability and idempotent mutations.
- Responsive, accessible and visually consistent UX.
- Platform-specific native behavior and release integrity.
- Maintainability through explicit module and API boundaries.

No numeric availability, latency, error-rate or recovery targets are approved in this source baseline. SLOs require product/operations approval.

## 3. Quality roles

| Role | Responsibility |
|---|---|
| Product owner | Approves scope, acceptance criteria and release decision |
| Engineering owner | Owns implementation quality and technical risk |
| QA owner | Maintains test plan, test data, execution evidence and defect triage |
| Security reviewer | Reviews threat model, authorization, privacy and high-risk controls |
| Platform owner | Verifies Web, Desktop and Mobile platform behavior |
| Release owner | Confirms signed artifacts, CI evidence, rollback and go/no-go |

## 4. QA lifecycle

1. Derive test conditions from approved requirements and risks.
2. Identify affected service/client boundaries and test data.
3. Design positive, negative, boundary, concurrency and recovery cases.
4. Run unit/component tests, service integration tests and browser/native tests.
5. Run visual, accessibility, security and performance checks where relevant.
6. Capture commit/build, environment, command, result, logs and sanitized evidence.
7. Triage defects by severity and affected requirement.
8. Re-run regressions and record residual risks.
9. Obtain product/security/release signoff for the declared release scope.

## 5. Test environments

- Unit tests: isolated runtime and deterministic fixtures.
- Backend integration: disposable PostgreSQL and Redis.
- Web browser: Chromium/Playwright and supported browser matrix.
- Desktop: packaged Electron on Windows and macOS, including native permissions and OS notification behavior.
- Mobile: Flutter test environment and physical Android/iOS devices for platform-specific behavior.
- External integration: test accounts for LiveKit, OneSignal, email, S3-compatible storage and AI provider.

Do not use production user data as routine test fixtures.

## 6. Evidence rules

See [test records](TEST_DOCUMENTATION.md) for execution, incident, status and completion templates.

Each execution record must include:
- test ID and requirement ID;
- commit SHA and build artifact identity;
- OS, browser/device and viewport;
- environment and provider configuration category, excluding secret values;
- command or manual steps;
- PASS / FAIL / NOT RUN / BLOCKED result;
- logs, screenshots or video with sensitive data redacted;
- defect/issue reference and reviewer.

## 7. Exit criteria

A release scope is eligible for review only when:
- all P0 requirements have an approved verification result;
- no open release-blocking security/data-integrity defect remains;
- migration and rollback risks are understood;
- platform-specific smoke tests are complete;
- signing/notarization requirements are satisfied for public installers;
- hosted CI and local CI results are separately reported;
- product, security and release owners approve residual risks.

A green TypeScript build alone is not an exit criterion.

## 8. Current execution status

This documentation workstream did not execute product tests, browser tests, native builds, database migrations or hosted CI. Those results remain NOT RUN for this workstream. Existing historical test reports retain their original dates and baselines.

## 9. Changes in regression scope

Use commit-pinned QA inputs: [travel privacy](../../backend/cmd/feed/travel_privacy_integration_test.go), [realtime reconnect](../../frontend/src/app/hooks/useAppRealtime.reconnect.test.tsx), [Flutter invitation/presence interactions](../../mobile/test/contacts_screen_parity_test.dart), and [Flutter Web CI](../../.github/workflows/flutter-web-ci.yml). Identify whether each run is a fixture, integration test or device acceptance; do not merge these evidence classes. The scope excludes features introduced only on unmerged branches.

## Verification and limitations

QA confirms scope, domain owners resolve defects and reviewers verify evidence. Carry unresolved risks into the release decision. Runtime checks: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.1 (2026-11-19) — Linked test documentation from section 6.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.2 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
