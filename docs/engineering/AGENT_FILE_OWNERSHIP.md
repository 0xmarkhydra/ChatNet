# Concurrent agent file ownership

**Rule:** One active writer per file at a time. A separate Git worktree prevents accidental working-tree overwrites, **not** merge conflicts or duplicate work.

## Before editing

1. Verify the coordinator-authorized branch, worktree and integration base before editing. Fetch that base (normally `origin/main` for a Main-targeted PR); use the assigned worktree or create a dedicated one only when authorized. Do not edit a teammate's worktree or dirty/untracked files.
2. Announce the assigned agent, branch/worktree, exact paths or glob scope, and intended changes in the task/PR. **An ownership claim requires explicit coordination**; branch names and old worktrees do not prove someone is actively working.
3. Check `git worktree list`, `git status --short` in relevant worktrees, and open PRs/recent commits. Look for edits or pending work touching those paths. Ask the coordinator/owner when uncertain, **before** modifying overlapping files.
4. If another agent owns or is editing a file, **do not edit it**, even in a different branch. Write an integration note/proposed patch for its owner, or request an explicit handoff. Read-only review and tests remain allowed.

## During work

- Limit changes to the agreed files. For critical shared files (especially `frontend/src/app/AuthedApp.tsx`, app router/navigation, `shared/`, feature `index.ts`, API contracts and architecture scripts), assign **one named writer** before editing.
- Ownership of a directory does not override an explicit file assignment. An emergency fix needs coordinator approval and notification to the existing owner.
- Do not force-push, reset another worktree, silently cherry-pick a colleague's unfinished work, or use mass formatting on unowned files.
- Notify the coordinator when the planned diff expands to other files. Suspend the overlapping part until ownership is settled.

## Before PR and merge

1. Fetch the authorized integration/PR target again; compare `git diff --name-only <authorized-base>...HEAD` with the ownership agreement and re-check conflicting worktrees/PRs. Required workflow baselines and gates still apply.
2. Update only from the authorized integration base and only in the assigned worktree. Resolve conflicts by understanding both implementations, not blindly choosing ours/theirs. Never merge or push another target solely because it is the default branch.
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

## Coordinated contract and migration changes

- Agree on migration numbers and the active writer before adding a migration. Keep existing migration history intact and verify on isolated data before rollout.
- Coordinate API, realtime and schema changes with their owners; approve contracts before implementation where required and verify inventory, compatibility, authorization, ordering, session isolation and recovery on the integrated candidate. Keep the one-writer rule for shared specifications. Record unmeasured scenarios as NOT RUN.
- Task-specific assignments belong in the current task/PR. The [historical C integration assignment](../archive/engineering/INTEGRATED_ENTITY_REALTIME_FILE_OWNERSHIP_20261230.md) is optional evidence, not a standing branch authorization.
