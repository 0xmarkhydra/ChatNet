# SOCCO-243 — Integration regression

2026-12-20. Initial application revision `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`. The initial results preceded test changes on the working branch.

| Area | Result | Evidence |
|---|---|---|
| Web | FAIL | `npm run test:unit -- --reporter=dot` passed 414/422 files with 15 test failures and 6 Vitest environment errors. Marketplace failures included timeouts and assertions. |
| Go | Unit PASS, integration BLOCKED | `go test ./...` passed. `go test -count=1 -v ./cmd/chat ./cmd/feed ./internal/database -run Integration` skipped 57 tests without isolated PostgreSQL and Redis. Docker API returned HTTP 500. |
| Flutter | FAIL, incomplete | `flutter pub get --offline --enforce-lockfile` lacked Windows symlink permission. `flutter test --no-pub` failed cases and stalled in mobile_parity_test.dart. The four-worker retry with a 30-second timeout also remained incomplete. |
| Desktop | PASS | `npm test` passed 83 and skipped one. After adding IPC tests it passed 85 and skipped one. |

The operators stopped stalled Flutter runs manually. No isolated database integration or CI result established full acceptance at this SHA. The issue remained In Progress.

## Separate comparison

refactor/solid revision `5deb2efe61101904b64c6aa1c6dea490b0d8512c` in a separate worktree.

| Area | Result | Evidence |
|---|---|---|
| Web | PASS | Vitest passed 1,746 tests with zero failures. |
| Go | Unit PASS, integration BLOCKED | `go test -json -count=1 -p 1 ./...` passed 520 and skipped 75 including subtests. No separate PostgreSQL or Redis. |
| Flutter | Tests PASS, plugin setup BLOCKED | `flutter test --no-pub --concurrency=2 --timeout=30s --reporter=json` reported 776 passing tests. Offline locked dependency setup exited 1 for missing Windows symlink permission. |
| Desktop | PASS | `node --test --test-reporter=tap test/*.test.cjs` passed 86 and skipped one. |

These results apply only to the recorded solid revision. They cannot substitute for main or the missing database checks.
