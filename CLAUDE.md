@AGENTS.md

# ChatNet — Claude-specific rules

The shared project policy is imported from `AGENTS.md` above; change shared rules there. The rules below apply to Claude and take precedence over their counterparts in `AGENTS.md`.

<!-- CODELOCAL-SKILLS:BEGIN -->
## Claude skill paths

Wherever `AGENTS.md` points to `.agents/skills/<name>/`, read `.claude/skills/<name>/` instead. Read each applicable skill once; do not load both copies.
<!-- CODELOCAL-SKILLS:END -->

## Frontend changes

For every `frontend/` change, also apply the relevant React and Ponytail skills. Do not expand lint or architecture baselines, even with review.
