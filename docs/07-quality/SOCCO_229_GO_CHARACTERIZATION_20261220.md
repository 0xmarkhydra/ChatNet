# SOCCO-229 characterization comparison

- Baseline: origin/main `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`.
- Candidate: refactor/solid `5deb2efe61101904b64c6aa1c6dea490b0d8512c`.
- Go: `go test -json -count=1 -p 1 ./...` from backend. Both exit 0. Main 512 results, solid 595, including subtests. Integration services were not configured.
- Web: `node node_modules/vitest/vitest.mjs run --reporter=json --outputFile=<file> --maxWorkers=2 --no-cache`. Main 1,631 passed and 1 failed. Solid 1,746 passed and 0 failed.
- Desktop: `node --test --test-reporter=tap test/*.test.cjs`. Both exit 0. Main 83 passed, 1 skipped. Solid 86 passed, 1 skipped.
- Flutter: offline package resolution succeeded, but plugin setup requires Windows symlink support. The main test run stalled with pending timers and was interrupted. Candidate run is in progress.

## Test identity differences

Results are compared by package and test name for Go, file and test name for Web, and test name for Desktop. Differences can indicate renames or changed coverage. Matching test names do not prove equivalent behavior. All rows need source review and approval or a fix task.

| Area | Test | Main | Solid | Review |
| --- | --- | --- | --- | --- |
| Go | `chatnet/cmd/auth::TestLegacyRefreshUpgradesExistingSessionAfterMigration` | absent | skip | Pending |
| Go | `chatnet/cmd/auth::TestOTPHashesAcceptRetiredPepperUntilDeadline` | absent | pass | Pending |
| Go | `chatnet/cmd/auth::TestOTPPepperRotationFollowsJWTWhenPepperIsUnset` | absent | pass | Pending |
| Go | `chatnet/cmd/auth::TestRoutesProtectSessionEndpoints` | absent | pass | Pending |
| Go | `chatnet/cmd/auth::TestRoutesRegisterPublicEndpoints` | absent | pass | Pending |
| Go | `chatnet/cmd/call::TestInterpretationLanguageMatchParity` | absent | pass | Pending |
| Go | `chatnet/cmd/call::TestRoutesRequireSession` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestClippedPreviewTextParity` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestFriendPresenceListCharacterizationIntegration` | absent | skip | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/after` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/before` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/equal` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/missing_schedule` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/note` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/poll` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/reminder_with_long_title` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestGroupActivityReminderBoundary/reminder_with_options` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestPresenceTestLoopbackAddress` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestRoutesRequireSession` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/exact_body_limit` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/invalid_timestamp` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/over_body_limit` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/trailing_JSON` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/trailing_whitespace` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/truncated_input` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/unknown_field` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/valid` | absent | pass | Pending |
| Go | `chatnet/cmd/chat::TestSignChatAttachmentsClearsUnpersistedURLs` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestCommentPageFinalize` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestCommentPageFinalize/empty` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestCommentPageFinalize/engagement` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestCommentPageFinalize/exact_limit` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestCommentPageFinalize/reply` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestCommentPageFinalize/root_with_timestamp_tie` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestCommentPageFinalize/short` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestRoutesRequireSession` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestStoryReferenceIDParserParity` | absent | pass | Pending |
| Go | `chatnet/cmd/feed::TestTaggedUsernamesPrefixParity` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/blank_text` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/malformed_JSON` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/missing_configuration` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/oversize` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/provider_failure` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/success` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/target_invalid` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/target_required` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/unauthenticated` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslateMembershipCacheIntegration` | absent | skip | Pending |
| Go | `chatnet/cmd/translate::TestTranslationUseCaseOrdering` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslationUseCaseOrdering/Redis_hit_backfills_thread_even_if_storage_fails` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslationUseCaseOrdering/cache_miss_uses_stored_source_and_persists_translated_data` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslationUseCaseOrdering/membership_precedes_all_cache_reads` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslationUseCaseOrdering/provider_failure_changes_no_caches` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslationUseCaseOrdering/thread_cache_survives_missing_provider_config` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestTranslationUseCaseOrdering/unconfigured_provider_precedes_Redis_lookup` | absent | pass | Pending |
| Go | `chatnet/cmd/translate::TestUIBundleHTTPCharacterization` | absent | pass | Pending |
| Go | `chatnet/internal/authx::TestInstallJWTRotationRejectsCurrentSecretAsPrevious` | absent | pass | Pending |
| Go | `chatnet/internal/authx::TestLoadSecretRotationRequiresDeadline` | absent | pass | Pending |
| Go | `chatnet/internal/authx::TestParseAcceptsRetiredSecretOnlyDuringHandover` | absent | pass | Pending |
| Go | `chatnet/internal/authx::TestParseNeverAcceptsExpiredTokenThroughRetiredSecret` | absent | pass | Pending |
| Go | `chatnet/internal/authx::TestSecretRotationStopsAtDeadline` | absent | pass | Pending |
| Go | `chatnet/internal/authx::TestVerificationSecretsListsCurrentFirst` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/body_above_limit` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/body_at_limit` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/empty_input` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/incomplete_document` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/one_document` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/second_document` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/trailing_whitespace` | absent | pass | Pending |
| Go | `chatnet/internal/httpx::TestDecodeStrictJSON/unknown_field` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/audio` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/feed_excludes_audio` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/feed_video` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/generic_defaults_to_video` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/profile_excludes_video` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/story_video` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/unspecified_defaults_to_video` | absent | pass | Pending |
| Go | `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/video` | absent | pass | Pending |
| Web | `src/app/hooks/useAppRealtime.reconnect.test.tsx :: Phase 1 shared SSE wire fixtures (observed Web behavior) 'consecutive'` | absent | passed | Pending |
| Web | `src/app/hooks/useAppRealtime.reconnect.test.tsx :: Phase 1 shared SSE wire fixtures (observed Web behavior) 'disconnect'` | absent | passed | Pending |
| Web | `src/app/hooks/useAppRealtime.reconnect.test.tsx :: Phase 1 shared SSE wire fixtures (observed Web behavior) 'eof'` | absent | passed | Pending |
| Web | `src/app/hooks/useAppRealtime.reconnect.test.tsx :: Phase 1 shared SSE wire fixtures (observed Web behavior) 'heartbeat'` | absent | passed | Pending |
| Web | `src/app/hooks/useAppRealtime.reconnect.test.tsx :: Phase 1 shared SSE wire fixtures (observed Web behavior) 'malformed'` | absent | passed | Pending |
| Web | `src/app/hooks/useAppRealtime.reconnect.test.tsx :: Phase 1 shared SSE wire fixtures (observed Web behavior) 'named-revoke'` | absent | passed | Pending |
| Web | `src/app/hooks/useAppRealtime.reconnect.test.tsx :: Phase 1 shared SSE wire fixtures (observed Web behavior) 'update'` | absent | passed | Pending |
| Web | `src/features/auth/components/AuthScreen.audit-auth.test.tsx :: auth screen edge cases keeps invalid fields accessible and localized without submitting` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID adopts the same upgrade when another tab saves it first` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID does not activate legacy recovery for {"refreshToken":"bad"}` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID does not activate legacy recovery for {"token":"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJ1aWQiOjcsInN1YiI6IjciLCJ1c2VybmFtZSI6ImZpeHR1cmUiLCJkaXNwbGF5TmFtZSI6IkZpeHR1cmUiLCJpYXQiOjE3OTc3NjcwMTEsImV4cCI6MTc5Nzg1MzQxMSwic2lkIjoiIn0.sssssssssssssssssssssssssssssssssssssssssss"}` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID does not activate legacy recovery for {"token":"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJ1aWQiOjcsInN1YiI6IjciLCJ1c2VybmFtZSI6ImZpeHR1cmUiLCJkaXNwbGF5TmFtZSI6IkZpeHR1cmUiLCJpYXQiOjE3OTc3NjcwMTEsImV4cCI6MTc5Nzg1MzQxMSwic2lkIjoiOWU3YzRmZDItMWY3YS00N2VkLWExM2MtMzA2MjY4YTRmYzFlIn0.sssssssssssssssssssssssssssssssssssssssssss"}` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID does not activate legacy recovery for {"token":"eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJ1aWQiOjgsInN1YiI6IjgiLCJ1c2VybmFtZSI6ImZpeHR1cmUiLCJkaXNwbGF5TmFtZSI6IkZpeHR1cmUiLCJpYXQiOjE3OTc3NjcwMTEsImV4cCI6MTc5Nzg1MzQxMX0.sssssssssssssssssssssssssssssssssssssssssss"}` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID does not activate legacy recovery for {"token":"malformed.jwt"}` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID does not activate legacy recovery for {}` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID does not renew a second time if the upgraded request returns 401` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID gets one same-user reissue before mutation preflight and preserves app identity` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID ignores a late migration result after A to B to a distinct A (200)` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID ignores a late migration result after A to B to a distinct A (401)` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID ignores a late status denial after the upgraded session is replaced` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID keeps the desktop bridge and current session-status path unchanged` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID rejects server responses with different user without saving or sending the mutation` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID rejects server responses with invalid bound sid without saving or sending the mutation` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID rejects server responses with mismatched access user claim without saving or sending the mutation` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID rejects server responses with missing bound sid without saving or sending the mutation` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID rejects server responses with unexpected refresh credential without saving or sending the mutation` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID retains only non-terminal failure state (401)` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID retains only non-terminal failure state (503)` | absent | passed | Pending |
| Web | `src/features/auth/lib/session.legacy.test.ts :: locally saved Web sessions from before access tokens carried a session ID retains only non-terminal failure state (offline)` | absent | passed | Pending |
| Web | `src/features/calls/components/AmbientInterpretation.test.tsx :: queues one speculative translation at the interim debounce boundary` | absent | passed | Pending |
| Web | `src/features/calls/components/AmbientInterpretation.test.tsx :: starts only on explicit action, ignores partial speech, translates final speech and stops` | passed | absent | Renamed and expanded with debounce tests; source reviewed |
| Web | `src/features/calls/components/AmbientInterpretation.test.tsx :: starts only on explicit action, waits before previewing partial speech, translates final speech and stops` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection keeps the fallback for saved language invalid when no exact supported variant exists` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection keeps the fallback for saved language null when no exact supported variant exists` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection keeps the fallback for saved language tl when no exact supported variant exists` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection keeps the fallback for saved language zh-Hant when no exact supported variant exists` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection preserves a new manual choice made while the catalog is pending` | passed | absent | Renamed and expanded with saved-variant coverage; source reviewed |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection preserves a new manual choice over a saved variant while the catalog is pending` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection restores supported saved language PT-pt as pt-PT` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection restores supported saved language ZH-hAnt as zh-Hant` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection uses a supported exact latest variant when the initial option is unavailable` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection uses the exact supported initial setting when it has not changed` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection uses the latest setting over an unsupported initial selection with no saved preference` | absent | passed | Pending |
| Web | `src/features/calls/hooks/useCallLanguages.test.tsx :: call language async selection uses the latest setting when both the stale default and the latest setting are supported` | absent | passed | Pending |
| Web | `src/features/calls/utils/call-history.test.ts :: call history dates formats all rows and detail with one formatter per render and keeps the same date output` | absent | passed | Pending |
| Web | `src/features/calls/utils/call-history.test.ts :: call history durations floors fractional seconds in an answered, ended call` | absent | passed | Pending |
| Web | `src/features/calls/utils/call-history.test.ts :: call history durations shows zero for an end before start duration` | absent | passed | Pending |
| Web | `src/features/calls/utils/call-history.test.ts :: call history durations shows zero for an invalid timestamp duration` | absent | passed | Pending |
| Web | `src/features/calls/utils/call-history.test.ts :: call history durations shows zero for an missing end duration` | absent | passed | Pending |
| Web | `src/features/calls/utils/call-history.test.ts :: call history durations shows zero for an unanswered duration` | absent | passed | Pending |
| Web | `src/features/calls/utils/call-history.test.ts :: call history durations uses the newest row even when unanswered, and returns zero for an empty history` | absent | passed | Pending |
| Web | `src/features/chat/utils/groupActivityTimeline.test.ts :: group activity timeline projection matches the previous lexical predicates for 'different ISO offsets' messages` | absent | passed | Pending |
| Web | `src/features/chat/utils/groupActivityTimeline.test.ts :: group activity timeline projection matches the previous lexical predicates for 'empty' messages` | absent | passed | Pending |
| Web | `src/features/chat/utils/groupActivityTimeline.test.ts :: group activity timeline projection matches the previous lexical predicates for 'monotonic with ties' messages` | absent | passed | Pending |
| Web | `src/features/chat/utils/groupActivityTimeline.test.ts :: group activity timeline projection matches the previous lexical predicates for 'nonmonotonic' messages` | absent | passed | Pending |
| Web | `src/features/chat/utils/groupActivityTimeline.test.ts :: group activity timeline projection renders and opens accessible markers without changing their message order` | absent | passed | Pending |
| Web | `src/features/chat/utils/messageGrouping.test.ts :: bulk message grouping preserves both projections for ties, local day changes, offsets, invalid times and cut points` | absent | passed | Pending |
| Web | `src/features/contacts/utils/contactConversationRows.test.ts :: contact conversation rows excludes known friends by id or username but retains incomplete and duplicate rows in order` | absent | passed | Pending |
| Web | `src/features/contacts/utils/contactConversationRows.test.ts :: contact conversation rows keeps only matching groups in input order, folding Vietnamese case without stripping accents` | absent | passed | Pending |
| Web | `src/features/discover/components/Marketplace.test.tsx :: Marketplace read fallback queues checkout in localStorage and explicitly resumes the same key after account switching` | absent | passed | Pending |
| Web | `src/features/discover/components/Marketplace.test.tsx :: Marketplace read fallback queues checkout in sessionStorage and explicitly resumes the same key after account switching` | absent | passed | Pending |
| Web | `src/features/discover/components/Marketplace.test.tsx :: Marketplace read fallback queues checkout offline without sending and explicitly resumes same key after account-scoped remount` | failed | absent | Replaced with local/session storage cases; source reviewed. Main failure reproduced in isolation |
| Web | `src/features/discover/components/NearbyMap.test.tsx :: NearbyMap failure fallback offers the list when map initialization fails without revealing the engine exception` | absent | passed | Pending |
| Web | `src/features/discover/components/NearbyMapReady.test.tsx :: NearbyMap interactive controls disables inert controls until MapLibre loads and disables them after a map error` | absent | passed | Pending |
| Web | `src/features/discover/components/NearbyMapReady.test.tsx :: NearbyMap interactive controls offers list fallback and recovery when MapLibre construction throws` | absent | passed | Pending |
| Web | `src/features/discover/components/NearbyMapReady.test.tsx :: NearbyMap interactive controls recreates the map on coordinate changes and ignores old map events` | absent | passed | Pending |
| Web | `src/features/discover/components/NearbyMapReady.test.tsx :: NearbyMap interactive controls retries after a map error, restores controls, and ignores callbacks from the disposed map` | absent | passed | Pending |
| Web | `src/features/discover/components/NearbyMapReady.test.tsx :: NearbyMap marker selection announces the selected marker and updates its selected state` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedDiscussion.test.tsx :: ignores a late image upload after discarding and reopening the reply composer` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedDiscussion.test.tsx :: localizes rejected image replies in en without uploading them` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedDiscussion.test.tsx :: localizes rejected image replies in ja without uploading them` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedDiscussion.test.tsx :: localizes rejected image replies in ko without uploading them` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedDiscussion.test.tsx :: localizes rejected image replies in vi without uploading them` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedDiscussion.test.tsx :: localizes rejected image replies in zh without uploading them` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedText.characterization.test.tsx :: FeedText translation characterization aborts stale requests on key changes and unmount; cancels queued retries` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedText.characterization.test.tsx :: FeedText translation characterization does not translate blank text or an empty target and keeps expand behavior` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedText.characterization.test.tsx :: FeedText translation characterization isolates cached translations by token, target, API and source text` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedText.characterization.test.tsx :: FeedText translation characterization retains the 200-entry FIFO cache bound and evicts the oldest key` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedText.characterization.test.tsx :: FeedText translation characterization retries after 2s and 4s only, then retains original and displays the error` | absent | passed | Pending |
| Web | `src/features/feed/components/FeedText.characterization.test.tsx :: FeedText translation characterization waits until visible, posts the authenticated contract and toggles original text` | absent | passed | Pending |
| Web | `src/features/feed/components/PostMapPicker.test.tsx :: debounces address queries and selects valid Photon coordinates by keyboard` | absent | passed | Pending |
| Web | `src/features/feed/components/PostMapPicker.test.tsx :: does not retain an old marker after selecting a new point` | absent | passed | Pending |
| Web | `src/features/feed/components/PostMapPicker.test.tsx :: initializes from an existing pin and cleans up the map and marker on unmount` | absent | passed | Pending |
| Web | `src/features/feed/components/PostMapPicker.test.tsx :: resolves only the final dropped pin and keeps the selected coordinates` | absent | passed | Pending |
| Web | `src/features/feed/components/PostMapPicker.test.tsx :: selects the coordinates and name returned by Google Places` | absent | passed | Pending |
| Web | `src/features/feed/hooks/usePostSearch.test.tsx :: post search pagination lifecycle aborts an old page request when the account changes` | absent | passed | Pending |
| Web | `src/features/feed/hooks/usePostSearch.test.tsx :: post search pagination lifecycle keeps the page cursor when a user deletes the last result` | absent | passed | Pending |
| Web | `src/features/feed/hooks/usePostSearch.test.tsx :: post search pagination lifecycle keeps the page cursor when a user unsaves every result and revisits the cached search` | absent | passed | Pending |
| Web | `src/features/feed/utils/postDetailNavigation.test.ts :: post detail route planning does not carry non-feed filters or give a legacy modal its own return entry` | absent | passed | Pending |
| Web | `src/features/feed/utils/postDetailNavigation.test.ts :: post detail route planning falls back locally, removes share only for a permalink and ignores an unrelated route` | absent | passed | Pending |
| Web | `src/features/feed/utils/postDetailNavigation.test.ts :: post detail route planning goes back only for a pushed detail with a valid local return entry` | absent | passed | Pending |
| Web | `src/features/feed/utils/postDetailNavigation.test.ts :: post detail route planning keeps unrelated feed query values and the exact return location` | absent | passed | Pending |
| Web | `src/features/feed/utils/storyGroups.test.ts :: groupStories does not mutate input order and keeps equal-time stories in their original order` | absent | passed | Pending |
| Web | `src/features/feed/utils/storyGroups.test.ts :: groupStories uses the newest story as the preview` | absent | passed | Pending |
| Web | `src/features/feed/utils/storyGroups.test.ts :: groupStories uses the newest story as the preview and the display name` | passed | absent | Split into preview and ordering cases; source reviewed |
| Web | `src/features/notifications/components/NotificationsPage.test.tsx :: notification filter keyboard navigation gives the selected filter the tab stop and applies the same filters with keys and clicks` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle does not show a rejection notice after account changes` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle does not show a rejection notice after route changes` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle does not show a rejection notice after unmount changes` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle falls back to the platform install instructions after a rejected prompt` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle lets a new visit request instructions while an old visit has a pending prompt` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle preserves a newer event when an earlier event finishes accepted` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle prompts in the click, consumes a dismissed event and ignores a rapid second click` | absent | passed | Pending |
| Web | `src/features/notifications/hooks/usePushSettings.test.tsx :: PWA install prompt lifecycle suppresses instructions on a separate click while a native prompt is pending` | absent | passed | Pending |
| Web | `src/features/notifications/utils/notification-items.test.ts :: unread count source projection counts unread statuses without accessing display fields` | absent | passed | Pending |
| Web | `src/features/notifications/utils/notification-items.test.ts :: unread count source projection matches visible unread rows for duplicate IDs, equal dates, and unknown activity` | absent | passed | Pending |
| Web | `src/shared/i18n/locale.test.tsx :: translator formatter reuse allocates lazily and reuses formatters only inside the translator` | absent | passed | Pending |
| Web | `src/shared/i18n/locale.test.tsx :: translator formatter reuse preserves fallback copy and refreshes numeric locale for a saved auto locale` | absent | passed | Pending |
| Web | `src/shared/i18n/locale.test.tsx :: translator formatter reuse preserves localized numeric copy and plural variants for en` | absent | passed | Pending |
| Web | `src/shared/i18n/locale.test.tsx :: translator formatter reuse preserves localized numeric copy and plural variants for ja` | absent | passed | Pending |
| Web | `src/shared/i18n/locale.test.tsx :: translator formatter reuse preserves localized numeric copy and plural variants for ko` | absent | passed | Pending |
| Web | `src/shared/i18n/locale.test.tsx :: translator formatter reuse preserves localized numeric copy and plural variants for vi` | absent | passed | Pending |
| Web | `src/shared/i18n/locale.test.tsx :: translator formatter reuse preserves localized numeric copy and plural variants for zh` | absent | passed | Pending |
| Web | `src/shared/lib/utils.test.ts :: cn with design tokens keeps a font-size token next to a text colour` | absent | passed | Pending |
| Web | `src/shared/lib/utils.test.ts :: cn with design tokens knows every font-size token declared in tailwind.css` | absent | passed | Pending |
| Web | `src/shared/lib/utils.test.ts :: cn with design tokens lets a later font-size token win` | absent | passed | Pending |
| Web | `src/shared/ui/MediaViewer.test.tsx :: recovers fullscreen image only after its source changes` | absent | passed | Pending |
| Web | `src/shared/ui/MediaViewer.test.tsx :: recovers fullscreen video only after its source changes` | absent | passed | Pending |
| Web | `src/shared/ui/ReactionParticipantsDialog.test.tsx :: keeps focus in the dialog during next page` | absent | passed | Pending |
| Web | `src/shared/ui/ReactionParticipantsDialog.test.tsx :: keeps focus in the dialog during next page with focus elsewhere in the dialog` | absent | passed | Pending |
| Web | `src/shared/ui/ReactionParticipantsDialog.test.tsx :: keeps focus in the dialog during retry` | absent | passed | Pending |
| Web | `src/shared/ui/search-field.test.tsx :: SearchField does not move focus from a neighboring field when clear is clicked programmatically` | absent | passed | Pending |
| Web | `src/shared/ui/search-field.test.tsx :: SearchField returns focus to the search input after using the focused clear button` | absent | passed | Pending |
| Web | `src/shared/ui/search-field.test.tsx :: SearchField shows the clear button only with text, and clearing empties the input` | passed | absent | Expanded with focus behavior; source reviewed |
| Desktop | `display metrics reframe the maximized window once and skip a destroyed window` | absent | ok | Pending |
| Desktop | `quit unregisters each display lifecycle listener` | absent | ok | Pending |
| Desktop | `window bounds use one primary display snapshot per enumeration and refresh on hotplug` | absent | ok | Pending |

## Remaining work

Review changed or missing cases against source behavior. Run Flutter on a host with symlink support. Verify integration cases with isolated services. Record decisions or fix tasks for each difference before closing the issue.
