# Frontend engineering standards (mandatory)

This is the single source of truth for **new and changed frontend code** in ChatNet. It applies equally to humans, ChatGPT, Claude and automated coding agents. Read `AGENTS.md` / `CLAUDE.md` and the relevant React and Ponytail skills first; use `docs/engineering/FRONTEND_STRUCTURE.md` for the directory map.

## Goal and scope

Ship correct Web/PWA and Desktop-compatible React 19 + strict TypeScript code **without recreating the technical debt being removed**. Follow the established API/auth, privacy, realtime, E2EE, offline outbox, translation and UI/UX contracts. A passing build does not prove runtime correctness.

Do not treat existing legacy patterns as permission to repeat them. Legacy violations in `frontend/lint-baseline.json` and `frontend/scripts/architecture-baseline.json` are **debt ceilings, not design examples**.

## Concurrent-agent ownership

Follow `docs/engineering/AGENT_FILE_OWNERSHIP.md` before changing files while other agents work. Agree on an exclusive writer for each modified file, especially `app/AuthedApp.tsx`, router/navigation, `shared/` and contract files. A worktree isolates local edits but does not reserve files; if ownership is unclear or overlaps, stop that edit and coordinate a handoff. Review the final diff against the agreed scope before PR.

## File ownership and dependency direction

- `app/`: application composition, top-level providers, layouts and navigation. Domain behavior belongs to its feature. `platform/`: environment adapters, receiving domain dependencies through explicit interfaces.
- `features/<name>/`: owner of its UI, hooks, domain logic, state, styles and API adapters. Prefer `components/`, `hooks/`, `api/`, `lib/`, `utils/`, `types.ts` only when useful.
- `shared/`: genuinely feature-independent types, UI, contexts and utilities. Do not turn it into a dumping ground or put feature business rules there.
- Allowed direction: `app → features → shared`; `platform` and `shared` must not import `app` or `features`. A feature must not import `app`.
- Cross-feature imports go **only through the owning feature's deliberate public `index.ts` exports**. Do not deep-import its `components/`, `hooks/`, `lib/`, `types.ts` or `api/`. Prefer `import type` for type-only dependencies, but type-only imports still respect boundaries.
- No dependency cycles. Place shared contracts at the lowest legitimate owner rather than importing back from a parent component; keep public barrels narrow to avoid cycles.
- Backend calls belong in `features/<owner>/api/` (or an established shared transport). UI components must not add direct domain `fetch` or `apiFetch` calls. Keep methods, payloads, auth, idempotency and error semantics unchanged unless explicitly authorized.
- No arbitrary line-count limit. Split a large file when it mixes independent responsibilities, has difficult-to-test effects or causes unnecessary coupling; do **not** split mechanically, create one-hook-per-component wrappers or move complexity into an oversized `shared/` module.

### AuthedApp composition and growth ratchet

`frontend/src/app/AuthedApp.tsx` is the composition root: provider/route/shell selection and cross-feature wiring only. Feature data selection, local state, mutations, effects, and feature-specific JSX belong to the owning feature. Reuse its controllers and view contracts. Do not relocate a monolith into a new wrapper, compress formatting to pass checks, or create an app-level dumping ground.

Run `npm --prefix frontend run check:architecture` and `npm --prefix frontend run check:authedapp-growth` after fetching main. PR CI compares the actual file against the target branch: nonblank source lines, TypeScript syntax nodes, and local state/ref call sites may not increase. The base moves with each merge; there is no editable numeric baseline or arbitrary fixed LOC target. Missing base refs fail the check. Add feature capabilities at their owners and keep composition wiring small; any exceptional contract change requires explicit owner review of the rule, not an inline suppression. Static metrics are a guardrail, not proof of good architecture; review responsibility boundaries and avoid cosmetic compression.

## React 19 and state ownership

