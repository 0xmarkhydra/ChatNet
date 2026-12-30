# SOCCO-129 — Desktop package checks

2026-12-20. Application source `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`. Subsequent changes in this record affected tests and documentation only.

- PASS: Desktop `npm test` reported 85 passes and one skip after IPC tests were added.
- PASS: `npm ci --no-audit --no-fund` and `npm run build` on Windows. The win-unpacked output included Sovo.exe, app.asar and the screenshot helper. The package was unsigned and unpublished.
- BLOCKED: automatic approval review denied the packaged smoke launch with `blocked by policy`. The command used a fresh profile and a local proxy to avoid the live backend.
- NOT RUN: macOS packaging and smoke required a Mac.

The issue remained In Progress pending a permitted Windows smoke run.
