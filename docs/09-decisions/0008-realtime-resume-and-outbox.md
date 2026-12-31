---
document_id: ADR-0008
title: SSE resume with Redis Streams and a transactional outbox
version: 0.2.0
status: Approved
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# SSE resume with Redis Streams and a transactional outbox

**Record type:** decision. **Decision status:** Accepted on 2026-12-30 by delegation of the project owner.

## Context

SSE uses Redis Pub/Sub on a per-user channel (`backend/cmd/chat/realtime.go:53`). The `update` frame has no `id:` field (`realtime.go:102`, `:161`). The server does not read `Last-Event-ID`. Pub/Sub stores nothing, so events sent while a client is disconnected are lost.

The Web client compensates with a window of seen IDs, a `chatnet:sse-reconnected` event that reloads conversations, and a 20-second timer, while the tab is visible, that reloads conversations and reloads contacts when the last contacts load is older than 60 seconds (`frontend/src/app/hooks/useAppRealtime.ts:155–161`, `:466–471`). Web opens two connections to `/api/events` per tab: `useAppRealtime.ts:163` and `frontend/src/features/calls/components/CallManager.tsx:100`.

There is also a gap between commit and publish. Sending a message commits at `backend/cmd/chat/message_send.go:383` and publishes at `:403`. If the process dies between those lines, the event is never sent.

## Decision

1. Each user channel uses one length-capped Redis Stream. SSE sends `id: <stream id>`. Native `EventSource` resends the last *received* `Last-Event-ID` on its own, which does not prove the client applied that event. The client therefore records the ID of the last event it applied successfully and reconnects with it explicitly (`?after=<id>` on a new `EventSource`). The server replays from `after` when present, otherwise from `Last-Event-ID`. Events are idempotent by ID: the client ignores any event at or below its last applied ID.
2. When the resume ID is outside the window, the server sends a `resync` frame. If the server can name the affected scope (for example from outbox rows still in PostgreSQL), the frame carries it and the client reloads only that scope. If the stream was trimmed and the scope cannot be determined, the frame carries `scope: all` and the client reloads every loaded list and the unread summaries.
3. Events are classified by the cost of losing them:

| Class | Events | Mechanism |
|---|---|---|
| Must deliver | Message send, edit, recall. Group membership changes. Friend relationships. Blocks and access revocation. | Transactional outbox: write the outbox row in the business transaction; a worker pushes it to the Stream. One row per business change, not per recipient. |
| Resync allowed | Feed, Stories, likes, notifications, ordinary profile changes. | Stream without outbox. Client reconciles on reconnect or refresh. |
| No replay | Typing, presence, upload progress. | Pub/Sub or TTL State. Not written to the Stream. |

4. Each tab keeps one SSE connection. `CallManager` receives events through an in-process emitter on the shared realtime stream. One connection across tabs needs separate coordination and is deferred.
5. The client stores the cursor only after the whole event batch has been applied.

## Options considered

| Option | Assessment |
|---|---|
| Hand-built buffer with Redis `INCR` + list | Reimplements what Streams already provide. Rejected. |
| Streams without an outbox | Cannot cover a commit followed by a crash before publish. Accepted for the "resync allowed" class. |
| Switch to WebSocket | Does not solve replay. A transport change needs its own ADR. |

## Consequences

- Adds an outbox table and a worker. More DB writes for the must-deliver class.
- More Redis memory, bounded by the stream length cap. Replay window decided: at most 1,000 events per user and at most 24 hours, and whichever limit is reached first trims the oldest events. AGENT-189 measures Redis memory and load before rollout.
- The token still travels in the `EventSource` query string. The log-exposure risk is recorded in ADR-0002 and needs separate work.

## Review triggers

Measurements show the outbox pushes message-write p95 over budget. The transport changes. Ordering across several channels becomes a requirement.

## Change history

- 0.2.0 (2026-12-30) — Accepted by delegation of the project owner. Fixed the replay window: 1,000 events or 24 hours per user.
- 0.1.2 (2026-12-30) — Cross-review fixes: resume from the last applied event, not the browser-managed `Last-Event-ID`; full resync when the lost scope is unknown; corrected the polling description.
- 0.1.1 (2026-12-30) — Translated to English; content unchanged.
- 0.1.0 (2026-12-30) — First proposal after cross-review.
