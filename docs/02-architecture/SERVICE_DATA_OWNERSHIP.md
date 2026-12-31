---
document_id: ARC-OWN-001
title: Table ownership by service
version: 1.5.0
status: Draft
owner: System Architecture
baseline_commit: 3873d977628255d42f150b0518078ae9da6e0409
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Table ownership by service

## Summary

ChatNet has logical service boundaries but shared PostgreSQL, shared migrations and direct cross-domain SQL. A logically named owner and a passing static guard are not proof of database isolation. Resolve write ownership before physical separation or independent deployment.

## 1. Scope and audience

Scope of SOCCO-231/SOCCO-237. Audience: backend engineers, architecture reviewers. This draft defines proposed ownership rules and the transition sequence; it does not approve a topology change.

## 2. Ownership rules

- Every referenced table must have one logical writing owner. Code outside the owning domain must not add direct SQL writes. The [ownership guard](../../backend/internal/database/ownership_test.go) records explicit overrides and otherwise infers an owner from source access; inferential ownership and shared helpers must be reviewed before independent deployment.
- The guard separates documented read dependencies (`crossServiceReads`) from `legacyCrossServiceWrites`. Existing write exceptions are migration debt, not permission to create a new cross-domain writer. An addition requires an approved architecture decision; remove each retired exception when its SQL write is eliminated. No blanket exemptions or widened table grants.
- Scan runtime Go source inside the service tree, including nested domain modules. Keep fixtures and test-only SQL separate. Shared runtime SQL helpers must be explicitly attributed and reviewed by the [shared-source guard](../../backend/internal/database/ownership_shared_test.go); static scanning does not prove physical grants or actual execution.
- The pure business-rule packages `backend/cmd/feed/internal/marketplace`, `backend/cmd/feed/internal/travel`, `backend/cmd/chat/internal/profile` and `backend/cmd/chat/internal/contacts` may use only explicitly reviewed calculation dependencies. Keep HTTP handlers, persistence, session and external-service adapters outside these package roots. The [domain import guard](../../backend/architecture/domain_boundaries_test.go) checks the shared allowlist in the backend-wide test suite; review new imports explicitly rather than adding infrastructure to the pure domain. This does not imply a new service or runtime boundary.
- Keep transactions, identity/session controls, authorization, data invariants, idempotency, ordering and cleanup intact when relocating a write. Do not replace an atomic operation with multiple uncoordinated remote calls. Test failure, retry, concurrent changes and rollback before retiring the exception.
- Keep the existing database and deployments during module extraction. A module owner is not automatically a new process, schema or database. New service boundaries, schema grants and migration changes require a separate reviewed compatibility plan.

The [historical source inventory](../archive/engineering/SERVICE_OWNERSHIP_BASELINE_20261231.md) is optional evidence for the starting point. The guard is the current static dependency record, not a database access-control mechanism.

### Legacy write families to resolve

The proposed owner contract is an internal boundary first, not a new network endpoint. Complete each family's acceptance checks against the existing behavior before removing its legacy write declaration.

