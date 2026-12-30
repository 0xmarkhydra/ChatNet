---
document_id: ADR-0001
title: Electron for the First Desktop Release
version: 1.0.2
status: Draft
owner: Desktop Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Electron for the First Desktop Release

## Recorded decision

The [original ADR](../archive/desktop/adr/0001-electron-vs-tauri.md) selected Electron **for the initial spike**. The baseline includes a shell under [desktop](../../desktop/package.json). That historical decision does not authorize release.

| Alternative | Trade-offs |
|---|---|
| Electron | Reuses React/Vite, a relatively consistent Chromium runtime and existing LiveKit integration. Requires runtime maintenance and a larger installer. |
| Tauri 2 | Smaller installer. Requires validation of WebView, WebRTC and media permissions on each OS. |
| Native per OS | Direct platform integration at higher cost with less renderer reuse. |

[Main](../../desktop/src/main.cjs) retains privileged operations. [Preload](../../desktop/src/preload.cjs) exposes a narrow bridge to the [typed adapter](../../frontend/src/platform/desktop.ts). Revisit the runtime if measurements reveal media blockers or resource use above approved targets. See [Desktop](../05-clients/DESKTOP_ELECTRON.md) and [release](../08-operations/RELEASE_MANAGEMENT.md).

## Change history

- 1.0.2 (2026-12-30) — Translated the document into English.

- 1.0.1 (2026-12-30) — Checked evidence links at `5e23db61`. Decision unchanged.
- 1.0.0 (2026-11-19) — Initial baseline draft.
