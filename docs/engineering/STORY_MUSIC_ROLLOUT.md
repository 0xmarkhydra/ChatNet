# Story music rollout and verification

## Build configuration

- In the Railway **frontend** service, set `VITE_JAMENDO_CLIENT_ID` to the application ID authorized for ChatNet. Redeploy (rebuild) the frontend. Vite embeds the identifier at build time; changing only the runtime environment of an existing image is insufficient.
- The identifier is visible to browser users. Do not use a confidential API secret or another application's credentials.
- Both Dockerfiles accept the build argument. For local Docker Compose, set the variable in the local root .env file; for Vite dev, use frontend/.env.local. Do not commit real credentials.
- Leaving the variable empty keeps unrelated builds working, but Jamendo search and playback are unavailable.
- Backend supporting 1–300 second music segments must be deployed before frontend clients can publish segments longer than 15 seconds.

## Release checks

Record the deployed frontend and backend commit/build IDs. Use authorized QA accounts, not production user content. Confirm:
1. Search and preview an authorized Jamendo track; publish and reload a 30-second video with music longer than 15 seconds.
2. Progress follows video playback, pauses while video buffers, and reaches completion only when video ends. If music is shorter or unavailable, video continues.
3. Original video sound stays off when explicitly muted, including when music fails.
4. Save/reopen draft, publish, reload, view from another authorized account, pin/unpin highlight, verify expiry and delete. Verify no duplicate Story on ambiguous response once the idempotency rollout is approved.
5. Repeat on Chromium, Safari/iOS and Android Web/PWA; test slow/offline transitions and rapid Story switching.
6. Record CI status and Go integration results. Do not classify a missing log or a local build alone as a passing production test.

## Ownership and follow-up

Story route/resilience changes and native Flutter Story parity are separate active worktrees. Feed create idempotency is tracked by PR #444. Coordinate with their owners rather than editing overlapping files. This release does not change deployment settings or production data.