| Operation family | Existing logical owner | Transitional write debt and proposed boundary | Required acceptance checks |
| --- | --- | --- | --- |
| Group and message moderation | Chat owns conversations, messages, attachments, pins and reports; Translate owns message translations | Feed coordinates a group or message report decision. Move Chat's state and cleanup behind its owner contract; coordinate Translate invalidation without splitting the current atomic decision. | Decision, affected content, attachments, pins and translation state remain consistent; rejected, repeated and interrupted decisions preserve the expected state; group visibility and authorization retain existing behavior. |
| User profile, privacy and storefront fields | Auth owns `users` | Chat updates profile, media and privacy; Feed updates storefront introduction. Define field-level ownership and an Identity-controlled update boundary without mixing these independent changes. | Omitted fields remain unchanged; concurrent updates to independent fields are preserved; media and privacy updates retain authorization, error and response semantics; old clients remain compatible. |
| Activity and recipient state | Feed owns activity notifications; Chat owns safety recipients and follow notifications | Chat creates group activity/reminder notices; Feed marks activity read or hidden across these sources. Define owner-mediated state transitions and a stable notification identity. | Retries, cancellation, worker restart and concurrent read/hide operations preserve the intended recipient set, unread counts and ordering; no duplicate or lost notice; existing response and privacy behavior preserved. |
| Call lifecycle | Call owns `call_revocations` | Chat records membership removal and blocking revocations atomically. Keep the owner boundary coordinated with the membership/block operation. | Confirmed state changes and revocation remain consistent; duplicate and concurrent requests are safe; failure leaves the existing authorization guarantee intact; no asynchronous permission window. |
| Translation lifecycle | Translate owns `message_translations` | Chat edits, deletes or expires messages; Feed handles moderation cleanup. Define owner-controlled invalidation covering each lifecycle, including expiry workers. | Latest permitted content and translation state agree after edits, deletion, expiry, retry and worker restart; stale or removed content is not returned; existing message transaction guarantees preserved. |

For every family, run paired integration evidence on an isolated test database: success, retries, concurrent transitions, failure and rollback, and old-client compatibility. Compare committed data and intended events against the baseline. Do not add runtime endpoints, grants, asynchronous handoffs or new infrastructure merely to remove an entry from the static registry. A passing source scan alone is not acceptance.

## 3. Proposed refactor sequence

1. Confirm ownership of every existing table/domain and unresolved declarations. Inventory cross-owner writes and freeze new ones; do not mistake the current allowlist for separation.
2. Retire write debt one operation family at a time. Introduce explicit owner/module contracts and test the entire transaction and recovery semantics before moving a SQL write. Preserve existing API and client behavior.
3. Extract Travel and Marketplace as internal modules of Feed, with separate domain logic and repositories. Keep one deployment initially; do not introduce new cross-domain SQL or move tables merely to fit a directory.
4. Extract Profile, Privacy and Contacts as clear internal modules of Chat/Identity. Define the eventual Identity boundary and field ownership before moving data. Chat continues to provide membership and block checks; consumers remain responsible for authorization.
5. Standardize event ownership, outbox, retry, idempotency and recovery at the domain boundary ([ADR-0008](../09-decisions/0008-realtime-resume-and-outbox.md)). Keep session verification fail-closed and measure revocation latency before replacing shared session access.
6. Separate migration ownership and deployments only after contracts, privileges, rollback and independent failure behavior are tested. Start with logical schemas and Least Privilege on the existing PostgreSQL instance if approved; no database split is implied.
7. Consider physical database separation only for measured scaling, isolation or operational needs; no new broker or orchestration system is required for this refactor.

## 4. Verification and limits

The source guard at this baseline was audited with the existing and recursive scanners. The recognized table, owner and cross-access inventory matched exactly; new tests cover runtime module traversal and separate read/write registries. No PostgreSQL grants, migration run, production topology or actual service isolation were verified. The earlier baseline citations remain historical; see the optional archive for counts and source-scan limitations.

## Change history

- 1.5.0 (2026-12-31) — Centralized the pure-domain guard and included Chat Profile and Contacts; no deployment or approval change.

- 1.4.0 (2026-12-31) — Established proposed owner contract acceptance criteria for each legacy write family; implementation approval and integration evidence remain pending.

- 1.3.0 (2026-12-31) — Recorded the pure domain dependency boundary and shared-source guard. No deployment or approval change.

- 1.2.0 (2026-12-31) — Clarified logical ownership, separated legacy write debt from read dependencies, and documented a proposed modular refactor sequence. No deployment or approval change.

- 1.1.1 (2026-12-30) — Translated to English; content unchanged.
- 1.1.0 (2026-12-30) — Added front matter. Re-reconciled every line number at `5e23db61`. Updated `push_subscriptions`: Feed and Call no longer read it directly.
- 1.0.0 — First version at `fc932eb0`.
