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

Physical devices, hosted CI and deployment remained unverified at this baseline. Later Contacts measurements are recorded in [Contacts measurements](CONTACTS_PILOT_MEASUREMENTS.md).

## Integration recheck on nguyentoanC

The results above describe the earlier baseline. Later work added live Contacts measurements, notification destinations, seller shipping and moderation appeals.

| Check | Result | Evidence |
|---|---|---|
| Go tests and vet | PASS | `go test ./...` and `go vet ./...`. Focused PostgreSQL and Redis tests covered contact sync, realtime outbox, private events, export privacy and deletion drafts. |
| API inventory | PASS | 500 public operations and 27 SSE types matched the inventories. |
| Web lint and localization | PASS | All five catalogs matched. No new hardcoded JSX copy. |
| Web tests | PASS | The earlier integrated run passed 2,003 tests. The final media preview recheck passed 8 tests. |
| Web build | PASS with local workaround | Windows esbuild temporary-file removal failed without the process-local memory preload. The final build passed with it. Existing large-chunk warnings remain. |
| Flutter market and notifications | PASS | 115 tests passed after isolating seller shipping load failures. |
| Full Flutter tests | PASS | `flutter test --no-pub --concurrency=3 --reporter expanded` passed 1,472 tests. |
| Flutter analyze | PASS with existing info | `flutter analyze --no-pub --no-fatal-infos` reported 506 info findings and no errors or warnings. |
| Android debug APK | PASS | `flutter build apk --debug --no-pub` produced the debug APK. |
| Mobile policy and Sovo tokens | PASS | Six policy tests passed. The policy check found zero new findings. Token generation and four token tests passed. |
| Web interpretation fixture | PASS | Fresh headless Chrome passed at 320, 375, 390, 430 and 1280 px. |
| Logged-in Chrome | BLOCKED | `browserType.connectOverCDP: Timeout 30000ms exceeded.` The local debugging endpoint returned HTTP 404. |
| Android emulator smoke | PARTIAL | Installed and opened the debug APK on ChatNet_API36. Viewed login, Chat, Contacts and Explore with demo data. System UI stalled and the emulator exited with -1073741819. Feed and Profile comparison remains unverified. |
| Devices and release | NOT RUN | No physical iOS or Android device. Hosted Flutter/Android CI remains blocked by GitHub billing. No release signing, production deployment or merge to main. |

The Contacts pilot results and measurement limits are recorded in [Contacts measurements](CONTACTS_PILOT_MEASUREMENTS.md).

## Chat recovery regression recheck

The full Flutter suite ran after the chat recovery tests in `57759311`. Later commits before this recheck changed documentation only.

| Check | Result | Evidence |
|---|---|---|
| Full Flutter tests | PASS | `flutter test --no-pub --concurrency=3 --reporter expanded` passed 1,497 tests. |
| Flutter analyze | PASS with existing info | `flutter analyze --no-pub --no-fatal-infos` reported 506 info findings and no errors or warnings. |
| Mobile policy | PASS | Six policy tests passed. `node scripts/mobile-policy-check.mjs origin/main` found zero new findings. |

These checks do not verify hosted CI, physical devices, release signing or deployment.

## Solid integration recheck

The merge combines C at `715f32ce` with `refactor/solid` at `12c77653`. The incoming backend change adds the current user's travel hub memberships to the draft export inventory. Mobile source did not change in this merge.

| Check | Result | Evidence |
|---|---|---|
| Go tests | PASS | `go test ./...` passed. External-service integration tests require their separate test environment. |
| Go vet | PASS | `go vet ./...` passed. |
| Design trace links | PASS | All 140 requirement rows have the expected columns. Local links in the active matrix resolved. Linked tests cover only the stated partial scope. |

## Passport navigation integration recheck

The integrated source includes `41da9624`, which passes the travel hub builder through the profile screens. Formatting changed two affected files after the merge.

| Check | Result | Evidence |
|---|---|---|
| Passport and group screen tests | PASS | Four Flutter test files passed 39 tests, including navigation to the travel hub. |
| Full Flutter tests | PASS | `flutter test --no-pub --concurrency=3 --reporter expanded` passed 1,499 tests. |
| Flutter analyze | PASS with existing info | `flutter analyze --no-pub --no-fatal-infos` reported 506 info findings and no errors or warnings. |
| Mobile policy | PASS | Six policy tests passed. The policy check found zero new findings. |
| Android debug APK | PASS | `flutter build apk --debug --no-pub` produced the APK. Gradle reported existing Kotlin plugin migration warnings. |
| Web localization | PASS | `npm --prefix frontend run check:i18n` passed for all five catalogs. |

IA-001 navigation tests cover the five tabs, the market entry and return to Explore. Device and release acceptance remain unverified.

The subsequent Contacts contract check passed with `node frontend/scripts/contacts-api-check.mjs`. It covered current entity reads, legacy fallback, cancellation, request paths and response bodies.

## Contacts presence refresh integration recheck

The integration includes `ffe61a4d`, which coalesces presence refreshes within a session and cancels pending reads when the session ends.

