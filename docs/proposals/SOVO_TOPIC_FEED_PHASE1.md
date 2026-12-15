# Sovo Phase 1 — Topic, Feed & Personalization

Branch `feat/sovo-topic-feed-v2` · 2026-12-15 · In local verification

Users can browse public topics, select or skip interests, adjust their feed and open the same topic from a post or its detail view. Nearby posts use the existing discovery screen and require an explicit location action. Personalization uses no GPS signal.

## Data and moderation

- Migration 029 creates 12 categories and 26 curated topics, preferences, onboarding and post links. The legacy post fields remain readable. A trigger keeps public, non-community post links synchronized.
- Migration 030 adds single-hop aliases, canonicalizes new posts, removes duplicate canonical keys within a post and records moderator merges. Only a custom name can point to a curated target. A conflicting mute wins over follow.
- Merges rewrite post topic arrays and preferences in one transaction. The audit records the actor, keys, counts and time. It does not store a reversible copy of each preference. Back up affected rows before enabling merges. The write locks on posts and preferences have a 2 s acquisition timeout and a 10 s statement timeout. Load-test representative sizes on staging.
- Rollback before the first merge can use the previous client/server with additive tables retained. After a bad merge, pause merges and restore affected arrays and preferences from a verified backup, remove the wrong alias and reconcile post links in one maintenance transaction. Test recovery on staging before rollout.

## HTTP contract

The gateway forwards `/api/feed/` to Feed. All operations below require a session. The authenticated account supplies the viewer ID. A successful topic request returns HTTP 200. Invalid inputs return 400, unauthenticated requests require reauthentication and ordinary storage errors return 500. Retry a read after transient failure. Retry a write with the same arguments only while the account and intent remain unchanged.

| Method and path | Input | Result |
| --- | --- | --- |
| GET /api/feed/topics | Optional q, category (up to 64 bytes), limit 1–100 (default 10), offset 0–1000000, paged=1, suggest=1, exact=1 | Topic array or {items, hasMore, nextOffset} when paged. Exact requires q and resolves aliases. |
| PUT /api/feed/topics/preference | Query key and preference=follow or mute | {key, preference}. Replaces the previous state. Invisible or unknown custom key returns 404. |
| DELETE /api/feed/topics/preference | Query key | Clears the viewer's state and returns {key, preference: ""}. Repeating the request is safe. |
| GET /api/feed/topics/onboarding | None | {completed, choices}. Each choice carries key, name, category, preference. Completed accounts get no choices. |
| PUT /api/feed/topics/onboarding | JSON {"keys":["du lịch"]}, up to 12 curated keys, 8192 bytes maximum | {completed: true}. An empty array skips. Existing follows and mutes survive. Invalid lists roll back. |
| PUT /api/feed/topics/merge | JSON {"source":"custom name","target":"du lịch"}, 2048 bytes maximum | {key} identifies the target. Feed moderators only (403). Incompatible target or alias returns 409. Operational failure returns 503. Repeating a pair adds no audit row. |

A topic has key, name, postCount, authorCount, recentCount (7 days), curated and optional category, description and preference. Counts exclude private, community and blocked content. General discovery requires two distinct visible authors for a custom topic. Exact lookup and suggestions require one. Curated entries can have zero posts. Search also matches alias names.

## Feed and clients

- POST /api/posts accepts at most five topic names of up to 80 Unicode code points. Topic posts are public. Multi-topic fields coexist with the legacy first topic. Explicit public lookup uses GET /api/posts?scope=public&topic=... and follows aliases.
- Following includes own posts, friends and public posts matching followed topics. A mute removes other authors' posts in the default and following streams. Explicit searches, saved posts, topic pages and profile queries keep their own access checks.
- GET /api/posts returns chronological candidates. For the default feed the server adds recommendationScore and recommendationOrder. Scoring uses follow (30), likes (up to 20), recency (up to 15), social relationship (15), low-like public topic post (10) and another accessible public saved post with the same topic (6). Prefer another author when possible within each page.
- Fetch the next page using before equal to the smallest raw ID, never the last visually ranked card. Sort For You by descending recommendationOrder, falling back to score on older servers. New writes above the cursor do not shift later pages. A refresh can change rank. This is page-local ranking without a persisted whole-session snapshot.
- Web and Flutter use /discover?tab=topics&topic=... and the canonical metadata response. Flutter handles authenticated routes delivered to the app. OS association, cold launch while logged out and device keyboard behavior still need device checks.
- Preference writes invalidate old feed responses. Skipping onboarding adds no preference. The Web suggestion list sits above the input and closes on Escape or focus leaving the picker. Flutter shows a horizontal row and supports keyboard submission.

## Verification on 2026-12-15

From the repository root, run `node scripts/test-topic-postgres.mjs` with PostgreSQL binaries and Go on PATH. It starts a disposable local cluster, tests backfill, repeated migration, access filtering, follow/mute, onboarding, merges and ranking, then stops and removes the cluster. Feed, database and gateway Go tests passed.

Web build, lint, five language catalogs, architecture checks and 61 targeted tests passed. The smart-composer browser test verifies one submit and no movement while suggestions are open. The responsive test covers 260, 284, 320, 390 and 1586 px and a short viewport. A broader run had two failures. Ambient interpretation passed on retry. The Marketplace offline checkout test still failed.

From mobile, run `flutter test --no-pub test/topic_phase1_test.dart`. Five focused tests passed. The same ten failures in the older Feed and detail suites reproduced on the branch HEAD snapshot. Review obsolete selectors, demo preference timers and animated layout assertions before release. Mobile policy checks passed. Device smoke, production-sized query plans, recovery rehearsal and CI remain open. No production migration or deployment was performed.
