# Concurrent agent file ownership

**Rule:** One active writer per file at a time. A separate Git worktree prevents accidental working-tree overwrites, **not** merge conflicts or duplicate work.

## Before editing

1. Fetch `origin/main`; create a dedicated branch/worktree. Do not edit a teammate's worktree or dirty/untracked files.
2. Announce the assigned agent, branch/worktree, exact paths or glob scope, and intended changes in the task/PR. **An ownership claim requires explicit coordination**; branch names and old worktrees do not prove someone is actively working.
3. Check `git worktree list`, `git status --short` in relevant worktrees, and open PRs/recent commits. Look for edits or pending work touching those paths. Ask the coordinator/owner when uncertain, **before** modifying overlapping files.
4. If another agent owns or is editing a file, **do not edit it**, even in a different branch. Write an integration note/proposed patch for its owner, or request an explicit handoff. Read-only review and tests remain allowed.

## During work

- Limit changes to the agreed files. For critical shared files (especially `frontend/src/app/AuthedApp.tsx`, app router/navigation, `shared/`, feature `index.ts`, API contracts and architecture scripts), assign **one named writer** before editing.
- Ownership of a directory does not override an explicit file assignment. An emergency fix needs coordinator approval and notification to the existing owner.
- Do not force-push, reset another worktree, silently cherry-pick a colleague's unfinished work, or use mass formatting on unowned files.
- Notify the coordinator when the planned diff expands to other files. Suspend the overlapping part until ownership is settled.

## Before PR and merge

1. Fetch `origin/main` again, compare `git diff --name-only origin/main...HEAD` with the ownership agreement, and re-check conflicting worktrees/PRs.
2. Update the branch from `origin/main` only in its own worktree; resolve conflicts by understanding both implementations, not blindly choosing ours/theirs.
3. Test the **integrated result** (lint, architecture, unit tests, build, relevant manual QA). State skipped checks honestly.
4. Push for review; **never self-merge**. Release ownership only once handoff is acknowledged or work is merged/abandoned.

## Handoff template

```
Agent:
Branch/worktree:
Owned paths:
Changes in progress:
Files required outside ownership (do not edit):
Tests/risks:
Handoff to:
```

**Limitations:** This is a coordination rule, not an automatic cross-process lock. Existing running agents must read the updated policy or receive the assignment explicitly; GitHub branch protection and CI cannot prevent every semantic conflict.

## Integrated entity and realtime work

The project owner authorized integration into `nguyentoanC`. The shared root and `main` remain outside this integration. This table records file boundaries and acceptance order for AGENT-179 through AGENT-195.

| Work | File boundary | Prerequisite and integration check |
|---|---|---|
| 192 | `docs/09-decisions/0007-*` through `0009-*`, `docs/03-interfaces/DATA_CONTRACT_STANDARD.md` | Approve the contract before implementation. |
| 179, 180 | `backend/internal/database/migrations/108_*`, `109_*`, matching rollback files, `migrate.go` | Reserve 108 for object versions and 109 for the outbox. Verify migrations on a database copy. |
| 181, 183, 184, 185, 187 | `backend/cmd/chat/`, `backend/internal/httpx/`, `docs/03-interfaces/openapi.json`, `realtime.asyncapi.json` | 181 follows 180. 183 and the error catalog precede 185. 187 requires 179. Verify authorization, ordering and inventory. |
| 182, 186, 194 | `frontend/src/app/hooks/`, `frontend/src/shared/api/`, Contacts client files, `mobile/lib/core/api/`, Contacts state files | 182 uses the shared connection. 186 follows 188. 194 follows 181, 182, 185, 186 and 188. Verify session isolation and reconnect. |
| 188, 189 | Shared contract fixtures and platform tests | 188 follows 192. 189 requires the Contacts route and live store. Historical pilot evidence is in `docs/archive/quality/CONTACTS_PILOT_MEASUREMENTS.md`; record new measurements in task/PR evidence, not by editing the historical report. Record unmeasured scenarios as NOT RUN. |
| 190, 191 | API, error and realtime catalogs, database schema, SRS, traceability matrix, operations documents | Publish error codes before 184. Reconcile documents after implementation and measurements. Verify inventory and links before rollout approval. |
| 193, 195 | This file and the QA baseline report | Integrate A through E into the authorized branch. Run inventory and backend, Web and mobile gates. Record remaining checks separately. |

Migration 110 is reserved for Contacts metadata versions and pagination indexes. Check the migration directory and other active work before reserving another number. Keep one writer per file, including the shared API specifications.
