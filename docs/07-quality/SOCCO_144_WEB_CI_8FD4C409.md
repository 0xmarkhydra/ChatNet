# SOCCO-144 — Web and Tailwind evidence

Source `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`, target origin/main at `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`. The runner verified a clean checkout before and after execution. frontend/src/features/chat/api/avatar.ts matched both the target and fixture revision 3922d5e3. The fixture covered group and channel endpoints, uncached GET and PUT payloads. ChatSection.tsx imported both adapters and keyed results by group or channel ID.

## Stage 1 Web

Windows, Node v24.21.0, the same lockfile and VITEST_MAX_WORKERS=2. WSL failed with `Wsl/Service/0x8007274c`. The runner reported tool-missing when spawning npm. A temporary script outside the checkout called `run(['--target', 'origin/main', '--lanes', 'web'], dependencies)` from scripts/ci/stage1-runner.mjs with createDeps(root). Its Windows adapter invoked node_modules/npm/bin/npm-cli.js through Node with the original arguments and working directory. The gates and clean-tree checks remained unchanged.

| Runner command | Result | Exit |
|---|---|---|
| frontend:check:i18n | PASS | 0 |
| frontend:lint | PASS | 0 |
| frontend:check:architecture | PASS | 0 |
| frontend:check:tailwind-policy | PASS, 7/7 gate tests | 0 |
| frontend:test:unit | PASS, 429 suites, 1750/1750 tests | 0 |
| frontend:build | PASS, TypeScript and Vite | 0 |

Runner schema 2, preflight: [], clean: true. Web passed. Aggregate BLOCKED (exit 2) because five unselected lanes were NOT RUN.

## Additional Web/PWA workflow gates

| Command | Result | Exit |
|---|---|---|
| node frontend/scripts/tailwind-css-pr-check.mjs origin/main | FAIL, 40 new CSS lines. Token changes in frontend/src/styles/tailwind.css included f5d5b874, afcf1687 and 0ad36d1d. | 1 |
| npm --prefix frontend run check:design-debt | FAIL, 37 file/metric increases. tsx.arbitraryPx 113/100 and tsx.arbitraryBreakpoint 111/9. Most increases involved Journey, Profile and Travel. | 1 |
| Browser, PWA and live call gates | NOT RUN | — |
| Hosted Web/PWA workflow | BLOCKED. Run 50595769219 on main failed before checks according to SOCCO-100. | — |

The two failing gates prevented closure. The recorded next step was to fix violations or obtain applicable commit-specific CSS review, then rerun the workflow without changing baselines. No application or CI configuration changed in that run.
