# SOCCO-229 characterization comparison

- Baseline: origin/main `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`.
- Candidate: refactor/solid `5deb2efe61101904b64c6aa1c6dea490b0d8512c`.
- Go: `go test -json -count=1 -p 1 ./...` from backend. Both exit 0. Main 512 results, solid 595, including subtests. Integration services were not configured.
- Web: `node node_modules/vitest/vitest.mjs run --reporter=json --outputFile=<file> --maxWorkers=2 --no-cache`. Main 1,631 passed and 1 failed. Solid 1,746 passed and 0 failed.
- Desktop: `node --test --test-reporter=tap test/*.test.cjs`. Both exit 0. Main 83 passed, 1 skipped. Solid 86 passed, 1 skipped.
- Flutter: offline package resolution succeeded, but plugin setup requires Windows symlink support. Solid passed 776 visible tests. Main ran 57 files with 76 errors and 2 failures. The parity file stalled with pending timers. A filtered run produced 21 errors and 5 passes; two cases were excluded. Main did not pass.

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

## Flutter test identity differences

The main run combines 57 files and the filtered parity run. Two parity cases remain unmeasured. Solid ran the full suite. Errors can include framework and fixture failures; they do not establish product behavior changes.

| Test | Main | Solid | Review |
| --- | --- | --- | --- |
| `test/auth_otp_figcraft_test.dart :: FigCraft OTP keeps masking, digits-only input and verification` | unmeasured | success | Added test file; no baseline case |
| `test/auth_otp_figcraft_test.dart :: expired OTP stays blocked on a narrow viewport; resend clears` | unmeasured | success | Added test file; no baseline case |
| `test/auth_screen_parity_test.dart :: auth artwork is bundled under its actual JPEG format` | unmeasured | success | Pending |
| `test/auth_screen_parity_test.dart :: closed language menu does not lay out unselected scripts` | unmeasured | success | Pending |
| `test/call_detail_localization_integration_test.dart :: Call detail uses locale while blocked call stays disabled` | unmeasured | success | Added test file; no baseline case |
| `test/call_history_figcraft_test.dart :: CL-07 call detail labels follow en without dialing` | unmeasured | success | Added test file; no baseline case |
| `test/call_history_figcraft_test.dart :: CL-07 call detail labels follow ja without dialing` | unmeasured | success | Added test file; no baseline case |
| `test/call_history_figcraft_test.dart :: CL-07 call detail labels follow ko without dialing` | unmeasured | success | Added test file; no baseline case |
| `test/call_history_figcraft_test.dart :: CL-07 call detail labels follow zh without dialing` | unmeasured | success | Added test file; no baseline case |
| `test/call_history_figcraft_test.dart :: CL-07 fits narrow rows and preserves missed filter and call block` | unmeasured | success | Added test file; no baseline case |
| `test/call_history_figcraft_test.dart :: CL-07 matches call row dimensions and opens existing details` | unmeasured | success | Added test file; no baseline case |
| `test/call_translation_settings_figcraft_test.dart :: CL-08 localizes consent and save controls: en` | unmeasured | success | Added test file; no baseline case |
| `test/call_translation_settings_figcraft_test.dart :: CL-08 localizes consent and save controls: ja` | unmeasured | success | Added test file; no baseline case |
| `test/call_translation_settings_figcraft_test.dart :: CL-08 localizes consent and save controls: ko` | unmeasured | success | Added test file; no baseline case |
| `test/call_translation_settings_figcraft_test.dart :: CL-08 localizes consent and save controls: zh` | unmeasured | success | Added test file; no baseline case |
| `test/call_translation_settings_figcraft_test.dart :: CL-08 saves exact local options without starting translation` | unmeasured | success | Added test file; no baseline case |
| `test/call_translation_settings_figcraft_test.dart :: CL-08 shows the saved language when the catalog is offline` | unmeasured | success | Added test file; no baseline case |
| `test/chat_audio_attachment_figcraft_test.dart :: CH-06a a real filename is independent of the voice label` | unmeasured | success | Added test file; no baseline case |
| `test/chat_audio_attachment_figcraft_test.dart :: CH-06a an absent voice filename does not add a second label (   )` | unmeasured | success | Added test file; no baseline case |
| `test/chat_audio_attachment_figcraft_test.dart :: CH-06a an absent voice filename does not add a second label (null)` | unmeasured | success | Added test file; no baseline case |
| `test/chat_audio_attachment_figcraft_test.dart :: CH-06a applying the UI does not bypass the audio URL guard (http://fixture.invalid/recording.wav)` | unmeasured | success | Added test file; no baseline case |
| `test/chat_audio_attachment_figcraft_test.dart :: CH-06a applying the UI does not bypass the audio URL guard (https://user@fixture.invalid/recording.wav)` | unmeasured | success | Added test file; no baseline case |
| `test/chat_audio_attachment_figcraft_test.dart :: CH-06a keeps the voice playback control usable at narrow width` | unmeasured | success | Added test file; no baseline case |
| `test/chat_cluster_figcraft_test.dart :: CH-02b: five minutes joins but five minutes and a second splits` | unmeasured | success | Added test file; no baseline case |
| `test/chat_cluster_figcraft_test.dart :: CH-02b: sender and local day boundaries split narrow bubbles` | unmeasured | success | Added test file; no baseline case |
| `test/chat_cluster_figcraft_test.dart :: CH-02c group sender label and avatar follow cluster boundaries at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_cluster_figcraft_test.dart :: CH-02c group sender label and avatar follow cluster boundaries at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_composer_figcraft_test.dart :: CH-02a composer keeps actions and sends at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/chat_composer_figcraft_test.dart :: CH-02a composer keeps actions and sends at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/chat_inbox_paging_test.dart :: inbox merge keeps raw room metadata and cached overlaps` | unmeasured | success | Added test file; no baseline case |
| `test/chat_inbox_paging_test.dart :: inbox paging keeps visible rooms and retries the same offset` | unmeasured | success | Added test file; no baseline case |
| `test/chat_local_state_test.dart :: restores first valid outbox row per client ID without sending` | unmeasured | success | Pending |
| `test/chat_pins_figcraft_test.dart :: CH-02d pin controls follow en` | unmeasured | success | Added test file; no baseline case |
| `test/chat_pins_figcraft_test.dart :: CH-02d pin controls follow ja` | unmeasured | success | Added test file; no baseline case |
| `test/chat_pins_figcraft_test.dart :: CH-02d pin controls follow ko` | unmeasured | success | Added test file; no baseline case |
| `test/chat_pins_figcraft_test.dart :: CH-02d pin controls follow zh` | unmeasured | success | Added test file; no baseline case |
| `test/chat_pins_figcraft_test.dart :: CH-02d pinned panel expands, scrolls, and unpins real messages` | unmeasured | success | Added test file; no baseline case |
| `test/chat_reply_preview_figcraft_test.dart :: CH-02e existing reply preview preserves draft and message ID at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_reply_preview_figcraft_test.dart :: CH-02e existing reply preview preserves draft and message ID at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_rich_parity_test.dart :: composer tabs fit 320px at 1.0x` | unmeasured | success | Pending |
| `test/chat_rich_parity_test.dart :: composer tabs fit 390px at 1.0x` | unmeasured | success | Pending |
| `test/chat_rich_parity_test.dart :: composer tabs fit 390px at 2.0x` | unmeasured | success | Pending |
| `test/chat_rich_parity_test.dart :: composer tabs fit 680px at 1.0x` | unmeasured | success | Pending |
| `test/chat_room_compact_integration_test.dart :: compact chat stays inside its viewport before any wallpaper action` | unmeasured | success | Added test file; no baseline case |
| `test/chat_schedule_figcraft_test.dart :: CH-05f compact schedule retries in the same channel and confirms cancellation` | unmeasured | success | Added test file; no baseline case |
| `test/chat_schedule_figcraft_test.dart :: CH-05f schedule controls and error follow en` | unmeasured | success | Added test file; no baseline case |
| `test/chat_schedule_figcraft_test.dart :: CH-05f schedule controls and error follow ja` | unmeasured | success | Added test file; no baseline case |
| `test/chat_schedule_figcraft_test.dart :: CH-05f schedule controls and error follow ko` | unmeasured | success | Added test file; no baseline case |
| `test/chat_schedule_figcraft_test.dart :: CH-05f schedule controls and error follow zh` | unmeasured | success | Added test file; no baseline case |
| `test/chat_shared_content_figcraft_test.dart :: CH-06c file rows keep long names and open the original URL` | unmeasured | success | Added test file; no baseline case |
| `test/chat_shared_content_figcraft_test.dart :: CH-06c fits three columns on a narrow channel sheet` | unmeasured | success | Added test file; no baseline case |
| `test/chat_shared_content_figcraft_test.dart :: CH-06c formats only positive whole file sizes` | unmeasured | success | Added test file; no baseline case |
| `test/chat_shared_content_figcraft_test.dart :: CH-06c links preserve their exact destination on a narrow screen` | unmeasured | success | Added test file; no baseline case |
| `test/chat_shared_content_figcraft_test.dart :: CH-06c links state stays readable short and narrow (fails=false)` | unmeasured | success | Added test file; no baseline case |
| `test/chat_shared_content_figcraft_test.dart :: CH-06c links state stays readable short and narrow (fails=true)` | unmeasured | success | Added test file; no baseline case |
| `test/chat_shared_content_figcraft_test.dart :: CH-06c opens shared media and keeps the three real tabs` | unmeasured | success | Added test file; no baseline case |
| `test/chat_translation_settings_figcraft_test.dart :: ST-02b existing translation preferences stay reachable at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_translation_settings_figcraft_test.dart :: ST-02b existing translation preferences stay reachable at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_translation_settings_figcraft_test.dart :: ST-02b translation sheet follows app locale: en` | unmeasured | success | Added test file; no baseline case |
| `test/chat_translation_settings_figcraft_test.dart :: ST-02b translation sheet follows app locale: ja` | unmeasured | success | Added test file; no baseline case |
| `test/chat_translation_settings_figcraft_test.dart :: ST-02b translation sheet follows app locale: ko` | unmeasured | success | Added test file; no baseline case |
| `test/chat_translation_settings_figcraft_test.dart :: ST-02b translation sheet follows app locale: zh` | unmeasured | success | Added test file; no baseline case |
| `test/chat_wallpaper_figcraft_test.dart :: ST-02a previews five options and updates only room 2 at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_wallpaper_figcraft_test.dart :: ST-02a previews five options and updates only room 2 at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/chat_wallpaper_figcraft_test.dart :: ST-02a wallpaper labels follow app locale: en` | unmeasured | success | Added test file; no baseline case |
| `test/chat_wallpaper_figcraft_test.dart :: ST-02a wallpaper labels follow app locale: ja` | unmeasured | success | Added test file; no baseline case |
| `test/chat_wallpaper_figcraft_test.dart :: ST-02a wallpaper labels follow app locale: ko` | unmeasured | success | Added test file; no baseline case |
| `test/chat_wallpaper_figcraft_test.dart :: ST-02a wallpaper labels follow app locale: zh` | unmeasured | success | Added test file; no baseline case |
| `test/comment_draft_editor_test.dart :: reopening with ACK blocks new send until explicit sync` | error | success | Pending |
| `test/comment_draft_editor_test.dart :: reply settles only its own draft and preserves root composer` | error | success | Pending |
| `test/composer_hint_contrast_integration_test.dart :: CH-02f compact composer hint has 4.5:1 contrast (dark=false)` | unmeasured | success | Added test file; no baseline case |
| `test/composer_hint_contrast_integration_test.dart :: CH-02f compact composer hint has 4.5:1 contrast (dark=true)` | unmeasured | success | Added test file; no baseline case |
| `test/composer_mention_suggestions_integration_test.dart :: CH-05d replaces the whole edited token and sends the exact text` | unmeasured | success | Added test file; no baseline case |
| `test/composer_mention_suggestions_integration_test.dart :: CH-05d scrolls real mention candidates above a short composer` | unmeasured | success | Added test file; no baseline case |
| `test/composer_mentions_figcraft_test.dart :: CH-05d replaces the whole edited token and sends the exact text` | unmeasured | success | Added test file; no baseline case |
| `test/composer_mentions_figcraft_test.dart :: CH-05d scrolls real mention candidates above a short composer` | unmeasured | success | Added test file; no baseline case |
| `test/composer_pending_attachment_integration_test.dart :: CH-02a discard only the selected attachment and keep the restored draft` | unmeasured | success | Added test file; no baseline case |
| `test/composer_pending_attachments_figcraft_test.dart :: CH-02a discard only the selected attachment and keep the restored draft` | unmeasured | success | Added test file; no baseline case |
| `test/composer_reply_preview_integration_test.dart :: CH-02e existing reply preview preserves draft and message ID at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/composer_reply_preview_integration_test.dart :: CH-02e existing reply preview preserves draft and message ID at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/contact_call_guard_test.dart :: unsupported real calls do not create conversations` | unmeasured | success | Added test file; no baseline case |
| `test/contact_friend_profile_figcraft_test.dart :: CT-03 compact profile preserves blocked call state` | unmeasured | success | Added test file; no baseline case |
| `test/contact_friend_profile_figcraft_test.dart :: CT-03 profile card keeps identity and existing message action` | unmeasured | success | Added test file; no baseline case |
| `test/contacts_repository_search_test.dart :: does not send an empty search` | unmeasured | success | Added test file; no baseline case |
| `test/contacts_repository_search_test.dart :: removes a leading at sign from a handle` | unmeasured | success | Added test file; no baseline case |
| `test/contacts_repository_search_test.dart :: sends an exact email search with reserved characters encoded` | unmeasured | success | Added test file; no baseline case |
| `test/contacts_screen_parity_test.dart :: FigCraft contact rows preserve actions and fit at 390 px` | unmeasured | success | Pending |
| `test/contacts_screen_parity_test.dart :: Live interpretation is no longer a Contacts tab` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: PWA contacts navigation shows incoming invitation badge` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: call history has statistics, search and details` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: contacts subpages omit redundant page headers` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: directory has all six PWA subpages, including AI calls` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: friend discovery has stats and invitation summary` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: friend profile opens a centered PWA dialog` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: friend search shows the original Vietnamese spelling` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: group directory exposes voice and video shortcuts` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: header search stays in the active contact subpage` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: invitation subpage has incoming, sent, QR, and own QR card` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: mobile contacts keeps compact rows and search controls` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: nickname saves to server and favorite filter uses metadata` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: tap friend opens icon-only contact profile, never jumps to chat` | error | success | Pending |
| `test/contacts_screen_parity_test.dart :: tapping a call opens a centered PWA popup` | error | success | Pending |
| `test/data_models_test.dart :: display-only attachment defaults do not make it uploadable` | unmeasured | success | Pending |
| `test/data_models_test.dart :: feed pagination and comment metadata survive DTO round trip` | failure | success | Pending |
| `test/discover_screen_parity_test.dart :: AI-01 compact interpretation shortcut has a usable edge` | unmeasured | success | Pending |
| `test/discover_screen_parity_test.dart :: DC-01 map header exposes the actual destination at 320px` | unmeasured | success | Pending |
| `test/empty_chat_viewport_figcraft_test.dart :: CH-02a empty conversation stays usable after shortening the viewport` | unmeasured | success | Added test file; no baseline case |
| `test/empty_chat_viewport_integration_test.dart :: CH-02a empty conversation stays usable after shortening the viewport` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_error_integration_test.dart :: Community feedback stays safe, retry is explicit and failed join retains group` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_join_status_test.dart :: DC-05 clears a selected topic after its last group is joined` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_join_status_test.dart :: DC-05 directory failure has safe copy and a working retry` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_join_status_test.dart :: DC-05 failed join retains the group until explicit retry` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_join_status_test.dart :: DC-05 retains the last join result at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_join_status_test.dart :: DC-05 retains the last join result at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_join_status_test.dart :: DC-06 an unmatched group search explains the empty list` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_labels_integration_test.dart :: FigCraft community copy and terminal feedback: en` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_labels_integration_test.dart :: FigCraft community copy and terminal feedback: ja` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_labels_integration_test.dart :: FigCraft community copy and terminal feedback: ko` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_labels_integration_test.dart :: FigCraft community copy and terminal feedback: vi` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_labels_integration_test.dart :: FigCraft community copy and terminal feedback: zh` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_paging_retry_test.dart :: DC-06 retries the same topic post anchor without duplication` | unmeasured | success | Added test file; no baseline case |
| `test/explore_community_paging_retry_test.dart :: DC-06 retry keeps the topic page offset and existing topics` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore compact Japanese cancel label fits at 320` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend failure is safe: incoming` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend failure is safe: none` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend failure is safe: outgoing` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend labels match relationship: en` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend labels match relationship: ja` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend labels match relationship: ko` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend labels match relationship: vi` | unmeasured | success | Added test file; no baseline case |
| `test/explore_friend_feedback_integration_test.dart :: Explore friend labels match relationship: zh` | unmeasured | success | Added test file; no baseline case |
| `test/explore_suggestions_retry_integration_test.dart :: Explore distinguishes shared groups and mutual friends: compact=false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_suggestions_retry_integration_test.dart :: Explore distinguishes shared groups and mutual friends: compact=true` | unmeasured | success | Added test file; no baseline case |
| `test/explore_suggestions_retry_integration_test.dart :: Explore suggestion failure needs explicit retry: compact=false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_suggestions_retry_integration_test.dart :: Explore suggestion failure needs explicit retry: compact=true` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community directory localized controls: en` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community directory localized controls: ja` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community directory localized controls: ko` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community directory localized controls: zh` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: en pending=false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: en pending=true` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: ja pending=false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: ja pending=true` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: ko pending=false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: ko pending=true` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: zh pending=false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Community join feedback: zh pending=true` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Joining respects remaining groups in the selected topic: false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Joining respects remaining groups in the selected topic: true` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Last community keeps feedback: pending=false` | unmeasured | success | Added test file; no baseline case |
| `test/explore_topic_integration_test.dart :: Last community keeps feedback: pending=true` | unmeasured | success | Added test file; no baseline case |
| `test/feed_author_figcraft_test.dart :: FD-01b Feed card keeps actual author and detail destinations` | unmeasured | success | Added test file; no baseline case |
| `test/feed_author_figcraft_test.dart :: FD-01b stacked metadata survives large text on narrow width` | unmeasured | success | Added test file; no baseline case |
| `test/feed_create_queue_write_test.dart :: persists only changed failure state: 400 discard` | unmeasured | success | Added test file; no baseline case |
| `test/feed_create_queue_write_test.dart :: persists only changed failure state: 403 review` | unmeasured | success | Added test file; no baseline case |
| `test/feed_create_queue_write_test.dart :: persists only changed failure state: 429 unchanged` | unmeasured | success | Added test file; no baseline case |
| `test/feed_create_queue_write_test.dart :: persists only changed failure state: 429 with backoff` | unmeasured | success | Added test file; no baseline case |
| `test/feed_create_queue_write_test.dart :: persists only changed failure state: 500 unchanged` | unmeasured | success | Added test file; no baseline case |
| `test/feed_create_queue_write_test.dart :: still surfaces failed persistence for a required update` | unmeasured | success | Added test file; no baseline case |
| `test/feed_edit_location_permission_integration_test.dart :: Denied location preserves a nonpublic post and its edit` | unmeasured | success | Added test file; no baseline case |
| `test/feed_location_permission_figcraft_test.dart :: Denied location preserves a nonpublic post and its edit` | unmeasured | success | Added test file; no baseline case |
| `test/feed_location_permission_figcraft_test.dart :: Denied public location keeps draft and consent at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_location_permission_figcraft_test.dart :: Denied public location keeps draft and consent at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_location_permission_figcraft_test.dart :: temporary location error retains best accepted position` | unmeasured | success | Added test file; no baseline case |
| `test/feed_location_permission_integration_test.dart :: Denied public location keeps draft and consent at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_location_permission_integration_test.dart :: Denied public location keeps draft and consent at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_location_permission_integration_test.dart :: temporary location error retains best accepted position` | unmeasured | success | Added test file; no baseline case |
| `test/feed_newsfeed_parity_test.dart :: community header toggles native list and restores newsfeed` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: nearby opens discovery at width 320.0 with large text` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: nearby opens discovery at width 390.0 with large text` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: post detail allows liking and unliking a comment` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: post share can publish a quick repost with original preview` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: quick repost can be undone without deleting original` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: quoted repost keeps the original post visible as a preview` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: share-to-chat sends the canonical post link to selected room` | error | success | Pending |
| `test/feed_newsfeed_parity_test.dart :: story editor chooses text, publishes and opens text viewer` | error | success | Pending |
| `test/feed_post_compose_figcraft_test.dart :: FD-05 composer keeps draft and confirmation at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_compose_figcraft_test.dart :: FD-05 composer keeps draft and confirmation at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_compose_figcraft_test.dart :: FD-05 post confirmation copy is localized in en` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_compose_figcraft_test.dart :: FD-05 post confirmation copy is localized in ja` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_compose_figcraft_test.dart :: FD-05 post confirmation copy is localized in ko` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_compose_figcraft_test.dart :: FD-05 post confirmation copy is localized in vi` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_compose_figcraft_test.dart :: FD-05 post confirmation copy is localized in zh` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_detail_thread_test.dart :: FigCraft thread keeps the reply indented and composer usable` | unmeasured | success | Pending |
| `test/feed_post_detail_thread_test.dart :: quick repost has no separate discussion or like action` | error | success | Pending |
| `test/feed_post_detail_thread_test.dart :: thread shows total comment count and heart reaction` | error | success | Pending |
| `test/feed_post_media_refresh_test.dart :: a refreshed URL recovers an already failed image` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_media_refresh_test.dart :: an invalid rotation does not block a later valid URL` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_media_refresh_test.dart :: an old failure does not survive changing the storage ref` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_media_refresh_test.dart :: rotating a healthy image URL keeps the existing image` | unmeasured | success | Added test file; no baseline case |
| `test/feed_post_reaction_optimistic_test.dart :: post like renders optimistically and rolls back without replay on failure` | error | success | Pending |
| `test/feed_reaction_figcraft_test.dart :: FD-04b six accessible choices retain selection and toggle it` | unmeasured | success | Added test file; no baseline case |
| `test/feed_recovery_sheet_test.dart :: only unsent items can be removed after confirmation` | error | success | Pending |
| `test/feed_report_feedback_integration_test.dart :: FD-12 comment report feedback: 401` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_integration_test.dart :: FD-12 comment report feedback: 404` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_integration_test.dart :: FD-12 comment report feedback: 409` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_integration_test.dart :: FD-12 comment report feedback: 429` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_integration_test.dart :: FD-12 comment report feedback: 503` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_integration_test.dart :: FD-12 post report errors stay readable and retry stays explicit` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_test.dart :: FD-12 comment report feedback: 401` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_test.dart :: FD-12 comment report feedback: 404` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_test.dart :: FD-12 comment report feedback: 429` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_test.dart :: FD-12 comment report feedback: 503` | unmeasured | success | Added test file; no baseline case |
| `test/feed_report_feedback_test.dart :: FD-12 post report errors stay readable and retry stays explicit` | unmeasured | success | Added test file; no baseline case |
| `test/feed_scroll_navigation_figcraft_test.dart :: Feed navigation reopens after touch scroll at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/feed_scroll_navigation_figcraft_test.dart :: Feed navigation reopens after touch scroll at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/feed_scroll_navigation_figcraft_test.dart :: Feed navigation reopens after wheel scroll at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/feed_scroll_navigation_figcraft_test.dart :: Feed navigation reopens after wheel scroll at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_create_sheet_test.dart :: FD-06 choice layout at 320.0 px, scale 1.6` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 choice layout at 390.0 px, scale 1.0` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story choices follow en` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story choices follow ja` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story choices follow ko` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story choices follow zh` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story editor copy follows en` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story editor copy follows ja` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story editor copy follows ko` | unmeasured | success | Pending |
| `test/feed_story_create_sheet_test.dart :: FD-06 story editor copy follows zh` | unmeasured | success | Pending |
| `test/feed_story_figcraft_test.dart :: FD-08 preserves content, dismiss, and reply availability` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: Story expires during reply lookup (success: false)` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: Story expires during reply lookup (success: true)` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: Story navigation only exposes actions for actual neighboring stories` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: Story reaction labels and selected state stay accurate in en` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: Story reaction labels and selected state stay accurate in vi` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: Story reply feedback matches retry availability (expired: false)` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: Story reply feedback matches retry availability (expired: true)` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_figcraft_test.dart :: compact FD-08 leaves six reaction targets and the reply field` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_tray_figcraft_test.dart :: FD-01 compact story tray opens the existing flow at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_story_tray_figcraft_test.dart :: FD-01 compact story tray opens the existing flow at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/feed_threads_and_media_test.dart :: reply opens comment detail and Back restores the previous draft` | error | success | Pending |
| `test/figcraft_review_fixes_test.dart :: SOCCO-186 compact Explore exposes the shared search and filters Nearby` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-186 compact suggestions failure offers Retry` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-186 standalone Explore keeps the map-only header` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-198 new UI keys are bundled for en` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-198 new UI keys are bundled for ja` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-198 new UI keys are bundled for ko` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-198 new UI keys are bundled for vi` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-198 new UI keys are bundled for zh` | unmeasured | success | Added test file; no baseline case |
| `test/figcraft_review_fixes_test.dart :: SOCCO-198 sign-in method copy covers zh, ja and ko` | unmeasured | success | Added test file; no baseline case |
| `test/flutter_pwa_shell_parity_test.dart :: Chat footer reveals on reverse trackpad and edge drag Size(320.0, 568.0)` | error | success | Pending |
| `test/flutter_pwa_shell_parity_test.dart :: Chat footer reveals on reverse trackpad and edge drag Size(375.0, 667.0)` | error | success | Pending |
| `test/flutter_pwa_shell_parity_test.dart :: Chat inbox chrome tracks ONLY scroll on narrow Size(320.0, 568.0)` | error | success | Pending |
| `test/flutter_pwa_shell_parity_test.dart :: Chat inbox chrome tracks ONLY scroll on narrow Size(375.0, 667.0)` | error | success | Pending |
| `test/flutter_pwa_shell_parity_test.dart :: Explore categories stay above an independently scrolling body` | error | success | Pending |
| `test/flutter_pwa_shell_parity_test.dart :: PWA scroll hides both bars and keeps Explore tabs` | error | success | Pending |
| `test/flutter_pwa_shell_parity_test.dart :: all five Flutter tabs inherit identical PWA 52px header` | error | success | Pending |
| `test/group_poll_figcraft_test.dart :: CH-06d a poll with no votes does not manufacture percentages` | unmeasured | success | Added test file; no baseline case |
| `test/group_poll_figcraft_test.dart :: CH-06d uses true shares and keeps single-vote replacement` | unmeasured | success | Added test file; no baseline case |
| `test/group_poll_results_integration_test.dart :: CH-06d a poll with no votes does not manufacture percentages` | unmeasured | success | Added test file; no baseline case |
| `test/group_poll_results_integration_test.dart :: CH-06d invalid counts do not affect the valid result` | unmeasured | success | Added test file; no baseline case |
| `test/group_poll_results_integration_test.dart :: CH-06d uses true shares and keeps single-vote replacement` | unmeasured | success | Added test file; no baseline case |
| `test/inbox_choices_figcraft_test.dart :: CH-01f narrow folder picker uses real choices and one write` | unmeasured | success | Added test file; no baseline case |
| `test/inbox_choices_figcraft_test.dart :: CH-01f timed mute keeps options and preserves group mentions` | unmeasured | success | Added test file; no baseline case |
| `test/inbox_contrast_integration_test.dart :: CH-01l text and unread counts are legible at 320px (dark=false)` | unmeasured | success | Added test file; no baseline case |
| `test/inbox_contrast_integration_test.dart :: CH-01l text and unread counts are legible at 320px (dark=true)` | unmeasured | success | Added test file; no baseline case |
| `test/inbox_contrast_integration_test.dart :: topic header grows for large text on the compact rail` | unmeasured | success | Added test file; no baseline case |
| `test/inbox_visual_parity_test.dart :: CH-01a inbox uses compact rows and keeps unread and topics` | unmeasured | success | Pending |
| `test/inbox_visual_parity_test.dart :: CH-01l text and unread counts are legible at 320px (dark=false)` | unmeasured | success | Pending |
| `test/inbox_visual_parity_test.dart :: CH-01l text and unread counts are legible at 320px (dark=true)` | unmeasured | success | Pending |
| `test/inbox_visual_parity_test.dart :: avatar fallback matches PWA initials and group symbol` | error | success | Pending |
| `test/inbox_visual_parity_test.dart :: personal avatars default to circles; group shape stays unchanged` | error | success | Pending |
| `test/inchat_filter_localization_integration_test.dart :: Search filters use app locale on the integration branch` | unmeasured | success | Added test file; no baseline case |
| `test/inchat_search_figcraft_test.dart :: CH-06b compact dark input preserves search and clear targets` | unmeasured | success | Added test file; no baseline case |
| `test/inchat_search_figcraft_test.dart :: CH-06b search filter labels follow en` | unmeasured | success | Added test file; no baseline case |
| `test/inchat_search_figcraft_test.dart :: CH-06b search filter labels follow ja` | unmeasured | success | Added test file; no baseline case |
| `test/inchat_search_figcraft_test.dart :: CH-06b search filter labels follow ko` | unmeasured | success | Added test file; no baseline case |
| `test/inchat_search_figcraft_test.dart :: CH-06b search filter labels follow zh` | unmeasured | success | Added test file; no baseline case |
| `test/integrated_nav_unread_semantics_test.dart :: Chat exposes the exact unread count (compact: false)` | unmeasured | success | Added test file; no baseline case |
| `test/integrated_nav_unread_semantics_test.dart :: Chat exposes the exact unread count (compact: true)` | unmeasured | success | Added test file; no baseline case |
| `test/interpretation_layout_test.dart :: AI-03 reports idle state and fits talk controls at 180%` | unmeasured | success | Pending |
| `test/interpretation_layout_test.dart :: AI-09 local history delete identifies and removes only one entry` | unmeasured | success | Pending |
| `test/interpretation_layout_test.dart :: AI-10 privacy disclosure is readable and closable at 180%` | unmeasured | success | Pending |
| `test/interpretation_layout_test.dart :: Face-to-face keeps both sides at 320.0` | unmeasured | success | Pending |
| `test/interpretation_layout_test.dart :: Face-to-face keeps both sides at 390.0` | unmeasured | success | Pending |
| `test/interpretation_layout_test.dart :: Large-text interpretation keeps the translation, source and close visible` | unmeasured | success | Pending |
| `test/language_picker_figcraft_test.dart :: AU-02 language rows fit narrow text and keep catalog search` | unmeasured | success | Added test file; no baseline case |
| `test/language_picker_rows_integration_test.dart :: AU-02 language rows fit narrow text and keep catalog search` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: legacy SSE 401 renews once and honors confirmed revoke on new scope` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: legacy refresh rejects changed refresh credential before persisting or retrying` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: legacy refresh rejects invalid scope before persisting or retrying` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: legacy refresh rejects mismatched token account before persisting or retrying` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: legacy refresh rejects missing scope before persisting or retrying` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: legacy refresh rejects other account before persisting or retrying` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: mounted unbound chat holder retires on durable legacy promotion` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: online restore binds legacy credentials before callers use scoped data` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: open offline inbox promotes storage without copying the composer` | unmeasured | success | Added test file; no baseline case |
| `test/legacy_session_upgrade_test.dart :: timed out startup leaves legacy data unbound and ignores the late reply` | unmeasured | success | Added test file; no baseline case |
| `test/map_position_integration_test.dart :: Demo map does not read device position` | unmeasured | success | Added test file; no baseline case |
| `test/map_position_integration_test.dart :: Map keeps a last known marker only when permission is verified: false` | unmeasured | success | Added test file; no baseline case |
| `test/map_position_integration_test.dart :: Map keeps a last known marker only when permission is verified: true` | unmeasured | success | Added test file; no baseline case |
| `test/market_action_errors_integration_test.dart :: MK-01 add failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_action_errors_integration_test.dart :: MK-01 chat failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_action_errors_integration_test.dart :: MK-01 clear failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_action_errors_integration_test.dart :: MK-01 draft failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_action_errors_integration_test.dart :: MK-01 order failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_action_errors_integration_test.dart :: MK-01 publish failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_action_errors_integration_test.dart :: MK-01 quantity failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_contract_integration_test.dart :: MK-01 catalog does not imply nearby filtering` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_contract_integration_test.dart :: MK-01 demo still supports sample categories` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 card only shows sample photos in demo: false` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 card only shows sample photos in demo: true` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 catalog does not imply nearby filtering` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 catalog shows a safe retry error and recovers` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 demo shop still shows the illustrative seller panel` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 demo still supports sample categories` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 real seller only shows supported data and actions` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-01 seller grid also uses the neutral photo state` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-02 manual draft does not imply uploads (demo: false)` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-02 manual draft does not imply uploads (demo: true)` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-02 market retry and stock follow en` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-02 market retry and stock follow ja` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-02 market retry and stock follow ko` | unmeasured | success | Added test file; no baseline case |
| `test/market_catalog_data_test.dart :: MK-02 market retry and stock follow zh` | unmeasured | success | Added test file; no baseline case |
| `test/market_listing_detail_data_test.dart :: MK-01 detail only shows illustrative claims in demo: false` | unmeasured | success | Added test file; no baseline case |
| `test/market_listing_detail_data_test.dart :: MK-01 detail only shows illustrative claims in demo: true` | unmeasured | success | Added test file; no baseline case |
| `test/market_listing_metadata_integration_test.dart :: detail only shows sample listing claims in demo: false` | unmeasured | success | Added test file; no baseline case |
| `test/market_listing_metadata_integration_test.dart :: detail only shows sample listing claims in demo: true` | unmeasured | success | Added test file; no baseline case |
| `test/market_listing_metadata_integration_test.dart :: shop shows only supported real seller metadata: false` | unmeasured | success | Added test file; no baseline case |
| `test/market_listing_metadata_integration_test.dart :: shop shows only supported real seller metadata: true` | unmeasured | success | Added test file; no baseline case |
| `test/market_localization_integration_test.dart :: Market localizes status and does not invent unknown stock` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: catalog card artwork is honest (demo: false)` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: catalog card artwork is honest (demo: true)` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: detail hero is illustrative only in demo: false` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: detail hero is illustrative only in demo: true` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: draft photos are not offered outside demo: false` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: draft photos are not offered outside demo: true` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: transaction image is honest in MarketSection.cart (demo: false)` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: transaction image is honest in MarketSection.cart (demo: true)` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: transaction image is honest in MarketSection.orders (demo: false)` | unmeasured | success | Added test file; no baseline case |
| `test/market_media_contract_integration_test.dart :: transaction image is honest in MarketSection.orders (demo: true)` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 add failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 chat failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 clear failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 draft failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 order failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 publish failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 quantity failure is readable and does not retry` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 transaction art (demo: false, section: MarketSection.cart)` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 transaction art (demo: false, section: MarketSection.orders)` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 transaction art (demo: true, section: MarketSection.cart)` | unmeasured | success | Added test file; no baseline case |
| `test/market_transaction_media_test.dart :: MK-01 transaction art (demo: true, section: MarketSection.orders)` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-02f chat text stays readable in a compact conversation (dark=false)` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-02f chat text stays readable in a compact conversation (dark=true)` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03a incoming message keeps six reactions and allowed actions` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03a message action labels follow en and stay scoped` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03a message action labels follow ja and stay scoped` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03a message action labels follow ko and stay scoped` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03a message action labels follow zh and stay scoped` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03a short viewport keeps own edit and recall scrollable` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03b edit cancels, ignores no-op, and saves only the selected message` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03b recall replaces only the selected bubble in a compact viewport` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03f long-press menu is readable and reachable (dark=false)` | unmeasured | success | Added test file; no baseline case |
| `test/message_actions_figcraft_test.dart :: CH-03f long-press menu is readable and reachable (dark=true)` | unmeasured | success | Added test file; no baseline case |
| `test/message_context_menu_test.dart :: blank layout and preview taps dismiss the context menu` | success | unmeasured | Replaced by action sheet; see message_actions_figcraft_test.dart. UX approval pending |
| `test/message_context_menu_test.dart :: own message uses overlay and exposes edit and recall only in More` | success | unmeasured | Replaced by action sheet; see message_actions_figcraft_test.dart. UX approval pending |
| `test/message_pagination_integration_test.dart :: older history merges by ID and stops: no progress=false` | unmeasured | success | Added test file; no baseline case |
| `test/message_pagination_integration_test.dart :: older history merges by ID and stops: no progress=true` | unmeasured | success | Added test file; no baseline case |
| `test/message_pin_badge_test.dart :: new pin settles and historical pin is static` | error | success | Pending |
| `test/message_reaction_badges_figcraft_test.dart :: CH-04b narrow badges wrap and open the real emoji filter` | unmeasured | success | Added test file; no baseline case |
| `test/message_screen_parity_test.dart :: compact channel rename sends a PATCH only on save: false` | unmeasured | success | Pending |
| `test/message_screen_parity_test.dart :: compact channel rename sends a PATCH only on save: true` | unmeasured | success | Pending |
| `test/message_screen_parity_test.dart :: compact composer keeps draft, Like and Send stable with keyboard open` | error | unmeasured | Renamed and expanded; source reviewed |
| `test/message_screen_parity_test.dart :: compact tools at 320.0 with large text and keyboard` | error | success | Pending |
| `test/message_screen_parity_test.dart :: compact tools at 390.0 with large text and keyboard` | error | success | Pending |
| `test/message_screen_parity_test.dart :: composer expands with keyboard or draft and retains the send slot` | unmeasured | success | Pending |
| `test/message_screen_parity_test.dart :: composer exposes PWA separate file, media and emoji actions` | unmeasured | success | Pending |
| `test/message_screen_parity_test.dart :: conversation chrome shares wallpaper and identity opens settings` | error | success | Pending |
| `test/message_screen_parity_test.dart :: conversation history starts before slow preferences finish` | error | success | Pending |
| `test/message_screen_parity_test.dart :: direct conversation opens information panel, not group menu` | error | success | Pending |
| `test/message_screen_parity_test.dart :: failed outgoing bubble retains text and retries original clientId` | error | success | Pending |
| `test/message_screen_parity_test.dart :: outbox renders optimistic bubbles and reconciles without duplicates` | error | success | Pending |
| `test/message_screen_parity_test.dart :: plus menu opens existing emoji picker` | error | success | Pending |
| `test/message_screen_parity_test.dart :: recent conversation remains visible during history revalidation` | error | success | Pending |
| `test/message_screen_parity_test.dart :: reopening a direct chat reuses the friend snapshot` | error | success | Pending |
| `test/mobile_parity_test.dart :: PWA mobile keeps avatar rail and channel picker on one sliding seam` | error | success | Pending |
| `test/mobile_parity_test.dart :: a new group opens a normal chat until its owner creates a topic` | unmeasured | success | Pending |
| `test/mobile_parity_test.dart :: ambiguous offline send retries with the same client ID without duplicating` | error | success | Pending |
| `test/mobile_parity_test.dart :: chat searches sender text without leaving the conversation` | error | success | Pending |
| `test/mobile_parity_test.dart :: comment author opens visitor, then messages the right user` | error | success | Pending |
| `test/mobile_parity_test.dart :: contacts includes usable call history` | error | success | Pending |
| `test/mobile_parity_test.dart :: drafts stay isolated between direct chats and group channels` | error | success | Pending |
| `test/mobile_parity_test.dart :: expanded inbox badges align at the row center and right edge` | error | success | Pending |
| `test/mobile_parity_test.dart :: feed story opens fullscreen native viewer and returns to feed` | error | success | Pending |
| `test/mobile_parity_test.dart :: friends plus opens incoming friend invitations` | error | success | Pending |
| `test/mobile_parity_test.dart :: group composer ports React mention suggestions to Dart` | error | success | Pending |
| `test/mobile_parity_test.dart :: group inbox lists all topics on one ellipsized line` | unmeasured | success | Pending |
| `test/mobile_parity_test.dart :: loads older history beyond the initial 200 messages` | error | success | Pending |
| `test/mobile_parity_test.dart :: long press can pin and forward a direct message` | error | success | Pending |
| `test/mobile_parity_test.dart :: mobile tabs initialize on first visit and retain their state` | error | success | Pending |
| `test/mobile_parity_test.dart :: new main Feed post details retain actions and comment composer` | error | success | Pending |
| `test/mobile_parity_test.dart :: older groups remain reachable beyond the first PWA page` | error | success | Pending |
| `test/mobile_parity_test.dart :: post author opens visitor only after post detail closes` | error | success | Pending |
| `test/mobile_parity_test.dart :: profile subpage saves bio city and server privacy` | error | success | Pending |
| `test/mobile_parity_test.dart :: realtime ignores unrelated events and does not repeat read acknowledgements in hidden chat` | error | success | Pending |
| `test/mobile_parity_test.dart :: switching groups retracts the previous picker and reveals the next` | error | success | Pending |
| `test/mobile_parity_test.dart :: unread total covers chats outside the first conversation page` | error | success | Pending |
| `test/mobile_parity_test.dart :: visitor timeline can open full native post details` | error | success | Pending |
| `test/mobile_scroll_chrome_test.dart :: Feed override only collapses after crossing 48 logical pixels` | unmeasured | success | Pending |
| `test/mobile_scroll_chrome_test.dart :: Feed wheel intent is still valid when lazy scroll range changes` | unmeasured | success | Pending |
| `test/mobile_subtab_bar_test.dart :: Explore keeps category tabs fixed and isolates overview search` | unmeasured | success | Pending |
| `test/mobile_subtab_bar_test.dart :: compact Contacts tabs stay usable while the list scrolls and swipes` | unmeasured | success | Pending |
| `test/mobile_subtab_bar_test.dart :: contacts tabs stay visible and body swipe changes only the subpage` | error | unmeasured | Renamed and expanded; source reviewed |
| `test/mobile_subtab_bar_test.dart :: explore swipe keeps tabs fixed and clears scoped search` | error | unmeasured | Renamed and expanded; source reviewed |
| `test/mobile_topic_rail_figcraft_test.dart :: CH-01c topic rows preserve real badges and channel targets` | unmeasured | success | Added test file; no baseline case |
| `test/notification_parity_test.dart :: friend invitation can be accepted without stale fake toggles` | error | success | Pending |
| `test/notification_parity_test.dart :: mention marks as read on server and navigates to post detail` | error | success | Pending |
| `test/notification_parity_test.dart :: notification sheet loads real data and opens unread chat` | error | success | Pending |
| `test/pending_message_delivery_test.dart :: failed delivery wraps on narrow bubbles at large text sizes` | unmeasured | success | Added test file; no baseline case |
| `test/pinned_messages_sheet_test.dart :: Pinned panel users see localized count for current channel` | unmeasured | success | Added test file; no baseline case |
| `test/pinned_messages_sheet_test.dart :: pinned panel scrolls to the last pin: 320.0 / 1.8` | unmeasured | success | Added test file; no baseline case |
| `test/pinned_messages_sheet_test.dart :: pinned panel scrolls to the last pin: 390.0 / 1.0` | unmeasured | success | Added test file; no baseline case |
| `test/presentation_step4_test.dart :: bottom navigation indicator moves smoothly without losing tabs` | error | success | Pending |
| `test/presentation_step4_test.dart :: contacts query uses Riverpod search and opens discovery` | error | success | Pending |
| `test/presentation_step4_test.dart :: friends presenter handles A-Z, online, favorites and username search` | failure | success | Pending |
| `test/profile_appearance_figcraft_test.dart :: ST-01 applies and persists the actual appearance at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/profile_appearance_figcraft_test.dart :: ST-01 applies and persists the actual appearance at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/profile_avatar_design_test.dart :: own avatar is the change-image action and has no camera overlay` | error | success | Pending |
| `test/profile_editor_figcraft_integration_test.dart :: PF-02 editor follows the en locale` | unmeasured | success | Added test file; no baseline case |
| `test/profile_editor_figcraft_integration_test.dart :: PF-02 editor follows the ja locale` | unmeasured | success | Added test file; no baseline case |
| `test/profile_editor_figcraft_integration_test.dart :: PF-02 editor follows the ko locale` | unmeasured | success | Added test file; no baseline case |
| `test/profile_editor_figcraft_integration_test.dart :: PF-02 editor follows the zh locale` | unmeasured | success | Added test file; no baseline case |
| `test/profile_editor_figcraft_integration_test.dart :: PF-02 keeps profile edit and save usable at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_editor_figcraft_integration_test.dart :: PF-02 keeps profile edit and save usable at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_editor_figcraft_test.dart :: PF-02 keeps profile edit and save usable at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_editor_figcraft_test.dart :: PF-02 keeps profile edit and save usable at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_masthead_test.dart :: PF-01 owner identity and Edit stay usable at 320.0 px` | unmeasured | success | Pending |
| `test/profile_masthead_test.dart :: PF-01 owner identity and Edit stay usable at 390.0 px` | unmeasured | success | Pending |
| `test/profile_masthead_test.dart :: profile masthead fits 320px and retains actions` | error | success | Pending |
| `test/profile_masthead_test.dart :: profile masthead fits 390px and retains actions` | error | success | Pending |
| `test/profile_qr_dialog_test.dart :: editing a checked profile link requires a fresh check` | unmeasured | success | Added test file; no baseline case |
| `test/profile_qr_figcraft_test.dart :: dark compact layout scrolls with large text without overflow` | unmeasured | success | Added test file; no baseline case |
| `test/profile_qr_figcraft_test.dart :: profile links still validate account and origin` | unmeasured | success | Added test file; no baseline case |
| `test/profile_qr_figcraft_test.dart :: renders the live account QR and copies the unchanged link` | unmeasured | success | Added test file; no baseline case |
| `test/profile_qr_permission_figcraft_test.dart :: QR offers the manual fallback after camera denial in en` | unmeasured | success | Added test file; no baseline case |
| `test/profile_qr_permission_figcraft_test.dart :: QR offers the manual fallback after camera denial in vi` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 ignores saved rows with bad ids (valid: false)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 ignores saved rows with bad ids (valid: true)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 leaves the regular profile timeline on full cards` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 previews the first available image, not a video URL` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 saved item opens real id at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 saved item opens real id at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 saved repost uses an authorized preview (own: false)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_figcraft_test.dart :: FD-10 saved repost uses an authorized preview (own: true)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 ignores saved rows with bad ids (valid: false)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 ignores saved rows with bad ids (valid: true)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 leaves the regular profile timeline on full cards` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 previews the first available image, not a video URL` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 saved item opens real id at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 saved item opens real id at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 saved repost uses an authorized preview (own: false)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_saved_posts_integration_test.dart :: FD-10 saved repost uses an authorized preview (own: true)` | unmeasured | success | Added test file; no baseline case |
| `test/profile_timeline_parity_test.dart :: own profile has PWA sections and preserves account settings` | error | success | Pending |
| `test/qa_preview_asset_test.dart :: QA Preview cover uses the true JPEG asset path` | unmeasured | success | Added test file; no baseline case |
| `test/qa_preview_asset_test.dart :: QA preview fixture media does not require unpackaged demo files` | unmeasured | success | Added test file; no baseline case |
| `test/reaction_participants_sheet_test.dart :: FigCraft chat sheet shows the actual count in a compact dock` | unmeasured | success | Pending |
| `test/reaction_participants_sheet_test.dart :: Reaction sheet copy and retry follow en` | unmeasured | success | Pending |
| `test/reaction_participants_sheet_test.dart :: Reaction sheet copy and retry follow ja` | unmeasured | success | Pending |
| `test/reaction_participants_sheet_test.dart :: Reaction sheet copy and retry follow ko` | unmeasured | success | Pending |
| `test/reaction_participants_sheet_test.dart :: Reaction sheet copy and retry follow zh` | unmeasured | success | Pending |
| `test/realtime_wire_test.dart :: closes the transport when the consumer cancels on connect` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: observes SSE wire case consecutive` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: observes SSE wire case disconnect` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: observes SSE wire case eof` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: observes SSE wire case heartbeat` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: observes SSE wire case malformed` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: observes SSE wire case named-revoke` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: observes SSE wire case update` | unmeasured | success | Added test file; no baseline case |
| `test/realtime_wire_test.dart :: refreshes after a rejected SSE handshake and reconnects with the new token` | unmeasured | success | Added test file; no baseline case |
| `test/scroll_dock_motion_test.dart :: Pen hide collapses before sliding; show slides before detaching` | error | success | Pending |
| `test/security_sessions_device_label_test.dart :: Devices use known labels and preserve revocation at 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/security_sessions_device_label_test.dart :: Devices use known labels and preserve revocation at 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/security_sessions_device_label_test.dart :: Empty session response shows no fake device or revoke action` | unmeasured | success | Added test file; no baseline case |
| `test/security_sessions_device_label_test.dart :: Failed security load hides raw details and retries on demand` | unmeasured | success | Added test file; no baseline case |
| `test/security_sessions_device_label_test.dart :: failed revoke shows safe copy and keeps the device listed` | unmeasured | success | Added test file; no baseline case |
| `test/session_credentials_test.dart :: a delayed old revocation never erases another session` | unmeasured | success | Added test file; no baseline case |
| `test/session_credentials_test.dart :: failed deletion leaves a durable marker without touching drafts` | unmeasured | success | Added test file; no baseline case |
| `test/session_credentials_test.dart :: overwrites the old credential if marker and deletion fail` | unmeasured | success | Added test file; no baseline case |
| `test/session_credentials_test.dart :: writes cannot pass a revocation and errors do not jam the queue` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_api_test.dart :: SSE 401 refreshes once then reconnects with rotated access token` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_api_test.dart :: a refresh response for another scope does not replace current credentials` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_api_test.dart :: confirmed revocation mounts sign-in and one localized notice` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_api_test.dart :: current complete frame fences and quarantines only original session` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_api_test.dart :: delayed frame from previous generation cannot revoke replacement` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_api_test.dart :: late refresh from A1 cannot overwrite A2 after an intervening B` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_api_test.dart :: verified refresh 401 is terminal; service failure is not` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: accepts exact values with optional SSE spacing and JSON whitespace` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: detects the server frame only when its blank delimiter arrives` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: handles chunked UTF-8 and CRLF but never flushes partial EOF` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects bare data after valid data and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects data split across records and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects duplicate data and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects duplicate event and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects empty array and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects event name has extra whitespace and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects extra JSON and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects invalid JSON and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects name split across records and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects no data field and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects nonempty object and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects typed ordinary update and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects unnamed empty object and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects wrong event case and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/session_revocation_frame_test.dart :: rejects wrong event name and resets for the next record` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c does not suggest retry when files are forbidden` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c file card bounds a long name and opens the original` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c file tab loads while media is still pending` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c link cards preserve the original destination` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c localizes the shared content sheet in Japanese` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c reports real file sizes without printing URL query data` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c retries only the failed tab after an explicit tap` | unmeasured | success | Added test file; no baseline case |
| `test/shared_file_metadata_integration_test.dart :: CH-06c shows the empty state when shared messages contain no URL` | unmeasured | success | Added test file; no baseline case |
| `test/shared_media_grid_integration_test.dart :: CH-06c gallery fits the FigCraft grid at 320.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/shared_media_grid_integration_test.dart :: CH-06c gallery fits the FigCraft grid at 390.0 px` | unmeasured | success | Added test file; no baseline case |
| `test/soco_bottom_navigation_figcraft_test.dart :: Chat exposes the exact unread count (compact: false)` | unmeasured | success | Added test file; no baseline case |
| `test/soco_bottom_navigation_figcraft_test.dart :: Chat exposes the exact unread count (compact: true)` | unmeasured | success | Added test file; no baseline case |
| `test/soco_bottom_navigation_figcraft_test.dart :: FigCraft dock labels and targets on 320.0` | unmeasured | success | Added test file; no baseline case |
| `test/soco_bottom_navigation_figcraft_test.dart :: FigCraft dock labels and targets on 390.0` | unmeasured | success | Added test file; no baseline case |
| `test/soco_map_data_mode_test.dart :: DC-01 keeps the last marker only for a temporary read failure` | unmeasured | success | Added test file; no baseline case |
| `test/soco_map_data_mode_test.dart :: DC-01 map data (demo: false, permission: LocationPermission.deniedForever)` | unmeasured | success | Added test file; no baseline case |
| `test/soco_map_data_mode_test.dart :: DC-01 map data (demo: false, permission: LocationPermission.whileInUse)` | unmeasured | success | Added test file; no baseline case |
| `test/soco_map_data_mode_test.dart :: DC-01 map data (demo: true, permission: LocationPermission.deniedForever)` | unmeasured | success | Added test file; no baseline case |
| `test/story_card_stack_test.dart :: drag displays adjacent card without rebuilding current content` | error | unmeasured | Renamed and expanded; source reviewed |
| `test/story_card_stack_test.dart :: drag keeps the current card mounted (reduced motion: false)` | unmeasured | success | Pending |
| `test/story_card_stack_test.dart :: drag keeps the current card mounted (reduced motion: true)` | unmeasured | success | Pending |
| `test/story_navigation_accessibility_integration_test.dart :: last story exposes a localized finish action in English` | unmeasured | success | Added test file; no baseline case |
| `test/story_navigation_accessibility_integration_test.dart :: screen-reader story zones match pointer actions at both ends` | unmeasured | success | Added test file; no baseline case |
| `test/story_reaction_accessibility_integration_test.dart :: Story reaction labels and selected state stay accurate in en` | unmeasured | success | Added test file; no baseline case |
| `test/story_reaction_accessibility_integration_test.dart :: Story reaction labels and selected state stay accurate in vi` | unmeasured | success | Added test file; no baseline case |
| `test/story_reply_expiry_integration_test.dart :: Story reply lookup expiry: expires=false succeeds=false` | unmeasured | success | Added test file; no baseline case |
| `test/story_reply_expiry_integration_test.dart :: Story reply lookup expiry: expires=true succeeds=false` | unmeasured | success | Added test file; no baseline case |
| `test/story_reply_expiry_integration_test.dart :: Story reply lookup expiry: expires=true succeeds=true` | unmeasured | success | Added test file; no baseline case |
| `test/story_reply_reference_test.dart :: FigCraft Story reply is readable in a narrow chat at large text` | unmeasured | success | Pending |
| `test/story_reply_reference_test.dart :: story reply keeps its timeline space while loading: 1.0` | unmeasured | success | Pending |
| `test/story_reply_reference_test.dart :: story reply keeps its timeline space while loading: 1.8` | unmeasured | success | Pending |
| `test/ui_bundle_loader_test.dart :: preserves exact wire batches with escaped text and Unicode` | unmeasured | success | Pending |
| `test/video_viewer_test.dart :: FD-02 preview opens the corresponding Feed video` | unmeasured | success | Pending |
| `test/video_viewer_test.dart :: FD-02 quick repost keeps only its existing viewer actions` | unmeasured | success | Pending |
| `test/video_viewer_test.dart :: FD-02 video actions keep true counts and viewer callbacks` | unmeasured | success | Pending |
| `test/voice_recorder_controls_test.dart :: preview, attach and retry are distinct explicit actions` | unmeasured | success | Added test file; no baseline case |
| `test/voice_recorder_controls_test.dart :: voice recorder copy and consent use en` | unmeasured | success | Added test file; no baseline case |
| `test/voice_recorder_controls_test.dart :: voice recorder copy and consent use ja` | unmeasured | success | Added test file; no baseline case |
| `test/voice_recorder_controls_test.dart :: voice recorder copy and consent use ko` | unmeasured | success | Added test file; no baseline case |
| `test/voice_recorder_controls_test.dart :: voice recorder copy and consent use vi` | unmeasured | success | Added test file; no baseline case |
| `test/voice_recorder_controls_test.dart :: voice recorder copy and consent use zh` | unmeasured | success | Added test file; no baseline case |
| `test/widget_test.dart :: contact message opens matching conversation` | error | success | Pending |
| `test/widget_test.dart :: demo opens responsive Sovo shell` | error | success | Pending |
| `test/widget_test.dart :: desktop keeps web appbar and bottom navigation` | error | success | Pending |
| `test/widget_test.dart :: message long press supports copy` | error | success | Pending |
| `test/widget_test.dart :: mobile chat exposes translation and shared content actions` | error | success | Pending |
| `test/widget_test.dart :: mobile header search opens and closes across primary tabs` | error | success | Pending |
| `test/widget_test.dart :: mobile inbox offers conversation filters` | error | success | Pending |
| `test/widget_test.dart :: nearby places has offline demo results` | error | success | Pending |
| `test/widget_test.dart :: tablet notification button opens preferences and activity` | error | success | Pending |
| `test/widget_test.dart :: video call opens complete demo surface` | error | success | Pending |
| `test/widget_test.dart :: web parity controls stay visible across primary tabs` | error | success | Pending |