- Follow Rules of Hooks, purity, immutable updates and strict TypeScript. No Hook calls in conditions/loops; no reading or writing `ref.current` while rendering; no derived state stored unnecessarily.
- Use effects to synchronize with **external systems**. Derive values while rendering; use a component `key` or appropriately scoped state when identity changes. No chained effects to mirror props or reset UI state.
- Include real effect dependencies, provide cleanup and guard stale closures. Do not silence React Hooks lint to avoid investigating semantics.
- Distinguish local UI state, session/auth state, URL state and server state. Keep a clear source of truth; avoid redundant Context/caches. Context is not a default global store.
- Every async read must consider abort/cancellation, request ordering and session identity, including A → B → A. A late response/callback must not leak previous-account data or overwrite newer state.
- Treat mutations separately from reads: avoid automatic retries after ambiguous writes, preserve idempotency keys, optimistic state and outbox delivery/recovery guarantees.
- An ambiguous write (timeout, lost acknowledgement or server error) is unconfirmed, not proof of failure. Replay only when the server enforces idempotency and the established flow permits the same account, operation, key and payload. Otherwise reconcile using authoritative reads and keep the outcome unconfirmed. Reconnect must not implicitly replay unrelated writes. Preserve the separate approved Chat outbox contract.
- Invalidate older read revisions when a mutation begins. Revalidation must respect session identity and latest-wins ordering even if cancellation is not honored. A cached snapshot or ordinary refreshed list is not acknowledgement of a pending write. Require authoritative reconciliation before clearing its pending state.
- Persistent mutation journals must be bounded, account-scoped and restricted to the fields required for the approved operation. Generic checkout journals must not contain credentials, payment data or arbitrary request bodies. If the established flow requires a durable journal before sending, storage failure must leave the write unsent. Keep distinct feature-specific storage contracts separate.
- Keep E2EE key material, WebRTC/LiveKit device/room lifecycle and push/PWA subscriptions in their established ownership boundaries.

## UI, accessibility and performance

- Preserve indigo design tokens, semantics, responsive breakpoints and existing flows. Verify mobile/desktop scroll ownership, overlays, focus and keyboard navigation, dialogs, loading/empty/error/retry states.
- UI refactors require before/after checks of affected screens. Do not call a passing snapshot a substitute for real interaction QA.
- Prefer lazy-loading genuinely heavy routes or features only after identifying a measured bundle or UX problem. No automatic dependency additions (router, query/cache, state manager, form library) just to follow trends.
- Keep render and API responsibilities separate but avoid unnecessary `useMemo`, `useCallback`, providers and abstractions.

## Internationalization (mandatory for every UI change)

- Supported app locales: `vi`, `en`, `zh` (Simplified Chinese), `ja`, `ko`. App language is independent of AI message/call translation. Do not add other app locales without explicit product approval.
- Use `useUiTranslation()` from `@/shared/i18n/locale` inside React components. In pure helpers, accept the translator or locale as a parameter. Store typed keys in menu/tab/config definitions and translate at render time; never store localized labels as IDs or API values.
- Add new keys in the relevant module under `frontend/src/shared/i18n/locales/{vi,en,zh,ja,ko}/`. Reuse existing keys where semantics match. Every locale must have identical keys and placeholders. Do not ship missing translations or use runtime AI to translate UI.
- All visible copy is in scope: headings, buttons, placeholders, titles/tooltips, accessibility labels, dropdowns, empty/loading/error/validation states, confirmations, toast and notification templates, relative dates and numeric counts. English hardcode is also prohibited; the scanner alone cannot detect every case.
- Use `formatUiRelativeTime`, `formatUiDate`, `formatUiNumber` with `useUiLocale()` (or pass the locale to pure utilities). Use count interpolation and plural variants for counts; do not concatenate translated fragments or hardcode `vi-VN` in displayed dates.
- Keep usernames, display names, file names, group/channel names, location names and user-generated text verbatim. Insert them as interpolation values; preserve API enums, IDs and payloads. For backend notifications, translate known event types/error codes, not arbitrary server text.
- A locale change must update the current UI without losing drafts, selections or form data. Add regression tests for all five locales on new flows, including at least one dynamic value and error/empty state when applicable. Check layout with longer labels and CJK text in browser.
- Before PR: run `npm --prefix frontend run check:i18n`, `node frontend/scripts/check-i18n-hardcode.mjs --extended`, relevant component tests and build. The extended inventory is a review aid, not proof of full coverage. Existing baseline entries are debt, not permission to add more. Never raise the baseline to pass CI.

