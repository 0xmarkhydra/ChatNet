# Private journey API

The existing travel passport, geography, trip and post check-in contracts are unchanged. Migration 034 extends the canonical `travel_journal_notes` table from migration 033 with version timestamps, and adds owner-only wished places and import receipts. Private notes and wishes are never exposed to visitors. Explicitly shared journal notes retain the existing journal visibility and block rules. The earlier PR-only migration 029 was not released.

All routes require the existing authenticated session. The server derives the owner from that session; clients must not send a username or user ID. Responses use `Cache-Control: no-store`.

| Method | Route | Request / response |
| --- | --- | --- |
| GET | /api/feed/travel/me/notes | Optional `limit` (default 20, max 100) and opaque URL-encoded `after`. Returns `{notes: Note[], nextCursor: string \| null}`, newest created first. |
| GET | /api/feed/travel/me/notes/{id} | Owner-scoped private note or 404 if absent, used for read-only recovery; 409 if it now exists as a shared note. |
| PUT | /api/feed/travel/me/notes/{id} | Nonzero client-generated UUID; required query `version=new` for creation or the exact canonical `updatedAt` for edits; body `{content: string}`; returns canonical Note (200). Stale or conflicting versions return 409. |
| DELETE | /api/feed/travel/me/notes/{id} | Nonzero UUID; required query `version=<updatedAt>`; 204 including already absent; 409 if an existing note has a different version. |
| GET | /api/feed/travel/me/wishes | Returns `{codes: string[]}`. |
| PUT | /api/feed/travel/me/wishes/{code} | Two-character country or current Vietnamese province code; no request body; 204. |
| DELETE | /api/feed/travel/me/wishes/{code} | Same code validation; 204, including already absent. |
| PUT | /api/feed/travel/me/import/{id} | Explicit legacy import, UUID receipt; body `{notes: [{id, content}], codes: string[]}`; 204. Maximum 100 notes and 300 codes. Exact replay returns 204 without changing data; conflicting receipt or note ID returns 409. |

Note = `{id: string, content: string, createdAt: string, updatedAt: string}`. Timestamps are server-generated RFC3339 dates. Content is trimmed, must contain 1–2000 Unicode characters, permits line breaks and tabs, and rejects other control characters. Invalid IDs, codes, cursors and payloads return 400. Requests are rate limited using the existing feed limiter (60 reads and 30 mutations per user per minute across these endpoints); database failures return 503.

## Client integration

- Generate a UUID once per new note, persist it across retries and use the same ID on edits. Do not infer success from an ambiguous timeout; re-read server data. The Web client sends the original version captured when the editor opens, preserving the full server timestamp string (including microseconds). A PUT with the current version and unchanged content preserves timestamps. Edits/deletes based on an older version fail with 409; edits of deleted notes cannot recreate them. A duplicate create fails with 409; verify ambiguous writes by GET, never automatically replay. A conflict keeps the local draft visible until the user closes the editor and reloads. Missing or invalid versions return 400 on the private alias. The canonical journal API `/me/journal/{id}` accepts the same optional version query for compatibility with existing clients and returns 204 for successful writes. Its list returns `updatedAt`. New Web writes always include the version; older clients omitting it retain their prior last-writer behavior.
- Set desired wish state with PUT or DELETE, never a toggle endpoint. A wish is not evidence of a completed visit.
- The Web client offers explicit import of `travel:notes:<username>` and `travel:wish:<username>` only for the matching active account. Before sending, it records a stable import UUID, note UUIDs and the exact legacy snapshots in a private recovery journal. The database commits the receipt and new notes/wishes atomically. Existing server notes are not overwritten; exact replay never resurrects deleted data. Clear only acknowledged, unchanged snapshots. Oversized/invalid legacy data or concurrently changed snapshots remain intact for manual resolution. No automatic upload or replay.
- The private API client uses an account-scoped recovery journal and origin-wide Web Locks for wishes/import and any pending private-note operations. Ambiguous private writes require an explicit read-only check or discarding the recovery record; import is retried only explicitly using its original receipt ID. The canonical journal editor persists drafts and uses conditional writes; it does not automatically replay or provide a general offline queue. Browsers without storage locks disable private API writes.
- Deploy the additive backend migration and routes before the new Web client. Reload/re-entry reads the canonical server data on any signed-in device; no realtime cross-device push or Flutter parity is added here.
- Reuse existing post, trip and passport APIs for the remaining journey sections. Use the new search and annual endpoints below for complete server-side history.
- No production database migration has been run by this task.

## History, search and annual recap

- `GET /api/feed/travel/me/checkins?limit=20&before=<postId>&q=ha+noi&year=2026` returns `{checkins: [{postId, content, createdAt, mediaCount}], nextCursor: number | null}`. All filters are optional; the cursor is a positive post ID. This searches the active owner's original, non-community, explicit check-in posts (including private posts) by literal Vietnamese accent-insensitive text, with stable ID pagination. Open the full post through the existing Feed API. Device GPS alone is not a memory.
- `GET /api/feed/travel/me/annual` returns `{years: [{year, tripsCount, checkinsCount, memoriesCount}]}`, sorted newest year first. Counts cover all matching rows, not only the currently loaded page. Trip year is its start date; check-in year is the post creation date in UTC; memories count image/video attachments on check-ins. First-visit province/country years come from the existing passport visits arrays; the client must preserve unavailable/partial geography states rather than displaying a false zero.
- `GET /api/feed/travel/passports/{username}/trips` additionally accepts optional `q` and `year` (1900–2100). The existing visibility, cursor and response contract remain unchanged. Query length is at most 120 Unicode characters and matches title/destination literally (Vietnamese accent-insensitive).

## Verification

From the isolated worktree's backend directory: `gofmt -w cmd/feed/travel_private*.go`, `go test ./cmd/feed ./internal/database`. Run the database integration tests with CHATNET_TEST_DATABASE_URL pointing only to a disposable PostgreSQL database; they cover idempotent writes, pagination, validation, and user isolation.