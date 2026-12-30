---
document_id: QA-DESK-SMOKE-001
title: Windows Desktop Smoke Test
version: 1.0.0
status: Draft
owner: Quality Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 29119-3:2021"
---

# Windows Desktop Smoke Test

## Summary

Historical SOCCO-129 evidence from 2026-12-20. The tested application source was fc932eb0 on Windows x64, Node 24.21.0 and Electron 45.1.0.

## 1. Scope and audience

Test engineers, reviewers and release owners. Source reference: [desktop/src/main.cjs:157](../../desktop/src/main.cjs#L157).

## 2. Recorded results

| Command | Historical result |
|---|---|
| `npm test --prefix desktop` | 83 passed, 0 failed, 1 symlink test skipped |
| `npm run build --prefix desktop` | PASS, win-unpacked output |
| `npx electron-builder --win --x64 --publish never` in desktop/ | PASS, internal unsigned NSIS installer |
| `node frontend/scripts/desktop-shell-smoke.mjs` | PASS against the packaged app |
| `npm run manifest:internal --prefix desktop` | PASS, installer digest recorded |

The isolated profile covered sandboxing, IPC, the OS credential vault, window state and restart persistence. The first dialog check timed out under the system locale. The test then selected Vietnamese for the label check.

Sovo-0.1.0-win-x64.exe SHA-256: `864bd98bc84147f26b39d75211f09ff22ae9b3583b672dbeb1c47ea41cdf1531`. The installer is outside Git.

## Verification and limitations

NSIS installation, signing, live accounts, chat, calls, OS notifications and macOS were outside the recorded run. Current build: NOT RUN.

## Change history

- 1.0.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
