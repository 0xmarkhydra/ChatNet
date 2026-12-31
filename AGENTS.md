# ChatNet — Project Agent Rules

Read this project policy and the relevant local skills before editing code.

**Documentation scope:** Active technical rules, contracts and approved decisions are the implementation reference. `docs/archive/` is optional historical evidence, not a mandatory reading list or a source of current requirements. Old reports and drafts cannot override an active rule or confer approval. Consult the applicable current rule, not every document; if sources conflict, preserve existing behavior and seek an explicit owner decision. Keep routine execution logs and temporary benchmarks outside source control. Dated reports retained in this repository belong under `docs/archive/` in the appropriate area; active rules and traceability may link to that evidence without duplicating it. When integrating branches, preserve historical report content and reconcile links to the archived copy; do not recreate an active duplicate.

**Mandatory engineering quality gates (all contributors):** Follow `docs/engineering/AGENT_QUALITY_GATES.md` for preflight, reuse-first, structure, UI/asset/icon standards, performance, optimistic/offline behavior, verification and handoff. Re-read the applicable policies when resuming another agent's task. Before every Mobile PR run `node --test scripts/mobile-policy-check.test.mjs` and `node scripts/mobile-policy-check.mjs origin/main` from the task worktree. Do not introduce new debt, weaken checks or bypass review. Record evidence in the PR template.

**API and data contracts:** Read `docs/03-interfaces/DATA_CONTRACT_STANDARD.md` and ADR-0007 to ADR-0009 in `docs/09-decisions/` before changing a service response, client adapter, entity cache, offline mutation or realtime event. Classify the response, preserve existing clients and test success, failure, authorization and ordering on affected platforms.

**Parallel-agent requirement:** follow `docs/engineering/AGENT_FILE_OWNERSHIP.md`. Only one active writer may edit a given file; coordinate ownership and check other worktrees/PRs before editing. Isolated branches alone do not prevent conflicts.

**Branch safety (all agents):** never run `git switch`, `git checkout` or create a branch in the shared root checkout; do branch work in a dedicated worktree under `.worktrees/` or your task worktree. At the start of every session run `git branch --show-current` and `pwd` to confirm the checkout and branch before editing, and re-check before commit/push.

**Flutter mobile policy (`mobile/`):** Read `docs/engineering/FLUTTER_STRUCTURE.md` and `docs/engineering/FLUTTER_UI_STANDARDS.md` before any `mobile/` change. For Web/PWA-to-Flutter parity or conversion, also read `mobile/PROMPT_JS_TO_DART.md`; use the shared Sovo Design System, not a parallel UI/icon system. Place new code in the target structure described there; do not add new files to `mobile/lib/` root and do not move unrelated files.

**Frontend mandatory policy (all AI agents and human contributors):** New UI uses Tailwind v4 and Sovo tokens; no handwritten CSS in new or existing stylesheets without explicit user approval. The PR CSS gate enforces this. Follow `docs/engineering/FRONTEND_STANDARDS.md`. Read it before any `frontend/` change; follow `docs/engineering/FRONTEND_STRUCTURE.md` for the directory map. New code must not copy legacy architecture or React Hooks violations. No unreviewed baseline increases or CI bypasses.

**Mandatory i18n policy:** Every new or changed user-facing UI must support vi, en, zh (Simplified Chinese), ja and ko from the first PR. Use the shared typed catalogue and locale-aware formatting; never translate user data, names or filenames as UI copy. Read the internationalization section in FRONTEND_STANDARDS.md. Run `npm --prefix frontend run check:i18n` and test language switching before reporting completion. Do not increase i18n baselines or bypass the PR gate.

## Product and implementation context
- Two product lines are active. **Web and PWA** stay supported. The **Flutter mobile app** (iOS and Android) is being rebuilt to a release candidate; the project owner approved this work on 2026-12-22. Store submission, production deployment and merging to `main` remain owner decisions.
- The mobile app has exactly five tabs: Chat, Contacts, Explore, Feed and Profile. Do not add a tab.
- The project owner designs the mobile UI. `docs/design/ChatNet-Mobile.figcraft` is the source of truth, and its most recent version wins. Build what it shows; do not edit the design file or invent layouts. If a screen or state is missing, stop and ask.
- Current stack: React + TypeScript + Vite/PWA frontend; Go services, PostgreSQL and Redis backend. Inspect actual modules, APIs and configuration before choosing an approach.
- Use the established blue-violet (indigo) brand system consistently. Optimize for compact, accessible, responsive desktop/mobile Web UX without unexpected layout shifts.
- Preserve private/group chat, feed/social interactions, notifications, calls and translations. Never put AI provider secrets, privileged Gemini calls or server-only translation logic into client bundles.
- Retain server-side authorization, validation, API/data contracts, rate limits, migration integrity and safe error handling.
- Respect unrelated dirty files, parallel agent worktrees and untracked assets. Only stage task files; never force-push or change deployments implicitly. Use a focused branch, verify, then integrate according to repository policy.
- Write commit subjects as a single-line Conventional Commit in English; do not add a commit body unless requested.
- Truthfully report PASS/FAIL/NOT RUN/BLOCKED and independently identify commit, push, merge, CI and deployment status.

See `docs/engineering/AI_SKILLS_SETUP.md` for source provenance, dispatch and update instructions.

<!-- CODELOCAL-SKILLS:BEGIN -->
## CodeLocal Skills — coding agent instructions

Before a coding task, inspect the repository, existing instructions, project stack,
Git state, affected workflows and contracts. Read the applicable skill(s), not all
nine indiscriminately:

- Server/API/DB/auth/security/migrations: .agents/skills/backend-engineering/SKILL.md and relevant references.
- React/Vite/Next.js frontend behavior, state/forms/API/routing/feature parity:
  .agents/skills/react-frontend-engineering/SKILL.md and relevant references.
- Design system, iOS-inspired UI, responsive, visual quality:
  .agents/skills/ios-inspired-ui-design/SKILL.md and relevant references.
- Any code creation/fix/refactor: additionally read .agents/skills/ponytail/SKILL.md.
  Apply Ponytail **Ultra** as a simplicity *decision policy*, not a plugin mode.
  Challenge unneeded complexity; reuse existing code/platform/dependencies first.
- On explicit review/audit/debt/benchmark/help requests, use
  .agents/skills/ponytail-review/SKILL.md, .agents/skills/ponytail-audit/SKILL.md,
  .agents/skills/ponytail-debt/SKILL.md, .agents/skills/ponytail-gain/SKILL.md, or
  .agents/skills/ponytail-help/SKILL.md as appropriate.

Precedence: project/user-approved scope, correctness, backend authorization, data
and API compatibility, feature parity, accessibility, tests and release safety
always beat code brevity (P0/P1 quality gates). Ponytail Ultra must NOT silently remove requirements,
validation, security checks, error handling or tests. Follow project branch/CI
policies. Report PASS/FAIL/NOT RUN/BLOCKED from evidence; do not invent success,
commit, push, merge, deployment or live testing.

This block was installed by CodeLocal Skills. Existing project instructions remain
in effect. Ponytail is third-party MIT-licensed; provenance is under
`.codelocal-skills/ponytail/`. No marketplace plugin or hooks are installed.
<!-- CODELOCAL-SKILLS:END -->
