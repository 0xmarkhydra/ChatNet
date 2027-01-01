---
document_id: WEB-PWA-001
title: Web and Progressive Web App
version: 1.2.0
status: Draft
owner: Web Engineering
baseline_commit: 399eb8e0ff2528d1f47f8220e3129d9d19dacfe0
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Web and Progressive Web App

## Summary

The service worker selects public assets. [Session responses](../../frontend/src/app/hooks/useAppSession.ts#L19) have separate ownership. [Contacts](../../frontend/src/features/contacts/api/contacts.ts#L5) bypasses the response cache.

## 1. Scope and audience

Client developers, designers and QA engineers. Source reference: [frontend/public/sw.js:23](../../frontend/public/sw.js#L23).

## 1.1.Build and runtime

The Web client is a React/TypeScript application built with Vite. Vite runs locally on port 5173 and can proxy /api requests to a configured API origin. Production build emits the SPA assets and a versioned service worker.

The Web application is served by Nginx in the frontend container. Nginx proxies API and streaming requests to the backend Gateway.

## 2. Service worker behavior

frontend/public/sw.js defines a build-specific cache name. It precaches the offline page, web manifest and public icons. During activation it removes older ChatNet caches and claims clients.

The fetch policy is deliberately restrictive:
- navigation requests are network-first and fall back to the offline page;
- API requests are not cached;
- media URLs and URLs containing query parameters are not cached;
- requests with Authorization headers are not cached;
- only explicitly public files and fingerprinted build assets may enter the runtime cache;
- user-specific HTML and authenticated pages are not retained across logout/account switch.

This behavior supports a safe public-asset cache and offline fallback. It does not establish a complete offline messaging or background-send guarantee. Non-public responses MUST explicitly declare a non-cacheable policy, such as `private, no-store`; do not rely on browser visibility of cookie headers as a cache-isolation boundary.

Code splitting MUST preserve existing offline behavior. A dynamic chunk that has never been fetched is not guaranteed to be available offline. Any optimization that changes first-use offline availability requires an explicit compatibility decision and corresponding tests.

## 3. Update flow

Vite emits the service worker with a unique build identifier. The PWA update component and check:pwa script cover update signaling. The browser still controls service-worker lifecycle and installation behavior; browser/device acceptance is required.

## 4. Push notifications

The frontend integrates push configuration/subscription endpoints and OneSignal initialization. The Chat service exposes push config, subscription create/delete and test operations. Provider delivery depends on OneSignal configuration and browser permission.

A local test fixture does not prove actual push delivery to every browser, installed PWA or terminated device.

## 5. API and media behavior

The frontend uses feature-owned API modules and the shared transport. Media upload and clipboard image proxy behavior are routed through backend capability checks. Signed URLs and authorization headers must not be written to public caches or logs.

## 6. Responsive and accessibility requirements

Web/PWA is expected to work across mobile and desktop viewport sizes. Responsive layout, keyboard navigation, accessible names, focus management, contrast and reduced-motion behavior require their own test evidence. A successful build is not visual or accessibility acceptance.

Use WCAG 2.2 as the target reference. Do not claim blanket conformance without a completed criterion-level assessment.

## 7. Verification commands

From frontend/:
- npm run lint
- npm run test:unit
- npm run build
- npm run check:pwa
- npm run check:pwa-cache-browser (after build; loopback Chromium smoke using the built service worker)
- npm run check:session
- npm run check:offline-browser
- npm run check:onesignal
- npm run check:incoming-sound

The package contains many additional feature-specific checks. See TEST_CATALOG.md for grouping. Record verification results separately; a listed command is not execution evidence.

### Current Web feature scope

[Router coverage](../../frontend/src/app/router/StoryRouting.test.tsx) distinguishes Story viewer and background navigation; the [Story editor](../../frontend/src/features/feed/components/StoryEditor.i18n.test.tsx) and [viewer audio](../../frontend/src/features/feed/components/StoryViewer.audio.test.tsx) have separate source checks. [Travel Passport](../../frontend/src/features/profile/components/TravelPassportPage.tsx) is a profile feature, not a proof of offline availability. [Chat reconnect](../../frontend/src/features/chat/hooks/useChatOutboxReconnect.ts) reconciles pending delivery separately from the service worker's public asset cache.

## Verification and limitations

Switch accounts, go offline and inspect Cache Storage. Private API responses must not be served from the public asset cache. The loopback browser smoke establishes behavior for synthetic responses with explicit cache policy, not deployment or physical-device acceptance.

## Change history

- 1.2.0 (2026-12-31) — Clarified explicit cache policy and first-use offline compatibility, and documented the built-worker browser check. Draft; no deployment status assigned.

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
