---
document_id: QA-CI-001
title: ChatNet CI and Quality Gates
version: 1.1.1
status: Draft
owner: Build and Quality Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-18
normative_basis: "ISO/IEC/IEEE 29119-3:2021"
---

# ChatNet CI and Quality Gates

## Tóm tắt

Phân biệt manifest, workflow, run CI cá nhân, run GitHub và nghiệm thu thiết bị. Xác minh tên script trong package trước khi kết luận workflow có thể chạy trọn.

## 1. Workflow inventory

The committed source baseline contains four GitHub Actions workflow definitions.

### Web/PWA quality gates

Source: [web-pwa-ci.yml](../../.github/workflows/web-pwa-ci.yml)

Triggers:
- push to main, dev and feat/chatnet-* branches;
- pull request to main or dev;
- manual workflow dispatch.

The workflow includes frontend lint/architecture checks, baseline ratchet checks, Vitest, TypeScript/Vite build, PWA/session/notification/chat/media/call checks, plus a backend job using PostgreSQL and Redis services for Go integration testing.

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

Runner CI cục bộ và Dockerfile image nằm trong repo tại [scripts/ci](../../scripts/ci/README.md). Cache và kết quả chạy giữ ngoài repo. Lần chạy runner này, lần chạy GitHub Actions và lần smoke trên thiết bị thật phải ghi riêng.

## 4. Current workflow caveats

**Đã xử lý (SOCCO-222):** [workflow Desktop](../../.github/workflows/desktop-foundation-ci.yml) gọi `check:desktop-notifications`. Script này từng thiếu trong [frontend/package.json](../../frontend/package.json), nay đã được thêm. Gate cần Chromium của Playwright (`npx playwright install chromium`, workflow đã có bước này). Chưa chạy workflow Ubuntu/macOS/Windows thật.

Gate trình duyệt `check:chat-rail-responsive` và `check:desktop-notifications` từng dừng ở `page.goto` 30 giây khi cache Vite lạnh. Lần tải đầu mất 30-65 giây trên máy Windows có ổ ngoài. Hai script nay cho lần tải đầu thêm thời gian, không đổi assertion.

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

## Lịch sử thay đổi

- 1.0.0 (2026-11-19) — Chuẩn hóa nội dung và đối chiếu baseline.

- 1.1.0 (2026-12-15) — Ghi đủ bốn workflow, bộ lọc trigger và giới hạn kiểm chứng.

- 1.1.1 (2026-12-18) — Thêm script `check:desktop-notifications`; ghi nguyên nhân timeout lần tải đầu của hai gate trình duyệt; trỏ tới runner và Dockerfile trong scripts/ci.