Example:

```tsx
const t = useUiTranslation()
const locale = useUiLocale()
<button aria-label={t('common.send')}>{t('common.send')}</button>
<time>{formatUiRelativeTime(post.createdAt, locale, t('feed.justNow'))}</time>
<span>{t('feed.authorPost', { name: authorName })}</span>
```

## UI design skills and conflict precedence

For UI design, UI implementation, responsive fixes and visual review, follow [UI skill orchestration](UI_SKILL_ORCHESTRATION.md) in addition to this standard. The vendored `ui-ux-pro-max` skill is a **read-only design/UX advisory**, not an alternative design authority or automatic theme generator. Approved Sovo tokens, existing shadcn/Tailwind source, Penpot references and `ios-inspired-ui-design` keep precedence. Never apply externally generated colors/fonts, install packages, or rewrite CSS resets without explicit review.

When present and approved, `socco-ui-fidelity` and `docs/DESIGN.md` add screen-specific visual checks. These currently may be pending integration in another agent's worktree; do not overwrite that uncommitted work. Review responsive and accessibility evidence, and report when Python-based UI UX Pro Max search is unavailable rather than claiming it ran.

## Shared UI and design system

- For new or modified UI, follow [Sovo Design System](DESIGN_SYSTEM.md) for the approved font-family, typography, spacing, radius, color semantics, control/icon sizing, elevation, motion, and responsive/a11y checks. Apply these tokens incrementally; do not restyle unrelated legacy screens.

- New reusable controls belong in `frontend/src/shared/ui/`, with feature logic staying in the owning feature. Check for an existing shared control before adding another variant.
- **All new interface styling must use Tailwind CSS v4 utilities and Sovo semantic tokens** from `frontend/src/styles/tailwind.css`. Do not introduce new handwritten `.css` rules for features, layouts or components, or append handwritten rules to legacy stylesheets without the user's explicit prior approval. This includes adding `@keyframes` or global overrides; approved reusable animation tokens belong in the shared Tailwind theme. Keep Lucide React for icons.
- The CI PR guard (`npm run check:tailwind-policy` tests and `scripts/tailwind-css-pr-check.mjs origin/main`) checks **added CSS lines** across `frontend/**/*.css`. Deletions and untouched legacy CSS are allowed. CSS exceptions require an `APPROVED` GitHub PR review by the configured `CSS_APPROVER_LOGIN` on the **exact current PR head commit**; approval comments, labels or declarations inside the PR are not evidence. Set the repository Actions variable `CSS_APPROVER_LOGIN` to the owner's GitHub login; leave it unset to disallow all exceptions. GitHub branch protection must require the Web/PWA frontend job so CI failure blocks merging. Never commit an exception override into the source.
- The PR gate deliberately does not yet statically reject dynamically constructed inline `style` props or JavaScript DOM style mutations. Reviewers must flag new UI styling done that way as well; prefer Tailwind except for explicitly approved cases.
- shadcn/ui components are **source-owned** in `shared/ui/`, not a runtime UI package. Before adding a component, inspect the generator's diff, keep imports within the `shared/` boundary and add behavior/a11y tests. The project alias is `@/*`.
- Tailwind Preflight is deliberately **disabled** while legacy CSS remains. Do not switch to `@import "tailwindcss"`, regenerate global resets, or replace existing feature styles as part of unrelated work. Any migration requires screen-by-screen visual QA and an explicit PR.
- Use `cn()` from `shared/lib/utils.ts` to combine Tailwind classes. Do not copy a new button/dialog/input implementation into each feature or introduce competing icon/UI libraries.
- Existing feature CSS remains supported until its owner migrates it; do not mix mass CSS rewrites with behavior changes or blindly add `!important` to win selector conflicts.