| Check | Result | Evidence |
|---|---|---|
| Web lint, localization, architecture and design system | PASS | The frontend checks passed. All five locale catalogs matched. |
| Contacts API contract | PASS | `npm --prefix frontend run check:contacts-api` passed. |
| Web unit tests | PASS | `npm --prefix frontend run test:unit -- --maxWorkers=3` passed 2,014 tests in 477 files. |
| Web build | PASS with local workaround | The standard build hit a Windows esbuild temporary-file removal error. A process-local preload kept transform inputs in memory and the build passed. Large-chunk warnings remain. |

## Market read ordering integration recheck

The integration includes `2ce0eccd`, which ignores superseded market reads and tests session changes and failed reads.

| Check | Result | Evidence |
|---|---|---|
| Market seller tests | PASS | 22 Flutter tests passed. |
| Full Flutter tests | PASS | `flutter test --no-pub --concurrency=3 --reporter expanded` passed 1,503 tests. |
| Flutter analyze and policy | PASS with existing info | Analyze reported 506 info findings and no errors or warnings. Six policy tests passed with zero new findings. |
| Android debug APK | PASS | `flutter build apk --debug --no-pub` passed with existing Kotlin plugin warnings. |

## Dependency graph and Story test recheck

The integration includes `be746cab` and `a4d8a94e`.

| Check | Result | Evidence |
|---|---|---|
| Mobile policy | PASS | 13 policy tests passed. The dependency graph scanned 377 Dart files with zero findings. The policy reported zero new findings against `origin/main`. |
| Web unit tests | PASS | 2,026 tests passed in 478 files. The Story grouping tests also passed without jsdom. |

## Document policy recheck

The integration includes `65d18fca`. The web CI lane now checks controlled document metadata before expensive checks.

| Check | Result | Evidence |
|---|---|---|
| Document and CI policy tests | PASS | 31 tests passed. The document policy scanned 73 controlled Markdown files with zero findings. |

## Contacts presence projection recheck

The integration includes `f9bc3a2b`. Presence updates preserve unchanged contact rows and avoid rebuilding contact metadata.

| Check | Result | Evidence |
|---|---|---|
| Web | PASS | Lint, localization, architecture, design system and Contacts checks passed. The full unit suite passed. |
| Web build | PASS with local workaround | The process-local esbuild memory preload avoided Windows temporary-file removal errors. Large-chunk warnings remain. |

## Discover map marker integration recheck

The C implementation already contained the marker anchor fix from `dbd64a8f`. The existing Chrome fixture passed 91 samples with a maximum drift below one pixel. The fixture blocks external requests.

## Main integration recheck

The integration includes `52e4315d`. The existing C implementations retain navigation, notification and provider fixes. Marketplace checkout now removes only ordered cart quantities and validates the optional cart signature before creating an order.

| Check | Result | Evidence |
|---|---|---|
| Go | PASS | `go test ./...` and `go vet ./...` passed. Market checkout and message idempotency integration tests passed with isolated PostgreSQL and Redis containers. |
| Web | PASS | Lint, localization, architecture, design system and Contacts contract checks passed. 2,015 unit tests passed in 477 files. |
| Web build | PASS with local workaround | The process-local esbuild memory preload avoided Windows temporary-file removal errors. Large-chunk warnings remain. |
| Flutter | PASS | 1,520 tests passed. Analyze reported 506 info findings and no errors or warnings. Six mobile policy tests passed with zero new findings. |
| Android debug APK | PASS | `flutter build apk --debug --no-pub` passed with existing Kotlin plugin warnings. |

## Market repository integration recheck

The integration includes `6e7b082f`, which separates market snapshot reads from presentation.

| Check | Result | Evidence |
|---|---|---|
| Market repository and seller tests | PASS | Both focused Flutter test files passed. |
| Full Flutter tests | PASS | `flutter test --no-pub --concurrency=3 --reporter expanded` passed 1,515 tests. |
| Flutter analyze and policy | PASS with existing info | Analyze reported 506 info findings and no errors or warnings. Six policy tests passed with zero new findings. |
| Android debug APK | PASS | `flutter build apk --debug --no-pub` passed with existing Kotlin plugin warnings. |

## Contacts catch-up and mobile checkout integration recheck

The integration includes `9e5b4d18` and `44442b61`. Contacts schedules a further read only for an observed newer revision. Mobile retains checkout identity and sends the original cart signature.

| Check | Result | Evidence |
|---|---|---|
| Web | PASS | Lint, localization, architecture, design system and Contacts checks passed. 2,021 tests passed in 478 files. |
| Web build | PASS with local workaround | The process-local esbuild memory preload avoided Windows temporary-file removal errors. Large-chunk warnings remain. |
| Flutter | PASS | 1,535 tests passed. Analyze reported 506 info findings and no errors or warnings. Six mobile policy tests passed with zero new findings. |
| Android debug APK | PASS | `flutter build apk --debug --no-pub` passed with existing Kotlin plugin warnings. |
