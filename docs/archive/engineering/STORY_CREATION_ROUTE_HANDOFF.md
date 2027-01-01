# Story creation route integration

The coordinator explicitly approved the Story navigation block in AuthedApp.tsx for feat/story-creation-hub. Changes are confined to this worktree. The separate AuthedApp refactor and Story resilience worktrees are not modified.

## Root cause

The old composer route changed the route-owned Feed/Profile surface without preserving its background location. Clearing the draft before Router committed navigation allowed the route-to-draft effect to recreate the chooser.

## Integrated fix

- useStoryCreationRoute owns composer visibility from the actual URL, retains local draft data until the route is exited, and guards duplicate close requests.
- RouteTree retains the exact background location while a creation route is open.
- AuthedApp now delegates only its Story creation routing block to the new hook. All existing call sites remain unchanged.
- Existing Story viewer navigation, backend endpoints, and publication contracts are unchanged.

## Verification

- Story and RouteTree tests: 114/114 PASS.
- TypeScript/Vite build and lint/i18n PASS.
- Chromium application-level smoke with mocked authenticated API responses: desktop 1440x900 and mobile 390x844. Backdrop, close button, Escape and browser Back each close once. Feed retains its DOM, scroll and layout on every sampled animation frame; no additional Feed GET requests.
- Real authenticated production account and Safari/iOS are not covered by this smoke.

When merging the concurrent AuthedApp refactor, preserve the new import and useStoryCreationRoute call. Do not restore the old storyRoute/storyReturn/useEffect block.
