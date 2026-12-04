# Feed Mutation Engine Integration (Web/PWA)

**Date:** 2026-12-04
**Branch:** `feat/feed-mutation-engine-adoption` (branched from `origin/main` after PR #412)
**Scope:** Feed posts, comments, post reactions, and story publish/delete; no backend, Flutter or Chat/MLS outbox changes.

## Implementation

- `shared/lib/mutationEngine.ts`: exported **`createSessionMutationEngine`** for session-scoped, **in-memory** optimistic mutation coordination and safe read-only reconciliation. It does **not** construct or reuse the durable Marketplace Checkout journal. The existing `createMutationEngine` uses the same in-memory path plus the unchanged verified Checkout durable queue.
- `feed/hooks/usePostReactions.ts`: post like/emoji request now uses engine optimistic preview, request validation, authoritative cache commit and guarded rollback path. On network timeout/ACK loss, uses the contract-verified `GET /api/posts/:id?comments=none` through `engine.reconcile`, **never replays the POST toggle**.
- `feed/hooks/usePostComments.ts`: comment create, edit/delete and desired-state comment like/unlike use the in-memory engine; original per-post queue still serializes full comment snapshots. Pending comment previews are rendered immediately, authoritative responses patch all Feed/Profile/Saved/Search caches. No durable replay of POST create or report.
- `feed/hooks/usePostComposer.ts`: Post create/editor request now passes through the same in-memory engine, with session-scoped action locks and immediate preview for create. Draft stays in the composer on failure; cannot silently retry POST create or PATCH edits.
- `feed/hooks/useStoryActions.ts`: Story create and delete use the engine. Pending Story now uses account-scoped state, while explicit retry UI and delete rollback are retained; session visit guards reject late responses. Replies sent to chat remain owned by the **existing Chat outbox**, not this engine.

## Safety boundaries

1. Backend does **not** provide verified create-post/comment/story idempotency keys. No auto retry or persistence of these writes has been enabled. If an ACK is lost, the outcome is uncertain and must be reviewed before explicit resubmission.
2. Post like/emoji reaction endpoints are toggles: identical POST replay can **reverse** an earlier success. Only authoritative GET reconciliation is safe.
3. For Comment Like and Edit/Delete, the API may return a partial comment snapshot; the code does not force optimistic counts based on incomplete pagination. It accepts only validated authoritative mutation responses.
4. The in-memory coordinator is intentionally **not** a second persistent queue. Persistent queue and marketplace-specific Web Locks remain scoped to Marketplace Checkout.
5. Existing UI callbacks, React 19 hooks, per-post comment order, route cache patching, E2EE, realtime and Chat/Flutter responsibilities are preserved.

## QA and release checklist

- Post Like/Unlike and emoji changes: immediate preview, validated success, lost ACK => one read-only reconciliation, **no duplicate POST**.
- Comments: submit with attachment, reply to comment, edit/delete, comment like/unlike; pending/comment count/Feed/Profile synchronization.
- Post: create plain text/photo, cancel/edit, switch account mid-request and return (A→B→A).
- Story: publish media/text, delete/rollback, explicit retry after a rejected request and session switch.
- Offline/Slow 3G: no automatic create/reaction replay on reconnect; verify error and pending copy.
- Browser E2E with authenticated staging backend: **NOT RUN** in this branch. Unit/React tests and quality gates are required before PR.

## Verification on 2026-12-04

- **1,199 / 1,199 frontend unit tests PASS** (296/296 files), including new Feed reaction integration tests and shared session-engine tests.
- **Production build + TypeScript PASS**, with non-blocking pre-existing Vite chunk-size/MLS import warnings.
- **Lint PASS (0 React findings)**; i18n PASS for vi/en/zh/ja/ko.
- **Architecture PASS** (1,015 files), Feed API Contract PASS, Tailwind policy 7/7 PASS, optimistic checks PASS.
- **Live browser + production backend QA NOT RUN.** No commit, push or PR in this coding session.

## Additional code-review findings

- **Session isolation:** `pendingPost` and `pendingComments` are already account-scoped via `useFeedUiState` / `useScopedState`. Story pending was not; updated it to use `useScopedState(sessionId)` so A → B → A cannot render a former account's draft/pending Story.
- **Story uncertain ACK mitigation:** after a Story POST starts, an unavailable or invalid response now marks it `unconfirmed`, not `failed`. The Story tray does not expose a retry button until the user has reviewed their Stories; only pre-send upload errors retain retry. Rapid double-taps are guarded per session.
- **Outstanding limitation (high priority):** Post and Comment creation still lack backend idempotency/status lookup. Manually resubmitting after lost ACK can duplicate content. There is no automatic replay, but frontend-only code cannot guarantee exactly once.
- **Regression protection:** POST reaction lost ACK is verified with a single GET and no replay; GET failures remain unconfirmed. Scoped state prevents late account writes.
- **Manual QA needed:** authenticate on staging and test A → B → A, failed Story creation with explicit retry, rapid submit, comment reply/media, post edits, reaction toggles on Slow 3G. Browser E2E not performed in this review.

**Note:** A browser may receive a network failure *after* the backend committed a create; client-only logic cannot provide exactly-once for unsupported endpoints. Server-side idempotency/status API support is a separate backend task.