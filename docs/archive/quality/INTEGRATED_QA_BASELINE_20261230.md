# Integrated QA baseline

AGENT-195 covers the integration authorized on `nguyentoanC`. The comparison point is `origin/sub-main` at `c9c5265d`. No changes were merged into `sub-main` or `main`.

## Results

| Check | Result | Evidence |
|---|---|---|
| `go vet ./...` | PASS | Backend packages. |
| `go test ./...` | PASS | Integration tests requiring external services skip without their test environment. PostgreSQL and Redis integration tests ran separately on isolated data. |
| Web lint and `check:i18n` | PASS | Five locale catalogs match. |
| Web Vitest | PASS | 475 files, 2,000 tests. |
| Web build | PASS with local workaround | The default Windows build failed when esbuild could not remove a temporary file. A process-local preload sent large transforms through memory. No project configuration or dependencies changed. |
| Flutter analyze | FAIL | `sub-main` has 512 findings. Integrated C has 507, all info. Comparison by file, severity and rule found zero added findings and five removed findings. |
| Flutter tests | PASS on recheck | Initial run had 1,460 passes and one SSE reconnect failure. The reconnect notification was restored. `flutter test --no-pub --concurrency=2 --reporter expanded` passed 1,462 tests. A separate 58-test run passed after removing unused imports. |
| Mobile policy | PASS | Six policy tests passed. `node scripts/mobile-policy-check.mjs origin/main` reported zero new findings. |
| Sovo token checks | PASS | Four tests and `node scripts/sovo-tokens.mjs --check` passed after normalizing Windows line endings during comparison. |
| API inventory | PASS | 499 public operations, 25 SSE types, zero inventory differences. |
| Android debug APK | PASS | `flutter build apk --debug --no-pub` produced `mobile/build/app/outputs/flutter-apk/app-debug.apk`. No release signing or deployment. |
| Web interpretation fixture | PARTIAL | Chrome opened the dialog at 390 × 844. The new product entry and all preview modes remain unverified. |

## Limits

Physical devices, hosted CI and deployment remain unverified. The Contacts pilot has no live delta measurement or client memory/request-count measurements. See [Contacts measurements](CONTACTS_PILOT_MEASUREMENTS.md).
