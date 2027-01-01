# SOCCO-243 — Regression at 8fd4c409

Clean source revision `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`. Independent runs shared the checkout. This record establishes no deployment or main-branch result.

| Area | Result | Evidence |
|---|---|---|
| Web | FAIL | `npm --prefix frontend run -s test:unit` passed 1,743 of 1,750 with six timeouts and one ProfilePage assertion failure. Direct i18n, lint, architecture, Tailwind policy and build checks passed. The Windows runner was BLOCKED by npm spawn ENOENT. |
| Go | Unit PASS, integration BLOCKED | `go test -json -count=1 -p 1 ./...` passed 542 tests/subtests, failed zero and skipped 84. No isolated PostgreSQL or Redis was available. No live service addresses were supplied. |
| Flutter | Tests PASS, plugin setup BLOCKED | `flutter test --no-pub --concurrency=2 --timeout=30s --reporter=expanded` passed 789/789. `flutter pub get --offline --enforce-lockfile` exited 1 for missing Windows symlink permission. |
| Desktop | PASS | `npm --prefix desktop test` passed 86, skipped one and failed zero. |

## Follow-up at the same revision

SOCCO-144 reran the Web lane on the same clean revision. See [b24a31d3](https://github.com/0xmarkhydra/ChatNet/commit/b24a31d3).

| Check | Updated result |
|---|---|
| Web unit | PASS, 429 suites and 1750/1750 tests using two workers. The original failure remains above. |
| Stage 1 Web | PASS, 6/6 commands for i18n, lint, architecture, Tailwind policy, unit tests and build. A Windows adapter ran npm CLI through Node. Aggregate BLOCKED because only Web was selected. |
| Tailwind diff | FAIL, 40 new CSS lines against origin/main at fc932eb0. |
| Design debt | FAIL, 37 file/metric increases. |
| Go integration | BLOCKED. docker info returned HTTP 500 from the Linux engine. WSL failed with Wsl/Service/0x8007274c. No isolated PostgreSQL or Redis was available. |

Full regression remained open pending Web fixes, database integration and Flutter plugin installation on Windows. Results at other SHAs do not supersede this record.
