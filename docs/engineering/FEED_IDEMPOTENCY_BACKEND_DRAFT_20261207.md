# Feed create idempotency — backend draft

Status: **Go unit tests PASS on the backend draft; initial PostgreSQL integration PASS, but the updated contention tests require a fresh database run. Web opt-in integration is under test; staging E2E/security review still pending**. Issue: #440.

## Scope

Optional `Idempotency-Key` for `POST /api/posts`, `POST /api/posts/{id}/comments`, `POST /api/stories`. Older clients that omit the header keep existing contracts. **No Web/Flutter automatic retry is enabled.**

- Per-account + operation + key PostgreSQL uniqueness protects simultaneous same-key requests.
- SHA-256 of the decoded request payload must match; duplicate JSON formatting alone does not change the digest. Ignored legacy signed Story attachment URLs/IDs are excluded. Reuse for different meaningful content returns HTTP 409.
- Receipt reservation and finalization are in the **same DB transaction** as the new Post, Comment, Story and their database side effects. Rollback removes unfinished reservations.
- Receipts store only a request SHA-256 digest and created resource ID, **never full Post/Story text or signed media URLs**. A committed receipt is looked up **before time-sensitive location/media validation** so retry of an already accepted request remains recoverable. Replay fetches current authoritative state and returns HTTP 201 without a duplicate. Deleted/expired Story or deleted Comment returns 410 Gone; Comment replay returns the updated Post with no second notification.
- Existing rate limits apply to new writes with keys. Replays skip the new-write rate limit. Invalid header is rejected before media checks.
- `027_feed_create_receipts.sql` is embedded and also reflected in the fresh-install schema. The receipt table is currently append-only with no automatic retention cleanup, deliberately to avoid reusing a key after deletion.

## Verification completed (December 7, 2026)

- Installed official Go 1.23.12 **portable user-local toolchain**; did not change system Go PATH.
- `gofmt`, `go test ./cmd/feed/... ./internal/database/...` without a database: **PASS**.
- Temporary isolated PostgreSQL 16 on loopback 127.0.0.1, database `chatnet_feed_idempotency_test`: **PASS** when running `cmd/feed` and `internal/database` packages sequentially (migration + integration).
- HTTP handler tests **PASS**: Post/Comment/Story same-key replay and conflicting payload; legacy Post without key; deleted Story returns 410; concurrent Post HTTP submits return the same ID; comment replay persists one notification.
- Receipt-level tests **PASS**: same user/key, different payload conflict, rollback release and simultaneous transaction reservations. Five repeated runs of idempotency tests **PASS**.
- `go vet ./cmd/feed/... ./internal/database/...`: **PASS**.
- Initial combined package run on a shared PostgreSQL database triggered a **test fixture deadlock** in `TestFeedBlockThreeAccountsIntegration`; running the two packages **sequentially** passes. Avoid running integration packages concurrently against the same disposable DB.
- Full Go backend `go test -p 1 ./...`: **PASS** across Auth, Call, Chat, Feed, Translate and internal packages (no DB env).

## Web integration (draft)

- The Post, Comment and Story create hooks use the shared session mutation engine to generate a fresh UUID per submission, only with `VITE_FEED_CREATE_IDEMPOTENCY=1`.
- Leave both `VITE_FEED_CREATE_IDEMPOTENCY` and `VITE_FEED_CREATE_REPLAY` unset on production until the Feed migration, backend integration tests and gateway deployment are verified. The default sends no new header and never resends. With both flags explicitly enabled, the same request may be resent once after 502/503/504, only in the original account visit and without Retry-After. Persistence is separately gated by `VITE_FEED_CREATE_PERSISTENCE=1`; no scheduled retries are enabled. Uncertain results retain the draft.
- The gateway and service CORS allowlist now includes `Idempotency-Key`. The API transport separates distinct keyed intents, including identical request bodies.
- Bounded in-memory replay snapshots the exact serialized body and key; uploads and geolocation are not repeated. A non-successful replay preserves the original ambiguous result. The gated IndexedDB journal restores the original request after reload. Manual recovery has a dedicated Feed panel; actual browser reload, multi-tab and offline E2E remain unverified. CI on PR #444 reported failed jobs before logs became available; the updated PostgreSQL integration is still unverified.

## Flutter integration (draft)

