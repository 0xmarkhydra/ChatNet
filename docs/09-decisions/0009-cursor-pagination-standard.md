---
document_id: ADR-0009
title: Cursor pagination standard
version: 0.2.0
status: Approved
owner: API Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022; IETF RFC 9110"
---

# Cursor pagination standard

**Record type:** decision. **Decision status:** Accepted on 2026-12-30 by delegation of the project owner.

## Context

Each endpoint paginates differently: `offset`, `before`, `after` or `cursor`. Some lists are unbounded:

- `GET /api/conversations` defaults to `limit = 2147483647` for old-client compatibility, plus `offset` (`backend/cmd/chat/conversations.go:234`, `:243`).
- `GET /api/friends` reads the whole friend list (`backend/cmd/chat/friend_store.go:56–63`).
- Stories use a fixed `LIMIT 100` (`backend/cmd/feed/stories.go:45`).

Cursors already exist in the Ranked Feed (`backend/cmd/feed/posts.go:256`, `:349`; `backend/cmd/feed/ranking.go:31–51`), Comments (`backend/cmd/feed/comment_pages.go:28`), the Marketplace cart (`backend/cmd/feed/marketplace.go:167`) and the Notification center, each with its own format.

## Decision

1. New routes use opaque cursors. Clients never parse a cursor.
2. A cursor encodes a keyset over a stable sort key plus `id`, for example `(created_at, id)` or `(priority, id)`. A matching index is required.
3. Parameters: `limit` with a server-defined cap, and `cursor`. Response: `meta.nextCursor`, `meta.hasMore`.
4. The first page is a `replace`. Later pages `append` within the same generation and carry the first page's list revision; they are checked by cursor and generation, not rejected for an equal revision. The adapter accepts only the page for the cursor it is waiting for and drops late pages from an old generation.
5. Ranked or relationship-dependent lists (Ranked Feed): de-duplicate by ID. When relationships or access change, cancel the generation and reload from the first page. De-duplication cannot recover skipped posts.
6. Cursors expire. An expired cursor returns `400` with a dedicated error code and the client reloads from the start. The Ranked Feed cursor expires after 7 days today (`ranking.go:48`).
7. `offset` is used only for stable, bounded data.
8. Existing routes keep their behavior. Defaults are never changed silently.

**Note:** a cursor fixed to a point in time does not freeze the whole data set. The Ranked Feed keeps the first page's `at` timestamp, but `priority` still changes when friendships change (`posts.go:63–70`).

## Consequences

- Review the index for each keyset query before exposing the route.
- Choose page sizes after measuring the queries on large data.

## Review triggers

Random page access becomes a requirement. A cursor must be shared across devices.

## Change history

- 0.2.0 (2026-12-30) — Accepted by delegation of the project owner. No change to the decision text.
- 0.1.2 (2026-12-30) — Clarified that appended pages are not dropped by the revision rule.
- 0.1.1 (2026-12-30) — Translated to English. Added the Marketplace cart cursor.
- 0.1.0 (2026-12-30) — First proposal.
