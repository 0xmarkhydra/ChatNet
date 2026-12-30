---
document_id: BE-TRAVEL-PRIVATE-001
title: Private Journey API
version: 1.0.0
status: Draft
owner: Backend Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "RFC 9110"
---

# Private Journey API

## Summary

Private notes use the original updatedAt value for concurrency checks.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/cmd/feed/travel_private.go:137](../../backend/cmd/feed/travel_private.go#L137).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| Note | Exact updatedAt | Owner only | travel.updated | travelNoteCursor |

### Proposed changes

Keep the timestamp intact. Do not promote this compatibility mechanism to a system-wide delta cursor. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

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
- Deploy the additive backend migration and routes before the new Web client. Reload/re-entry reads the canonical server data on any signed-in device; Flutter parity is not implemented.
- Realtime: the existing authenticated chat SSE stream carries an owner-scoped Redis invalidation `{"type":"travel.updated","conversationId":0,"travelScope":"journal|wishes|private|trips|resources|posts"}` (one scope value per event). The payload never includes note contents, place codes, trip IDs or post IDs. Membership changes notify the affected invitee and owner; stage changes notify the owner and accepted, non-blocked members only. Trip changes notify non-blocked accepted and pending members; deletion captures these recipients transactionally before the membership cascade. Committed non-community post writes notify the author so check-ins, annual counts and recap links refresh. Events are best-effort hints, not mutation acknowledgements; the Web client coalesces them and re-reads after reconnect, visibility resume or network recovery. No automatic replay of ambiguous writes or guaranteed offline event delivery. Public visitor views are not broadcast to arbitrary followers.
- Reuse existing post, trip and passport APIs for the remaining journey sections. Use the new search and annual endpoints below for complete server-side history.
- No production database migration has been run by this task.

## History, search and annual recap

- `GET /api/feed/travel/me/checkins?limit=20&before=<postId>&q=ha+noi&year=2026` returns `{checkins: [{postId, content, createdAt, mediaCount}], nextCursor: number | null}`. All filters are optional; the cursor is a positive post ID. This searches the active owner's original, non-community, explicit check-in posts (including private posts) by literal Vietnamese accent-insensitive text, with stable ID pagination. Open the full post through the existing Feed API. Device GPS alone is not a memory.
- `GET /api/feed/travel/me/annual` returns `{years: [{year, tripsCount, checkinsCount, memoriesCount}]}`, sorted newest year first. Counts cover all matching rows, not only the currently loaded page. Trip year is its start date; check-in year is the post creation date in UTC; memories count image/video attachments on check-ins. First-visit province/country years come from the existing passport visits arrays; the client must preserve unavailable/partial geography states rather than displaying a false zero.
- `GET /api/feed/travel/passports/{username}/trips` additionally accepts optional `q` and `year` (1900–2100). The existing visibility, cursor and response contract remain unchanged. Query length is at most 120 Unicode characters and matches title/destination literally (Vietnamese accent-insensitive).

## Join requests, next-trip poll and shared trips

Migration 050. Every route returns the full document `{joinRequests, join, poll, companions}` for its path, so clients replace their state after each write.

| Method | Route | Request / rules |
| --- | --- | --- |
| GET | /api/feed/travel/me/social | Optional `friends` (up to 20 comma-separated usernames) for `companions: [{username, trips, at?}]`. Accepted friends only; `at` requires a shared, current, in-date trip and a `details` passport. |
| PUT | /api/feed/travel/me/social/join-requests/{tripId}/{username} | `{status: "accepted" \| "later" \| "pending"}`. Accepting adds an accepted trip member (50 per trip, otherwise 409). An acceptance can be undone for one hour, which restores the earlier invitation or membership. |
| PUT, DELETE | /api/feed/travel/me/social/poll | `{places: string[2..4], days: 1..14}`. 409 while another poll is open. |
| PUT | /api/feed/travel/me/social/draft | `{option: string \| null}`. Choosing closes voting; null reopens it until `endsAt`. |
| GET | /api/feed/travel/passports/{username}/social | Visitor view; 404 when either person blocked the other. |
| PUT | /api/feed/travel/passports/{username}/social/join | `{tripId, sent}`. 409 unless the trip is shared, current, in date and looking for companions on a `details` passport. |
| PUT | /api/feed/travel/passports/{username}/social/vote | `{option: string \| null}`. Accepted friends of an owner whose passport is not private; 409 once closed. |

- `join` is `none`, `sent` or `accepted`. A `later` answer is never disclosed to the requester, in responses or realtime events. It returns to the owner's list after one day, and withdrawing and asking again does not shorten that.
- `votes` is null for a friend who has not voted while the poll is open. `draft` is always null for visitors.
- Join requests do not create a notification; the owner sees them on their profile, refreshed by the `resources` realtime scope.

## Verification

From the isolated worktree's backend directory: `gofmt -w cmd/feed/travel_private*.go`, `go test ./cmd/feed ./internal/database`. Run the database integration tests with CHATNET_TEST_DATABASE_URL pointing only to a disposable PostgreSQL database; they cover idempotent writes, pagination, validation, and user isolation.

## Verification and limitations

Simulate concurrent edits. Expect a conflict and retained local draft. Check [cursor parsing](../../backend/cmd/feed/travel_private.go#L45). Runtime tests: NOT RUN.

## Change history

- 1.0.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