- The shared `mobile/lib/api.dart` REST client generates a cryptographically random 192-bit URL-safe key for only the three Feed create routes. The JSON request body is serialized exactly once, and the same account ID and session generation are required before sending, refreshing authentication, replaying or accepting a response.
- Leave `--dart-define=FEED_CREATE_IDEMPOTENCY=true` and `--dart-define=FEED_CREATE_REPLAY=true` unset in production until the backend receipt migration and deployment are verified. The defaults preserve the existing REST behavior. With both explicitly enabled, at most one ambiguous-outcome replay is attempted (502/503/504 without Retry-After, or Dio connection/timeout errors); the existing 401 refresh is bounded to one per intent and preserves the key/body.
- A later failed replay preserves the original ambiguous error. No retry is attached to reactions, saves, edits, deletions, media upload or chat. The optional native Feed queue below retains the original intent instead of issuing a new key on recovery.
- `dart analyze` on the changed REST client and new isolated test file: PASS. The tests use Dio interceptors, not a real backend. Flutter test execution was blocked locally by missing Windows plugin symlink support and the ProgramFiles(x86) environment variable. Do not count these tests as passing until executed. No production request was sent.
- Mobile Story UI/repository changes in other worktrees are outside this task; no UI code was modified.

## Persistent mobile Feed queue (draft)

- A third flag, `FEED_CREATE_PERSISTENCE=true`, opts into the secure-storage journal. Keep all three flags disabled until the deployed receipt contract, device storage behavior, privacy and recovery UX are verified.
- The journal scope includes the server origin, authenticated account and JWT session ID. A restart in the same restored session can list and explicitly recover an intent with `pendingFeedCreates()` and `recoverFeedCreate(key, reconcile: ...)`. No automatic recovery listener is attached. A different login session cannot recover the old journal; logout cleanup/retention remain to be designed. `discardUnsentFeedCreate(key)` only permits discarding a never-attempted intent.
- Store the serialized body before any request, mark uncertainty durably before sending, cap explicit submissions at eight and apply exponential backoff. Only a validated authoritative result removes the record. Storage failure, ambiguous responses and stale sessions fail closed. No tokens or local files are stored; the serialized body can contain private text and signed media references, so platform secure-storage limits and privacy review are mandatory.
- While an unresolved entry exists on the same route, reject a new intent rather than risk duplicate creation. This is conservative draft behavior, not production UX. The native queue releases first definitive validation failures, retains subsequent terminal failures for review, applies server Retry-After (delta seconds, otherwise fail closed), and stops replay after 24 hours. Manual recovery requires a successful reconciliation callback before removing the journal. The queue does not automatically resend. The in-process lock is not a cross-isolate or cross-process transaction.
- `dart tool/feed_create_queue_check.dart` passed eight deterministic groups using an injected in-memory storage port: write-ahead persistence, duplicate guards, restart/reconstruction, session/account/server isolation, backoff and attempt limits, invalid/stale ACKs, corrupt storage, HTTP classification, server deadlines, manual review, unsent discard, reconciliation failures and expiry. `dart analyze` passed. Physical restart, native plugin storage and Flutter runtime remain unverified.
- Web has an opt-in journal and manual recovery panel, with 80/80 focused tests passing on December 8. Full Web suite before the final Web fixes: 1297/1300; the three remaining failures were App Shell/Visitor Profile tests. Mobile recovery UI, complete cache and draft reconciliation, real-device storage tests and connectivity scheduling remain outstanding. GitHub checks for commit `085ee439` failed before reporting executed steps; the updated PostgreSQL contention tests are not confirmed.

## Required tests & review before release

- `go test ./cmd/feed/... ./internal/database/...`
- Disposable PostgreSQL: `CHATNET_TEST_DATABASE_URL` with eight concurrent same-key POSTs and a two-connection pool; assert one record and one persisted activity. The existing CI backend job now runs the Feed and database packages sequentially with its disposable database.
- End-to-end tests for each of three handlers: lost ACK after commit, same-key repeat, changed payload 409, different authenticated account, malformed/repeated header, media upload, validation error, rate limit and rollback.
- Verify authoritative Post/Story replay response shape, fresh signed URLs, deleted/expired content and compatibility with existing clients.
- Account A → B → A, slow/mobile network; replays without automatic background queues.
- Security review: replay after permission changes or deletion, retention of resource identifiers and digests, rate-limit abuse during media validation, response consistency and migration rollback.
- Load test: concurrent inserts with PostgreSQL READ COMMITTED and a single unique composite key.
- Review receipt retention/index growth and define an explicit operation expiry policy. Without retention semantics, do not claim permanent exactly-once for all failure scenarios.

## Known current limitations

- Go tests now run using a portable user-scoped install; **not** installed on system PATH. Integration tests use only a disposable, non-production PostgreSQL container.
- **No production/staging database has been touched.** The Web opt-in remains disabled by default; no automatic retry is enabled.
- No guarantee yet that older Post/Comment/Story create paths handle every duplicate/permission/media corner case correctly. The change remains a draft PR with an opt-in Web integration.
- GitHub PR #441 is for an independent App Shell test correction.