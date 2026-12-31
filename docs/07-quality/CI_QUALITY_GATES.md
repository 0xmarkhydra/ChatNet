---
document_id: QA-CI-001
title: Continuous Integration Quality Gates
version: 1.4.0
status: Draft
owner: Build and Quality Engineering
baseline_commit: 399eb8e0ff2528d1f47f8220e3129d9d19dacfe0
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 29119-3:2021"
---

# Continuous Integration Quality Gates

## Summary

Mobile policy checks compare changes with the target revision. The [Web CSS gate](../../.github/workflows/web-pwa-ci.yml#L48) runs independently.

## 1. Scope and audience

Test engineers, reviewers and release owners. Source reference: [.github/workflows/mobile-policy-ci.yml:25](../../.github/workflows/mobile-policy-ci.yml#L25).

## 1.1.Workflow inventory

The committed source baseline contains four GitHub Actions workflow definitions.

### Web/PWA quality gates

Source: [web-pwa-ci.yml](../../.github/workflows/web-pwa-ci.yml)

Triggers:
- push to main, dev and feat/chatnet-* branches;
- pull request to main or dev;
- manual workflow dispatch.

The workflow includes frontend lint/architecture checks, baseline ratchet checks, Vitest, TypeScript/Vite build, PWA/session/notification/chat/media/call checks, plus a backend job using PostgreSQL and Redis services for Go integration testing. The backend job pins Node 24, tests the static check scripts, checks the shared public operation inventory and client paths, then verifies the documented source inventory before running Go integration. The static inventory checks require no database access and do not establish runtime behavior. After the Web build, `check:pwa-cache-browser` runs the built service worker in a loopback Chromium fixture to verify cache policy, offline availability limits and explicit update activation.

### Desktop foundation CI

Source: [desktop-foundation-ci.yml](../../.github/workflows/desktop-foundation-ci.yml)

Triggers:
- push to feat/chatnet-desktop-electron;
- pull request to feat/chatnet-desktop-electron or dev;
- manual workflow dispatch.

The workflow defines a platform matrix for macOS arm64, macOS Intel x64 and Windows x64. It installs frontend/Desktop dependencies, runs dependency audits, Desktop tests, frontend build, Desktop build, shell smoke and platform packaging. A backend job runs contract and disposable database integration checks.

### Flutter Web release checks

[flutter-web-ci.yml](../../.github/workflows/flutter-web-ci.yml) runs for main PRs/pushes touching `mobile/**` or the workflow, plus manual dispatch. It builds the Docker release image, starts Nginx on a non-default port, and checks health, Flutter bootstrap, nested-route SPA fallback, asset cache headers, Wasm MIME type, and 404 for missing JS/assets. It neither deploys nor tests on physical devices. A docs-only diff does not match its path filters.

### Mobile engineering policy

[mobile-policy-ci.yml](../../.github/workflows/mobile-policy-ci.yml) applies to pushes or PRs targeting main/dev, plus manual dispatch, with no path filter. Node 24 runs the policy self-test; the actual diff gate applies to PRs against their base SHA and eligible pushes against their previous SHA. It is different from Dart analysis or Flutter widget tests. See [policy checker](../../scripts/mobile-policy-check.mjs), [self-test](../../scripts/mobile-policy-check.test.mjs) and [repository instructions](../../AGENTS.md).

Web/PWA likewise has no docs-only exclusion at the workflow trigger level. Its frontend job includes PR Tailwind and authenticated app composition gates and outbox/browser checks; branch or event guards still apply to individual steps. Status of a specific PR is established from GitHub check results, not from this list.

## 2. Local baseline commands

The root Makefile defines:
- make up — docker compose up --build;
- make down — docker compose down;
- make build — docker compose build;
- make test — Go test ./... and frontend build;
- make frontend — frontend dev server.

make reset removes Compose volumes before restarting and is destructive to local database state. It MUST NOT be used against a user or production environment.

## 3. CI versus local verification

A local test PASS is not GitHub Actions PASS. A workflow file existing is not a workflow run. Record separately:
- local command and host;
- GitHub workflow run ID and job result;
- commit SHA;
- test environment and service versions;
- skipped/blocked steps.

The [local CI runner](../../scripts/ci/README.md) and its image definition live in the repository. Keep caches and run artifacts outside the checkout. Record local CI, hosted CI and device smoke tests independently.

## 4. Current workflow caveats

**SOCCO-222:** The [desktop workflow](../../.github/workflows/desktop-foundation-ci.yml) invokes check:desktop-notifications from [the frontend manifest](../../frontend/package.json). The workflow installs Playwright Chromium. Hosted OS matrix: NOT RUN.

Cold Vite startup on Windows with an external drive previously took 30–65 seconds. The chat rail and desktop notification checks allow a longer first navigation while retaining the original assertions.

- Web/PWA workflow branch filters and Desktop workflow branch filters differ.
- Desktop workflow is scoped to its feature branch and dev PRs; do not assume it runs on every documentation or toan-nguyen-dev branch update.
- A historic B05 report recorded GitHub billing lock preventing jobs from starting at that time. This is not asserted as the current account status.
- This documentation task did not execute GitHub Actions or local product CI.

## 5. Required release gates

- Lint/typecheck/build.
- Backend unit and disposable DB/Redis integration.
- Frontend feature regressions and architecture checks.
- Desktop native/security/package tests for each supported OS/architecture.
- Mobile analysis/widget tests and physical-device checks for any declared mobile release.
- Security, accessibility, performance and visual acceptance.
- Signed/notarized distribution, updater and rollback tests where applicable.
- Product and release-owner approval.

## 6. CI maintenance

When workflow files or package scripts change, update this document and TEST_CATALOG.md. Never weaken or remove a quality gate solely to obtain a green status without documenting the risk and obtaining owner approval.

## Verification and limitations

Record the head and base revisions and each job result. Do not raise baselines to hide failures. Runtime checks: NOT RUN.

## Change history

- 1.4.0 (2026-12-31) — Added the built-worker browser cache check to the existing frontend job; no hosted execution status assigned.

- 1.3.0 (2026-12-31) — Documented the Node 24 backend script checks and source-inventory gate added to the existing workflow in this change. Hosted workflow execution is separate.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Documented all four workflows, trigger filters and verification limits.
- 1.1.1 (2026-12-18) — Added check:desktop-notifications, documented two cold-start browser timeouts and linked the local runner.
