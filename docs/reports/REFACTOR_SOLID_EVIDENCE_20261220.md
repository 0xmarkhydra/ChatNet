# refactor/solid: test and check evidence (20/12/2026)

Head 0094112e on refactor/solid, compared with main fc932eb0. This file records what was run on the cloud runner and what could not be run. It is evidence for SOCCO-243 and SOCCO-247; the phase acceptances (SOCCO-207 to 214, 246) stay with the owner.

## Branch against main

- refactor/solid contains every main commit (0 behind, 2,223 ahead), so it merges into main without conflicts today.
- `backend/internal/database/migrations` is identical to main. No migration was added or changed in this refactor.
- 601 files differ from main (+56,154 / -21,023 lines).

## Tests run

| Area | Command | Result |
|---|---|---|
| Go vet, gofmt, unit and integration | `node scripts/ci/go-integration.mjs` with throwaway Postgres 16 and Redis | PASS, 310 passed, 0 failed, 3 known skips |
| Go race detector | same script with `--race` (earlier run today) | PASS, 0 data races |
| Route contract (5 services) | `go test ./cmd/... -run RouteContract` | PASS |
| API contract web/Flutter/desktop vs backend | `node scripts/api-contract-check.mjs` | PASS, 0 unmatched paths |
| Web lint, i18n, architecture, Tailwind | `npm run lint`, `check:architecture` | PASS |
| Web typecheck | `tsc --noEmit` | PASS |
| Web unit tests | `vitest run` | PASS, 1,753 / 1,753 |
| Web build | `npm run build` | PASS |
| Flutter analyze | `flutter analyze` (Flutter 3.50.0) | 0 errors, 0 warnings |
| Flutter tests | `flutter test` | PASS, 796 / 796 plus channel tests added after |
| Mobile policy | `node scripts/mobile-policy-check.mjs origin/main` | PASS, 0 new findings |
| File size gate | `node scripts/source-size-check.mjs origin/main` | PASS |
| Desktop (Electron) unit tests | `npm test` in desktop | PASS, 87 tests (earlier run today) |

## Security scan baseline (SOCCO-247)

`node scripts/ci/security-scan.mjs --all --deps`:

- Secret rules over 511,227 tracked lines: no high-confidence secret found. The Jamendo client ID in `vite.preview-local.config.ts` (reported on 20/12) is a public-style API key and is not matched by these rules; it still needs its owner's decision.
- npm audit, production dependencies: frontend PASS, desktop PASS (no high or critical after the vite 7.3.8 update).
- govulncheck for Go: NOT RUN. The cloud network does not allow vuln.go.dev, so the overall status is BLOCKED. Run it on a machine that can reach vuln.go.dev.

## Bundle size (Phase 8)

Production build of the web app, same dependencies:

| | main | refactor/solid | Change |
|---|---|---|---|
| All JS | 6,373 KB | 6,383 KB | +10 KB (+0.2%) |
| All CSS | 1,106 KB | 1,109 KB | +3 KB |
| Entry chunk | 2,556 KB | 2,565 KB | +9 KB |

No size regression from the refactor. The entry chunk was already over 2.5 MB on main; splitting it (maps, travel boundaries, calls) is separate work.

## Not run on the cloud

- Electron packaged build and smoke test (SOCCO-129): no display and no Electron binary here.
- iOS build: needs macOS.
- Android release build with signing (SOCCO-99): held for the owner; no keys are used here.
- Full end-to-end test against a deployed environment and deploy to dev (SOCCO-244): held for the owner.
- govulncheck: blocked by network, see above.
