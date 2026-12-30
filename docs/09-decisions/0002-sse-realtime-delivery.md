---
document_id: ADR-0002
title: SSE and Redis Pub/Sub for Realtime Chat Updates
version: 1.0.3
status: Draft
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# SSE and Redis Pub/Sub for Realtime Chat Updates

**Record type:** Retrospective. The decision follows from baseline source. The original rationale and alternatives remain undocumented. The architect must confirm the decision before approval.

## Context

Clients need message, read receipt, conversation, friendship, privacy and call signaling updates without continuous polling. Chat shares a backend container with other services and uses Redis for transient coordination ([system architecture](../02-architecture/SYSTEM_ARCHITECTURE.md#6-phụ-thuộc-dữ-liệu-và-hạ-tầng)).

## Recorded decision

- Chat serves Server-Sent Events at `GET /api/events`. An `update` event carries JSON with a `type` field. A `session-revoked` event signals an invalid session.
- Redis Pub/Sub delivers per-user data within the backend. It provides no replay source.
- Web uses native `EventSource`. Because `EventSource` cannot set the Authorization header, the bearer token travels in the query string.
- Live call translation uses a separate WebSocket channel with a single-use ticket outside SSE.

## Alternatives

The alternatives considered remain undocumented. A review of Git history and repository handoffs on 2026-11-19 found the following evidence.

- The backend `text/event-stream` handler first appeared in commit `bb015c4` (2026-10-01, "feat: add ChatNet media uploads and polish mobile UI"). The commit message gives no reason for selecting SSE.
- The [Agent 4 handoff](../archive/agent-handoffs/agent-4/2026-10-19-phase3.md) records client resynchronization on SSE reconnection, browser network recovery, tab visibility restoration and every 90 seconds. This describes a consequence. The original rationale remains unknown.

Leave the original rationale and alternatives such as WebSocket or long polling for the architect to confirm.

## Observed consequences

- Delivery provides no replay or exactly-once guarantee. Clients must resynchronize conversations and unread counts from the server after interruptions. See [REQ-CHAT-014](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-014).
- Query tokens can appear in access or debug logs. Exclude stream URLs from logs.
- Payload schemas remain partial and unversioned. See gaps in the [event catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md#3-đề-xuất-proposed).
- Each publishing handler filters recipients. Do not assume uniform membership checks across event types ([REQ-CHAT-006](../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md#req-chat-006)).

## Evidence

- [Route registration for `GET /api/events`](../../backend/cmd/chat/main.go) (line 233) and [SSE handler](../../backend/cmd/chat/realtime.go) (line 53)
- [Authentication middleware accepting query bearer tokens for `EventSource`](../../backend/internal/authx/jwt.go)
- [Web realtime hook](../../frontend/src/app/hooks/useAppRealtime.ts)
- [Realtime event catalog](../03-interfaces/REALTIME_EVENT_CATALOG.md) and [limited AsyncAPI contract](../03-interfaces/realtime.asyncapi.json)

## Review triggers

Revisit when replay or ordering guarantees are required (proposed in [ADR-0008](0008-realtime-resume-and-outbox.md)), when removing query tokens or when introducing versioned event contracts.

## Change history

- 1.0.3 (2026-12-30) — Translated the document into English.

- 1.0.2 (2026-12-30) — Checked at `5e23db61`. Located the SSE handler in `backend/cmd/chat/realtime.go` and linked ADR-0008 on resume and outbox.
- 1.0.1 (2026-11-19) — Added commit provenance under Alternatives.
- 1.0.0 (2026-11-19) — Retrospective baseline draft.
