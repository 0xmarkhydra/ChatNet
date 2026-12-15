# Private journey API

The existing travel passport, geography, trip and post check-in contracts are unchanged. Migration 029 adds owner-only notes and wished places. These are never part of a visitor's passport response, including when its visibility is `details`.

All routes require the existing authenticated session. The server derives the owner from that session; clients must not send a username or user ID. Responses use `Cache-Control: no-store`.

| Method | Route | Request / response |
| --- | --- | --- |
| GET | /api/feed/travel/me/notes | Optional `limit` (default 20, max 100) and opaque URL-encoded `after`. Returns `{notes: Note[], nextCursor: string \| null}`, newest created first. |
| PUT | /api/feed/travel/me/notes/{id} | Nonzero client-generated UUID; body `{content: string}`; returns canonical Note (200). |
| DELETE | /api/feed/travel/me/notes/{id} | Nonzero UUID; 204, including already absent. |
| GET | /api/feed/travel/me/wishes | Returns `{codes: string[]}`. |
| PUT | /api/feed/travel/me/wishes/{code} | Two-character country or current Vietnamese province code; no request body; 204. |
| DELETE | /api/feed/travel/me/wishes/{code} | Same code validation; 204, including already absent. |

Note = `{id: string, content: string, createdAt: string, updatedAt: string}`. Timestamps are server-generated RFC3339 dates. Content is trimmed, must contain 1–2000 Unicode characters, permits line breaks and tabs, and rejects other control characters. Invalid IDs, codes, cursors and payloads return 400. Requests are rate limited using the existing feed limiter (60 reads and 30 mutations per user per minute across these endpoints); database failures return 503.

## Client integration

- Generate a UUID once per new note, persist it across retries and use the same ID on edits. Do not infer success from an ambiguous timeout; re-read server data. Repeated identical PUTs preserve the note's timestamps. Competing edits currently use last committed write; the client should serialize per-note mutations.
- Set desired wish state with PUT or DELETE, never a toggle endpoint. A wish is not evidence of a completed visit.
- Existing `travel:notes:<username>` and `travel:wish:<username>` browser data have no automatic server migration in this backend change. Before retiring local storage, implement an explicit, retry-safe authenticated import and clear legacy data only after server acknowledgement. Notes and wishes must remain private and scoped to the active session. Do not automatically overwrite existing server notes.
- Reuse existing post, trip and passport APIs for the remaining journey sections. Use the new search and annual endpoints below for complete server-side history.
- No production database migration has been run by this task.

## History, search and annual recap

- `GET /api/feed/travel/me/checkins?limit=20&before=<postId>&q=ha+noi&year=2026` returns `{checkins: [{postId, content, createdAt, mediaCount}], nextCursor: number | null}`. All filters are optional; the cursor is a positive post ID. This searches the active owner's original, non-community, explicit check-in posts (including private posts) by literal Vietnamese accent-insensitive text, with stable ID pagination. Open the full post through the existing Feed API. Device GPS alone is not a memory.
- `GET /api/feed/travel/me/annual` returns `{years: [{year, tripsCount, checkinsCount, memoriesCount}]}`, sorted newest year first. Counts cover all matching rows, not only the currently loaded page. Trip year is its start date; check-in year is the post creation date in UTC; memories count image/video attachments on check-ins. First-visit province/country years come from the existing passport visits arrays; the client must preserve unavailable/partial geography states rather than displaying a false zero.
- `GET /api/feed/travel/passports/{username}/trips` additionally accepts optional `q` and `year` (1900–2100). The existing visibility, cursor and response contract remain unchanged. Query length is at most 120 Unicode characters and matches title/destination literally (Vietnamese accent-insensitive).

## Verification

From the isolated worktree's backend directory: `gofmt -w cmd/feed/travel_private*.go`, `go test ./cmd/feed ./internal/database`. Run the database integration tests with CHATNET_TEST_DATABASE_URL pointing only to a disposable PostgreSQL database; they cover idempotent writes, pagination, validation, and user isolation.