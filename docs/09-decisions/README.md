---
document_id: ADR-INDEX-001
title: Architecture Decision Records
version: 1.2.2
status: Draft
owner: System Architecture
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Architecture Decision Records

| ADR | Decision | Record type | Concern |
|---|---|---|---|
| [ADR-0001](0001-electron-desktop-shell.md) | Electron for the First Desktop Release | Original ADR in `docs/archive/desktop/adr` | C-10 |
| [ADR-0002](0002-sse-realtime-delivery.md) | SSE and Redis Pub/Sub for Realtime Chat Updates | Retrospective | C-04 |
| [ADR-0003](0003-server-side-ai-provider-secrets.md) | Server-Side Storage of AI Provider Keys | Policy | C-05 |
| [ADR-0004](0004-multi-process-backend-container.md) | Multiple Go Services in One Container Behind Gateway | Retrospective | C-07, C-08 |
| [ADR-0005](0005-mls-e2ee-opt-in-pilot.md) | Opt-In MLS E2EE Pilot Disabled by Default | Existing documentation | C-11 |
| [ADR-0006](0006-per-service-authorization.md) | Per-Service Authorization and Gateway Routing | Policy | C-01, C-02 |
| [ADR-0007](0007-normalized-entity-contract.md) | Normalized Has, Object, State, Sync Contract | Decision, Accepted | C-04, C-08 |
| [ADR-0008](0008-realtime-resume-and-outbox.md) | SSE Resume with Redis Streams and a Transactional Outbox | Decision, Accepted | C-04 |
| [ADR-0009](0009-cursor-pagination-standard.md) | Cursor Pagination Standard | Decision, Accepted | C-04, C-08 |

[System architecture](../02-architecture/SYSTEM_ARCHITECTURE.md#101-stakeholder-và-mối-quan-tâm) defines concerns C-01…C-11.

## ADR structure

Include context, decision, alternatives considered, consequences, evidence and review triggers. Track decision status separately from document approval and acceptance.

Retrospective ADRs record source behavior. They do not establish approval. Leave alternatives open until the architect confirms the original rationale. Approved status requires a named reviewer and date.

## Change history

- 1.2.2 (2026-12-30) — Recorded ADR-0007 to ADR-0009 as Accepted decisions.
- 1.2.1 (2026-12-30) — Translated the document into English.

- 1.2.0 (2026-12-30) — Added ADR-0007 through ADR-0009 as proposals and updated the baseline.
- 1.1.0 (2026-11-19) — Added ADR-0002 through ADR-0006 and the concerns table.
- 1.0.0 (2026-11-19) — Initial baseline draft.