## Page and asynchronous UX contract (new or changed screens)

- A page must declare who owns vertical scrolling: the app shell or the page body, never both by accident. Make the content region flex/grid-safe with `min-width: 0` and `min-height: 0` where needed. Do not add arbitrary `100vh`/fixed heights to a feature page or shift the shared header/sidebar when switching routes.
- Preserve the same shell, header, navigation, page width and primary scroll owner while loading, empty, error and populated states change. Check short desktop height, mobile keyboard/safe area, narrow viewports and browser Back/Forward.
- Every remote read must distinguish **initial loading**, **refreshing existing data**, **empty success**, **recoverable error** and **permission/session failure**. Use the existing `AsyncSectionFallback` or feature-owned state UI; give retry only when safe, and do not erase usable cached content just to show a full-page spinner.
- Loading placeholders should resemble the content being loaded, be `aria-hidden` so assistive technology hears a single status message, and disable animation for reduced-motion users. No silent `Suspense fallback={null}` for a user-visible page where loading blocks interaction.
- For new interactive UI, reuse `shared/ui` shadcn/Radix primitives first; retain feature-owned styles where necessary. Keep visible focus, Escape/keyboard semantics, accessible labels and minimum 44px touch targets for primary mobile actions.
- Prefer existing semantic Sovo tokens and Tailwind utilities for new styles; do not introduce global selector overrides, feature-wide `!important`, or another independent button/menu/dialog design. Do not migrate unrelated legacy CSS without before/after visual proof.
- Screen changes need component behavior tests for loading/empty/error/retry and appropriate browser layout smoke tests. A stale browser test must be updated to the current intentional route/responsive DOM; do not make the production layout regress merely to satisfy old selectors.

## Required workflow for AI-generated and human code

1. **Inspect:** read the relevant code, contracts, existing tests and ownership; check current Git state and instructions. Start from freshly fetched `origin/main` in an isolated branch/worktree. Never change someone else's dirty files or worktree.
2. **Scope:** state the user-visible behavior, ownership boundaries, risks and affected callers. If a necessary change crosses an assigned scope, write a migration guide or coordinate with the owner.
3. **Implement:** make the smallest complete change; keep API and UX parity and don't introduce debt under the excuse of legacy precedent.
4. **Verify:** add focused behavior/regression tests, including negative paths and stale responses where relevant. Run `npm run lint`, `npm run check:architecture`, `npm run test:unit`, `npm run build` and relevant feature-specific checks from `frontend/`.
5. **Report:** list changed files, reasons for design decisions, real test results (PASS/FAIL/NOT RUN/BLOCKED), user-visible risk and manual QA gaps. Commit/push independently; **never self-merge**.

Changes to either baseline require a separate explanation of each removed entry and **must not increase** the set/count of accepted debt. Never add `eslint-disable`, `@ts-ignore`, fake tests or loosen CI thresholds merely to pass. If an exceptional suppression is necessary, justify it at the precise site and request human review.

## Pull request acceptance criteria

- New code follows ownership/import/API rules and introduces **zero** new architecture or React Hooks findings; old debt only decreases.
- Typecheck/build, unit tests, architecture checks and lint pass on the **PR merge candidate**, not merely on an isolated branch.
- Relevant session, outbox, calls, push, translation and visual checks have evidence, or their absence is explicitly marked `NOT RUN` with risk.
- Architecture/lint baseline changes are ratchets only. PR reviewers inspect the diff for hidden code motion, API/security changes, unjustified abstractions and unmet manual QA.
- CI green is necessary, **not sufficient**. Require human review and GitHub branch protection for the required checks; these repository files cannot configure remote branch protection on their own.
