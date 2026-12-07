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
- Leave the flag unset on production until the Feed migration, backend integration tests and gateway deployment are verified. The default sends no new header. The engine does not automatically replay or persist these requests; uncertain responses retain the existing review/draft behavior.
- The gateway and service CORS allowlist now includes `Idempotency-Key`. The API transport separates distinct keyed intents, including identical request bodies.
- Exact same-key replay and durable recovery must retain the original serialized payload and account scope; these are subsequent work, not guaranteed by the opt-in first submission.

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