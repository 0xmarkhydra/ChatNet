# Agent engineering quality gates (mandatory)

Applies to every contributor, including agents resuming interrupted sessions. This is an execution and review contract, not a replacement for the existing domain standards.

## 1. Before editing (preflight and ownership)

- Verify the assigned branch/worktree and fetch the authorized task integration base (normally origin/main for a Main-targeted PR). Inspect staged/unstaged/untracked changes, relevant open PRs and AGENT_FILE_OWNERSHIP.md. Stop on a wrong worktree; do not change unauthorized branches. Required workflow comparison bases below still apply. Claim exact paths and coordinate overlaps. On handoff, preserve existing work and re-read applicable instructions at that branch's commit before continuing.
- Read AGENTS.md, applicable skills (Ponytail for every coding task; engineering and UI skills as relevant), and the standards below. Record in task/PR notes which files were inspected, existing implementation to reuse, scope, test plan and risks.
- Trace actual callers, state owners, APIs, tokens, localization, tests and installed dependencies. Search for a shared equivalent before creating a component, helper, hook, repository, picker, asset, icon, dependency or abstraction. No competing implementation or new package without owner approval.
- Treat existing code violations as legacy debt, not precedent. Do not modify baselines, suppress rules, weaken tests or change unrelated files to pass a gate.

| Scope | Required sources and implementation |
| --- | --- |
| Web/PWA/Desktop renderer | FRONTEND_STANDARDS.md, FRONTEND_STRUCTURE.md, DESIGN_SYSTEM.md, UI_SKILL_ORCHESTRATION.md; React 19, strict TypeScript, existing router/state/API adapters, source-owned shadcn/Radix, Tailwind v4, Sovo semantic tokens, lucide-react, shared typed i18n |
| Mobile | FLUTTER_STRUCTURE.md, FLUTTER_UI_STANDARDS.md, DESIGN_SYSTEM.md; Flutter/Riverpod, shared core widgets, SocoTokens, AppIcon + LucideIcons, existing shadcn_ui adapter, existing tr() localization; PROMPT_JS_TO_DART.md for Web parity |
| Emoji/sticker/GIF | docs/chat-sticker-library.md and actual Web/Mobile catalog/picker/transport; reuse approved GIPHY provider and IDs, preview and fallback; no alternate pack, hardcoded provider host in a feature, or emoji substitute for navigation icons |
| Backend/API | Backend engineering skill, actual service contracts, ownership and tests; server-side authorization, validation, idempotency, safe errors, migrations, integration tests |

## 2. Structure, performance and UX acceptance

- Keep feature ownership, public exports and allowed dependency direction. No API request in UI build/render; no new cross-feature deep imports. Split by responsibility, not arbitrary line counts. New Flutter code follows target folders; do not move unrelated legacy files.
- Preserve optimistic UI, offline-first behavior and server reconciliation for applicable writes; reuse the existing mutation/outbox/queue implementation. Check rollback, retry, persistence, idempotency, cache synchronization, session isolation, duplicate requests, stale responses and race conditions. Critical writes show pending until acknowledged. No silent success or blind retry of ambiguous writes.
- Reuse approved UI primitives, theme/tokens, icons and assets. No duplicate UI kit, ad hoc palette, Material/Cupertino glyph for new Mobile product UI, or new handwritten Web CSS without approval. Respect existing approved exceptions; any new exception requires explicit owner review and narrowly scoped policy change, never an inline bypass.
- Preserve scroll position, stable keys, input/focus, keyboard, safe area, accessibility, responsive layout and loading/empty/error/retry states. Use localized visible copy, tooltip and semantics; verify vi/en/zh/ja/ko.
- Avoid unnecessary rebuilds, duplicate requests, image/video reinitialization, eager heavy work and resource leaks. Dispose controllers/listeners/timers; guard async completion after unmount or session changes. Measure before/after performance when an optimization is claimed (frame timing, request count, render count or memory as appropriate). No speculative memoization or needless framework additions.
- Compare before/after on real affected flows; use fixture or an explicitly authorized test environment for writes. Never mutate production data in automated tests. Preserve existing user-approved behavior.

## 3. Automated enforcement

Run from the intended worktree root:

```sh
node --test scripts/mobile-policy-check.test.mjs
node scripts/mobile-policy-check.mjs origin/main
```

The dependency-free Node guard compares the actual Dart source against the merge base, including local untracked Dart files. It rejects added occurrences of legacy glyphs, raw Icon outside AppIcon, direct competing icon imports, provider literals outside the existing GIPHY picker, high-confidence literal UI copy, new lint suppressions, invalid new file placement, cross-feature deep imports, core-to-feature imports, presentation-to-core-api imports and model-to-UI imports. Unchanged legacy occurrences and deletion are allowed. No mutable baseline or skip flag. The script is a conservative text scanner: aliases, generated/dynamic code, semantic state/performance problems and some comments/strings need human review. Do not treat a green result as proof of full compliance.

Before integration, run `node --test scripts/document-policy-check.test.mjs` and `node scripts/document-policy-check.mjs`. The numbered controlled Markdown collection requires complete metadata, unique document IDs and exactly one matching version, owner and path in the approval register. Approved and In Review records require review metadata; an Approved document also requires an approval decision. Archive contents are not inspected by this gate. Passing the gate neither approves a document nor proves authority, implementation status or release readiness.

The mobile policy also enforces an acyclic graph across all local Dart libraries, independently of the merge base. Imports and exports (including every conditional alternative) are dependency edges; `part` files belong to their owning library. Missing local targets, duplicate part owners, unsupported directive URIs and library dependency cycles must be resolved, not baselined or ignored. Local directive URIs must use literal paths. The preamble scanner complements, but does not replace, Flutter analysis.

The Mobile engineering policy workflow runs the guard and its self-tests on PRs and pushes to main/dev; existing Flutter Web release checks still run. Web/PWA retains its existing CSS, design debt, architecture, React Hooks, i18n, baseline, test and build gates. Backend retains Go and integration gates. Do not duplicate or relax these.

For Mobile changes also run dart format on task files, flutter analyze, relevant flutter test and build as required by the Flutter standards. For Web/PWA run npm lint, architecture, design system, unit tests, build and feature checks. When AuthedApp changes, also run `npm --prefix frontend run check:authedapp-growth` against freshly fetched origin/main. The PR workflow compares against its actual target ref; no mutable growth baseline. Review feature ownership and require the Web/PWA quality check in branch protection. For backend run appropriate Go tests and integration checks. Report the exact commands, PASS/FAIL/NOT RUN/BLOCKED and visual/runtime evidence. A static gate is not a runtime test.

## 4. PR review and release

- Fill the PR template with ownership, sources read, reuse evidence, test status and gaps. Reading cannot be proven by a checkbox or by CI: reviewer must inspect the actual diff and evidence.
- Require the Mobile policy / no new debt check and applicable existing CI checks in GitHub branch protection/rulesets, plus human review. Repository workflow files alone do not enable remote branch protection. Do not self-merge or deploy.
- Gate changes and new exceptions must receive explicit owner review. No disabling CI or broad exemptions. Keep exceptions narrowly scoped and document reason, owner and expiration/removal condition.
- At handoff, record branch, exact paths, unfinished changes, test evidence and next step. Re-run applicable preflight and checks when taking over, even when the previous session reported success.

# Local pre-push checks

Run `git config core.hooksPath .githooks` from the repository root to install
the pre-push hook for this worktree's repository. The hook runs frontend lint,
TypeScript checks and a focused Vitest test. Git for Windows runs the shell hook.
Run the full regression separately before integration.
