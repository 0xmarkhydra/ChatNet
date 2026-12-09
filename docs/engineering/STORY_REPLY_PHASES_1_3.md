# Story reply phases 1–3

Base: 69757389 (PR #452). Worktree: story-reply-audit.

## Behavior
- Resolve direct peer without invoking navigation; verify the recipient and current session.
- Fail closed before persisting plaintext unless encryption mode is verified legacy. E2EE/pending/unknown mode retains the editor draft and never uses plaintext delivery.
- Retain in-memory drafts per Story within the viewer visit; never claim delivery when a local queue accepts an item. Offline before verification requires reconnect and explicit retry; drafts at this point are not persisted across app restart or viewer exit.
- Durable accepted replies use the existing Chat Outbox and reconnect loop, with original clientId. HTTP/SSE/history reconciliation checks the original Story reference (recalled receipts may omit it).
- Add optional replyToStoryId to the chat message API, immutable request fingerprint, nullable DB column and history/realtime responses. No signed media URL or Story content is copied into the message. Server checks active Story and direct peer membership in the message transaction.
- Keep the textual context prefix with the feature flag off. With structured references enabled, send only the reply text and let the Card render Story context. Older clients will display ordinary reply text for these structured messages.

## Rollout
1. Run Go tests and integration tests against isolated PostgreSQL/Redis. The additive schema is applied by database.Migrate.
2. Deploy the compatible Chat backend first. Confirm message creation/replay, history and realtime include replyToStoryId.
3. Set VITE_STORY_REPLY_REFERENCE=1 for the frontend build only after verification. Default 0 preserves compatibility with old backends; do not enable on current production until confirmed. Dockerfiles and Compose pass the build variable.
4. Phase 4 implemented the Story Reply Card. Full E2EE Story metadata requires a separate encrypted payload design.

## Verification
- 118/118 targeted unit tests, frontend build, lint and five locales PASS.
- Chromium with mocked API: nine scenarios PASS, including storage failure, forbidden lookup, E2EE, pending encryption, missing reference in ACK, offline before verification and offline after verification with reconnect using original clientId.
- Architecture gate PASS before final receipt wiring; rerun on final diff.
- Go compiler and gofmt unavailable on the Windows runtime. Docker daemon not running. Real PostgreSQL/Redis integration and authenticated production NOT RUN. Do not merge or enable the feature flag without backend verification.
- No production data changes. No commit/push.

## Phase 4 — Story Reply Card
- Card renders only a valid structured reference, both confirmed messages and pending/failed outbox rows. Recalled messages hide it; legacy messages remain unchanged.
- Uses one fresh authorized active Story list per timeline with references, no per-message request or persisted preview. Matches the exact Story ID and expected author; aborts stale requests and clears on privacy events, offline, visibility changes and expiry. Revalidates on click before opening the existing Story Viewer over the current Chat route.
- Image uses a lazy authorized URL, text Story uses a short text excerpt, video uses an icon (no video download); missing/blocked/unavailable Story uses a noninteractive fallback. Fixed card height and shared Tailwind tokens.
- The active-list endpoint is limited to 100 Stories. A missing result may mean the Story is outside that list, not necessarily deleted. A dedicated authorized lookup/preview endpoint and full expiry/deletion/privacy policy remain for phase 6. No new backend endpoint in phase 4.
- Chromium application smoke with mock API: desktop 1440x900 and mobile 390x844 PASS; outgoing/incoming, photo/text/video, wrong author, unavailable/recalled and failed outbox; open/back preserves timeline DOM and scroll; permission invalidation hides image; no horizontal overflow.
- 122/122 targeted unit tests, build, lint/i18n (2003 keys in five locales), architecture and design debt PASS. Backend still BLOCKED (Go absent, Docker daemon not running). Real production account and full test suite NOT RUN.

## Phase 5 — Reply composer
- Isolated StoryReplyComposer component, Tailwind tokens, five localized catalogs, send action with spinner, accessible status and remaining-length counter near 2000 UTF-16 units.
- State distinguishes preparation, accepted to local queue (not delivery), and failure. Retains draft for retry and separately for each Story in the viewer visit.
- Focus pause is independent of manual playback pause; keyboard and touch gestures inside the composer do not navigate Story. Escape first blurs the input, leaving the viewer and draft intact.
- Chromium smoke: mobile composer at 390x844 plus nine delivery scenarios PASS. Checks draft across two Story routes after DOM commit, duplicate-submit lock, queue feedback before ACK, length counter, no horizontal overflow. Backend calls mocked. Native mobile keyboard/Safari not run.
- 122/122 targeted tests, production build, lint/i18n (2006 keys), architecture (1074 files), design-debt PASS. Existing bundle size warnings.
- Phase 6 audit: Feed list filters active stories and bilateral blocks, limits to 100. Need dedicated authorized reference lookup for complete coverage, plus real DB expiry/deletion/block and idempotent replay tests. Backend tests remain blocked by missing Go and stopped Docker. No production rollout.

## Phase 6 — Exact Story references
- Active-checkout lease cleared without stopping Flutter; modifications remain in story-reply-audit only.
- Registered authenticated GET /api/stories/references?ids=... with a 50-ID input cap, deduplication, active expiry and bilateral-block policy matching Feed. Responses omit deleted/expired/blocked stories and use private, no-store. Gateway already routes the /api/stories/ prefix.
- Chat requests only IDs present in non-recalled messages or the outbox, in deduplicated batches of 50; no fallback to the top-100 list. Preview provider clears stale data on reference-set changes or access invalidation, aborts stale responses, and rechecks authorization before opening. Missing Story does not remove reply text.
- Prevent preparing or queuing a reply to a locally expired Story, including expiry during encryption verification. Backend still validates at send time.
- 125/125 targeted FE tests PASS (including a 121-ID lookup), Chromium card smoke Desktop/Mobile PASS with mock API, build PASS after API integration (before final expiry guard/test addition). Go parser test added, not run. Real authorization, expiry/deletion and replay integration remain unverified. Existing signed URLs cannot be retroactively revoked by this UI; the new endpoint follows the current block policy, not a new audience model. Existing viewer lifecycle after opening remains separate from reference-card verification.
- No commit/push or production rollout. Keep VITE_STORY_REPLY_REFERENCE off until backend verification.

## Phase 6 completion and phase 7 — regression verification
- Chat-linked viewer uses an independent authorized ID lookup (not the Feed cache), checks every 12 seconds and invalidates on privacy/online/offline/visibility events. Clears media and cancels stale requests on loss of authorization or expiry. Chromium revocation while open, returning to same Chat DOM and preserving scroll: PASS at 1440x900 and 390x844 (mock API).
- Added PostgreSQL integration assertions for expired, deleted and blocked references in both directions; not executed.
- Fast-forwarded task worktree to origin/main c3d79df8 (PRs #453, #454), preserved both ChatSection changes. Temporary path-only stash f594893beea33af38f79d616e54be1b9c7356a3b was reapplied successfully and retained as a backup.
- Full frontend unit suite: 321 files, 1331/1331 tests PASS. Build, lint, five i18n catalogs (2006 keys), architecture (1076 files), design system, design debt (8/8 self-tests) PASS. Existing chunk-size/ts-mls warnings remain. Story reply/card mock browser scripts PASS after selecting separate test ports (5290/5291 with fallback).
- Legacy --story-reply-only browser check initially reached unrelated old sidebar selector and timed out; moved only the requested test into an early isolated branch, kept the draft/403/single send checks, updated the focus test to require uniform borders rather than suppress the intentional focus ring. Isolated legacy test PASS.
- Production preview http://127.0.0.1:5192/ HTTP 200; API proxy to production, feature flag off. No automated production writes. No changes to Flutter. Go unavailable on PATH and Docker daemon not running, so compile/database/integration and real authenticated production verification BLOCKED/NOT RUN. Keep flag off. No commit/push/PR/deployment.

## Messenger-style UI review
- Replaced the horizontal card with a 9:16 portrait thumbnail above the independent message bubble. Existing Story background palette, left/right reference line, localized sender/recipient caption, focus and loading/unavailable states. Video uses a play placeholder because the current attachment contract has no poster URL; does not preload video.
- Verified desktop 108x192 and mobile 96x170.66, correct left/right reference line, independent bubble, no overflow, click opens the exact existing viewer, back restores Chat. Build, lint/i18n (2007 keys), card unit tests 4/4 and Desktop/Mobile Chromium smoke PASS on the previous base c3d79df8. User approved the mock preview UI. Mock preview and local launcher scripts are not part of the PR. Production flag stays off.
- Updated to origin/main 47179f61 (PR #455), no overlapping file changes. Backend compile/integration remain blocked locally; require CI before merge and backend rollout before enabling structured replies.

## PR #456 follow-up — route and draft safety
- GitHub check-run annotations for all three failed jobs explicitly report: "The job was not started because your account is locked due to a billing issue." No job steps ran. Account owner must resolve billing; no CI changes or bypass.
- Reply Card now marks the exact ID in validated Chat background navigation state. Ordinary Story routes (even from Chat), direct URLs, highlights and Back/Forward remain distinct. Existing route tests plus new source-isolation regression PASS.
- Session-keyed StoryOverlay remains mounted; the viewer can close and reopen with its own unsent draft restored without rerendering the entire app on keystrokes. Unverified plaintext remains memory-only; hard refresh, logout and browser/app restart still discard unsent drafts. Durable accepted Outbox items retain prior recovery semantics.
- Added Story reply subtest to existing CI-invoked TestMessageIdempotencyIntegration for other-user/own Story rejection, nonmember, successful receipt and Redis realtime, sender/recipient history, immutable Story ID, expiry/deletion replay, bilateral block and recalled reference hiding. Go/PostgreSQL integration NOT RUN (Windows and Ubuntu WSL Go missing; Docker daemon unavailable).
- Full frontend unit suite on final base: 321 files, 1332/1332 PASS; build, lint/i18n, architecture, 10-scenario reply smoke and Desktop/Mobile card smoke PASS. Browser verifies draft close/reopen and absence from local/session storage. No UI redesign or native mobile change; no production writes.
- Outstanding: billing and real Go/integration checks, authenticated two-account rollout QA, encrypted persistent drafts and E2EE reply support, video poster. Feature flag remains off.
