# SOCCO-130 Web layout baseline

Source revision: `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9` (origin/main).

The [screenshots](./socco-130-baseline/) were captured with Google Chrome and Playwright against Vite on a detached worktree. Viewports are 390 × 844 and 1440 × 900 at scale 1. API requests use local fixtures from the layout check. External requests were blocked.

## Captured routes

| Screen | Requested path | Observed path |
| --- | --- | --- |
| Feed | / | / |
| Chat | /chat | /chat |
| Contacts | /contacts | /contacts |
| Discover | /discover | /discover |
| Market | /marketplace | /marketplace |
| Profile | /profile | /soco_user |
| Notifications | /notifications | /notifications |
| Travel | /travel | /travel |
| Settings | /settings | /settings |
| Calls | /calls | /contacts/calls |

## Limits

The signed-in fixture is synthetic. Some endpoints return an empty object and show error states, including Feed and Discover. The images show those states as observed. The existing layout check also failed on its initial conversation visibility assertion because the mobile list was hidden. Interactive states, signed-out screens, and full fixture coverage remain open.

## Additional states

- Feed and Discover with populated fixtures.
- Marketplace with an empty catalog.
- Signed-out login screen.

Each state has both viewport sizes. The original route captures include error states. The screenshots establish a visual baseline. Detailed interaction coverage remains outside this capture.
