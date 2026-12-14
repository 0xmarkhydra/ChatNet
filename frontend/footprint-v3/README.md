# Travel footprint — design checkpoint

Preview-only snapshot of the profile travel experience reviewed on 2026-12-11.

- Interactive MapLibre map, compact range switch, expanded map and timeline.
- Destination cards in a two-row horizontal carousel.
- Check-in memories and featured trips, with local SVG artwork.
- FakeAPI: 12 provinces, 5 countries, 6 trips and 6 sample check-ins.
- The integration preview overlays the travel components without modifying the original application files. The real travel write endpoints are blocked by the preview. Other application APIs still use the configured production backend; do not use this preview to test unrelated write operations.

## Run the integrated preview

From this checkpoint's worktree root, with Node.js and Git installed:

1. Ensure the travel-layout base commit `9a48ca36` is available locally (the original preview was built from `feat/profile-travel-classic-layout`).
2. Create its isolated base worktree: `git worktree add --detach .footprint-integration-preview 9a48ca36`.
3. Install the frontend dependencies using the repository's normal dependency installation workflow, then run `node frontend/footprint-v3/setup-integration.cjs` on Windows to reuse the installed dependencies in the base worktree.
4. Run `node frontend/node_modules/vite/bin/vite.js --config frontend/footprint-v3/vite.integration.config.ts`.
5. Open http://127.0.0.1:5298/, sign in, and open your own profile's travel tab. Sample check-ins are only enabled for the owner profile preview.

The separate early standalone preview uses `frontend/footprint-v3/vite.config.ts` on port 5297. The integrated preview is the current design.

## Scope and verification

This is a local development checkpoint, not a production-ready integration. Fake data, Vite overlays, and the detached base worktree must not be shipped with the main application. Map markers represent region centers, not exact check-in locations. SVG artwork is illustrative. The live preview's changed modules returned HTTP 200; authenticated browser interaction and a full production build have not been verified. No backend schema or production source file changes are included. The separate Travel page is future work.
