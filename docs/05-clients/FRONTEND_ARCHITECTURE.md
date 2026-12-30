---
document_id: WEB-ARC-001
title: Web Client Architecture
version: 1.1.2
status: Draft
owner: Web Engineering
baseline_commit: df711347df997560d1be2131dd4f02d898563f98
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Web Client Architecture

## Summary

The session response cache handles eligible GET requests. [Feed state](../../frontend/src/features/feed/hooks/useFeedData.ts#L22) separates active and saved posts. [Chat history](../../frontend/src/features/chat/hooks/useMessageData.ts#L118) partitions messages by room.

## 1. Scope and audience

Client developers, designers and QA engineers. Source reference: [frontend/src/app/hooks/useApiRequest.ts:45](../../frontend/src/app/hooks/useApiRequest.ts#L45).

### Experimental Contacts pilot

The [Web and PWA adapter](../../frontend/src/features/contacts/api/contacts.ts#L9) requests the friend snapshot routes first. Only a 404 on a request that has not been aborted triggers legacy fallback. [readSnapshot](../../frontend/src/shared/api/entityStore.ts#L27) restores array order. The session-scoped SDK reads versions and list revisions. The [live Contacts store](../../frontend/src/features/contacts/api/liveContacts.ts) applies authorized contact events and fetches deltas after a gap. The server gates the route.

### Proposed session ownership

Keep ordered IDs separate from versioned objects. Scope cached projections by viewer and query. Reject responses from previous generations. Keep transient state outside durable data. The shared SSE connection resumes with the last applied stream ID and handles resync frames.

## 1.1.Technology baseline

The Web and shared Desktop renderer use React 19, TypeScript 5.9, Vite 7.3.7, React Router 7, Tailwind CSS 4 and Lucide React. Vitest, Testing Library/browser fixtures and Playwright are used by the existing frontend test toolchain.

## 2. Application composition

- frontend/src/main.tsx creates the React root and applies the application router.
- frontend/src/app/App.tsx composes the signed-out Auth screen or the authenticated application tree.
- frontend/src/app/AuthedApp.tsx owns the authenticated shell.
- frontend/src/app/providers/ provides session-scoped dependencies and shared authenticated context.
- frontend/src/app/router/ owns route parsing and top-level navigation.
- frontend/src/platform/ contains platform adapters such as the Desktop bridge.
- frontend/src/shared/ contains feature-independent UI, contexts, types and utilities.
- frontend/src/features/ owns domain behavior and feature-specific API adapters.

## 3. Feature modules

The source baseline has these feature areas:

| Feature | Responsibility |
|---|---|
| auth | Registration/login, session management and E2EE device/key utilities |
| calls | Call lifecycle, room UI, media controls, consent and translation |
| chat | Conversations, messaging, groups, channels, media, search, read state and E2EE pilot UI |
| contacts | Friends, contacts and social graph |
| discover | Discovery and marketplace UI |
| feed | Social posts, comments, stories and interactions |
| i18n | Localization and translation support |
| notifications | In-app and push notification UI |
| profile | Profile and visitor profile surfaces |
| pwa | Install/update/offline behavior |
| settings | User and application settings |

## 4. Route model

Top-level tabs:
- /chat
- /contacts
- /discover
- /marketplace
- /feed
- /profile
- /notifications

Additional route families:
- /calls
- /settings
- /users/{username} for visitor profiles
- /feed/posts/{id} for shareable post detail
- /chat/{id} for shareable conversation detail

The app router owns route parsing and tab selection. Feature components own their business state and API calls.

## 5. Dependency direction

The mandatory frontend standard defines:
- app may compose features;
- features may depend on shared;
- shared and platform must not import app or feature modules;
- cross-feature imports go through the owning feature's public index.ts;
- backend calls belong in the owning feature's api/ layer or an established shared transport;
- UI components must not add ad-hoc domain fetch calls.

Architecture checks are implemented in frontend/scripts/architecture-boundaries-check.mjs and its self-check.

## 6. State and session ownership

The application distinguishes local UI state, URL state, session/auth state and server state. Authenticated providers are keyed by session identity. Async reads must account for cancellation, request ordering and session identity so stale responses cannot leak data across accounts. Mutations must preserve idempotency and outbox semantics.

## 7. Styling and design ownership

Tailwind CSS v4 utilities and Sovo semantic tokens are available. Tailwind Preflight is deliberately disabled while legacy CSS remains. Existing theme, feature CSS and source-owned shared UI components remain authoritative.

See [Design system and accessibility](DESIGN_SYSTEM_AND_ACCESSIBILITY.md) and the active engineering standards in docs/engineering/.

## 8. Quality controls

The frontend package exposes:
- lint ratchet and ESLint report;
- Vitest unit/component tests;
- architecture boundary check;
- TypeScript typecheck and Vite build;
- feature-specific browser/logic checks for sessions, chat, outbox, media, calls, translation, notifications, PWA, accessibility-adjacent UI and responsive layout.

See [Test strategy](../07-quality/TEST_STRATEGY.md) and [CI gates](../07-quality/CI_QUALITY_GATES.md).

### Current feature boundaries

The [authenticated shell](../../frontend/src/app/AuthedApp.tsx) delegates session/runtime and feature presentation. Chat's [outbox reconciliation](../../frontend/src/features/chat/hooks/useChatOutboxReceiptReconciliation.ts) consumes server receipts; the [realtime hook](../../frontend/src/app/hooks/useAppRealtime.ts) supplies connection and resynchronization behavior. Profile owns the [Travel Passport client](../../frontend/src/features/profile/api/travelPassport.ts), while the backend contract remains authoritative.

## Verification and limitations

Edit a post present in two lists. Check both views after a delayed read. Verify session teardown across outstanding requests. Runtime checks: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
