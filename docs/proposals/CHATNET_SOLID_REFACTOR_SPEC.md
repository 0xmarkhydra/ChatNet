---
document_id: SPEC-SOLID-001
title: ChatNet SOLID Refactor Specification
version: 0.1.0
status: Proposed for review
owner: ChatNet engineering
scope: Phase 1 specification only
baseline: current working tree in D:\\06-work\\ChatNet
---

# ChatNet SOLID Refactor Specification

## 1. Purpose

Refactor code toward SOLID principles while preserving product behavior, API contracts, authorization, data schema, client parity, and deployment topology.

Phase 1 produces this specification. No production code changes start before user approval.

## 2. Problems addressed

Current architecture has large domain surfaces and mixed responsibilities:

- `backend/cmd/chat` owns conversations, messages, contacts, profiles, privacy, media, push, and realtime.
- `mobile/lib` contains large screens and transport, session, demo, and state responsibilities.
- Frontend architecture already defines `app`, `features`, `shared`, and `platform` dependency direction.
- Existing technical debt audit records security, lifecycle, UI, migration, contract, and test risks.
- Several files combine orchestration, transport, validation, mapping, persistence, and presentation.

Refactor targets responsibility boundaries. It does not extract services or change public behavior by itself.

## 3. SOLID rules

### 3.1 Single Responsibility

Each module owns one primary reason to change. Separate transport, authorization, validation, use-case orchestration, persistence, provider calls, response mapping, and UI state.

### 3.2 Open/Closed

Add provider or policy variants through narrow interfaces only where variation already exists: translation, object storage, mailer, push, realtime, platform bridge, and authentication flow.

Do not add generic plugin systems.

### 3.3 Liskov Substitution

Implementations behind an interface keep error meaning, status mapping, authorization, cancellation, timeout, idempotency, session-generation checks, and response shape.

### 3.4 Interface Segregation

Prefer consumer-owned interfaces such as `UserReader`, `ConversationReader`, `MessageWriter`, `MediaStore`, `TranslationClient`, and `RealtimePublisher`. Do not expose database handles or all-purpose services.

### 3.5 Dependency Inversion

High-level use cases depend on interfaces. Concrete adapters stay at boundaries.

```text
handler/controller -> use case -> domain port
                                      ^
                         database/provider/platform adapter
```

Frontend direction remains `app -> features -> shared`; platform code may depend on shared. `shared` and `platform` must not import `app` or feature modules.

## 4. Scope

### In scope

- Responsibility inventory for backend, frontend, desktop, and mobile.
- Seams around existing external dependencies.
- Extraction of pure validation, mapping, policy, and use-case units.
- Narrow interfaces at domain boundaries.
- Characterization tests before behavior-preserving moves.
- Dependency-boundary checks and ownership documentation.
- Incremental migration with rollback per slice.

### Out of scope

- New product features.
- API route or payload redesign.
- Database schema redesign or migration renumbering.
- Service extraction or new deployment topology.
- Replacing existing frameworks, providers, or storage systems.
- Claiming production E2EE completion.
- Broad formatting or unrelated cleanup.
- Changes to dirty files owned by another task without explicit handoff.

## 5. Refactor slices

### Slice A — Baseline and inventory

Deliverables: dependency map, high-risk file list, characterization tests, ownership map, baseline commands, and unavailable-tool list.

Exit: baseline recorded, no unexplained behavior change, one named owner per target.

### Slice B — Backend boundary seams

Priority: `backend/cmd/chat`, `backend/cmd/auth`, `backend/cmd/feed`, `backend/cmd/call`, then `backend/cmd/translate`.

```text
HTTP handler
  -> request decoder and validator
  -> authorization policy
  -> application use case
  -> repository/provider ports
  -> response mapper
```

Keep route registration, status codes, authorization, body limits, rate limits, timeouts, error behavior, transactions, and realtime lifecycle stable.

### Slice C — Frontend and desktop boundaries

Separate feature API adapters, session ordering, shared transport contracts, desktop platform bridge, notification, media, and capture adapters.

UI components do not perform ad-hoc domain fetches. Main-process validation and stale-response protection remain mandatory.

### Slice D — Mobile boundaries

Start only after `docs/engineering/FLUTTER_STRUCTURE.md` review. First target: `mobile/lib/chat_screen.dart` (7,034 lines). Separate screen composition, state, API gateway, repositories, models, and mapping using `presentation -> state -> data -> core/api`.

Use P0-P4 incremental moves. Each change only moves code and fixes imports; behavior changes use separate work. Do not add files to `mobile/lib/` root. Preserve API, UX, auth, realtime, localization, demo mode, cancellation, and parity behavior. No new package or dependency increase.

Mobile acceptance: `flutter analyze` PASS, feature tests PASS, no `presentation -> core/api`, no `core -> features`, no cross-import inside feature boundaries, unchanged API contract.

### Slice E — Cross-cutting verification

Run available architecture, lint, typecheck, unit, backend, Flutter, desktop, contract, and security checks. Report each as `PASS`, `FAIL`, `NOT RUN`, or `BLOCKED` with evidence.

## 6. Selection criteria

Prioritize files meeting at least two conditions: multiple major responsibilities, high change frequency, security boundary, provider coupling, difficult isolated testing, repeated mode/provider/platform conditionals, or known production blocker.

Do not refactor by line count alone.

## 7. Test and safety gates

Before each extraction: record behavior, extract one responsibility, run focused checks, run architecture and contract checks, review authorization/error/timeout/cancellation changes, and stop if behavior changes are unexplained.

Acceptance: API and auth compatibility, no cross-account stale data, correct realtime reconnect/shutdown, safe provider errors, unchanged transaction/migration behavior, trusted IPC, and i18n support for vi, en, zh, ja, and ko.

## 8. Ownership and integration

Each slice declares:

```text
Agent:
Branch/worktree:
Owned paths:
Files required outside ownership:
Changes:
Tests:
Risks:
Handoff:
```

Only one active writer owns each file. Add files explicitly. Never stage unrelated dirty files or AI-tool directories.

## 9. Review gates

1. User approves scope, exclusions, slice order, and first target.
2. Architecture review checks dependency direction, interface ownership, transactions, and compatibility.
3. Richter reviews authorization, secrets, input limits, error handling, IPC, and regression evidence.
4. Integration review confirms focused diff, tests, ownership compliance, and handoff.

Implementation starts only after Gate 1 approval.

## 10. Risks and mitigation

- Extra abstraction can increase indirection. Use one seam per real variation.
- `backend/cmd/chat` splits can break transaction ownership. Keep use-case transaction boundary explicit.
- Mocks can hide integration defects. Keep contract and integration checks.
- Mobile refactor can break parity or localization. Use focused parity tests.
- Parallel edits can conflict with current dirty worktree. Enforce one owner per file.

## 11. Decisions requested

User review required for scope, exclusions, slice order, first implementation target, mobile timing, acceptance gates, and required checks.
