# SOCCO-229 Go characterization comparison

## Scope

- Baseline: origin/main `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`.
- Candidate: refactor/solid `d8e320826ed0369a6acca854f179d37e73104465`.
- Command on each revision: `go test -json -count=1 -p 1 ./...` from `backend/`.
- Both commands exited 0. Integration environment variables were unset. Integration skips remain unverified.
- Compared terminal results by package and full test name, including subtests. Main reported 512 results and solid reported 560.

## Differences

92 test identities differ. No shared test identity changed result. A missing identity can indicate a rename or changed test coverage. Test names alone do not establish behavior equivalence.

Each row needs review against the source and intended behavior. No difference has been approved as intentional. Record approval or a fix task before closing SOCCO-229.

| Package and test | Main | Solid | Review |
| --- | --- | --- | --- |
| `chatnet/cmd/auth::TestLegacyRefreshUpgradesExistingSessionAfterMigration` | absent | skip | Pending |
| `chatnet/cmd/call::TestInterpretationKeepsMidSentencePause` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationLanguageDecision` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationLanguageMatchParity` | absent | pass | Pending |
| `chatnet/cmd/call::TestInterpretationLiveAccuracy` | skip | absent | Pending |
| `chatnet/cmd/call::TestInterpretationLiveSamples` | skip | absent | Pending |
| `chatnet/cmd/call::TestInterpretationMeetingBackground` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationPreservesSpeakerVoices` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationQuotaFallsBackOnce` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationRouteReplies` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationShortReplies` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationSteadyBackground` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterpretationTextDoesNotWaitForAudio` | pass | absent | Pending |
| `chatnet/cmd/call::TestInterruptedSpeakerClosesOnlyConfirmedTurn` | pass | absent | Pending |
| `chatnet/cmd/chat::TestClippedPreviewTextParity` | absent | pass | Pending |
| `chatnet/cmd/chat::TestFriendPresenceListCharacterizationIntegration` | absent | skip | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/after` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/before` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/equal` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/missing_schedule` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/note` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/poll` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/reminder_with_long_title` | absent | pass | Pending |
| `chatnet/cmd/chat::TestGroupActivityReminderBoundary/reminder_with_options` | absent | pass | Pending |
| `chatnet/cmd/chat::TestPresenceTestLoopbackAddress` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/exact_body_limit` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/invalid_timestamp` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/over_body_limit` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/trailing_JSON` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/trailing_whitespace` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/truncated_input` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/unknown_field` | absent | pass | Pending |
| `chatnet/cmd/chat::TestScheduledJSONRequestBoundary/valid` | absent | pass | Pending |
| `chatnet/cmd/chat::TestSignChatAttachmentsClearsUnpersistedURLs` | absent | pass | Pending |
| `chatnet/cmd/feed::TestAlbumRequiresSession` | pass | absent | Pending |
| `chatnet/cmd/feed::TestCommentPageFinalize` | absent | pass | Pending |
| `chatnet/cmd/feed::TestCommentPageFinalize/empty` | absent | pass | Pending |
| `chatnet/cmd/feed::TestCommentPageFinalize/engagement` | absent | pass | Pending |
| `chatnet/cmd/feed::TestCommentPageFinalize/exact_limit` | absent | pass | Pending |
| `chatnet/cmd/feed::TestCommentPageFinalize/reply` | absent | pass | Pending |
| `chatnet/cmd/feed::TestCommentPageFinalize/root_with_timestamp_tie` | absent | pass | Pending |
| `chatnet/cmd/feed::TestCommentPageFinalize/short` | absent | pass | Pending |
| `chatnet/cmd/feed::TestJourneyVisited` | skip | absent | Pending |
| `chatnet/cmd/feed::TestStoryReferenceIDParserParity` | absent | pass | Pending |
| `chatnet/cmd/feed::TestTaggedUsernamesPrefixParity` | absent | pass | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverPersistence` | skip | absent | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverValidation` | pass | absent | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverValidation/clear` | pass | absent | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverValidation/conflicting_fields` | pass | absent | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverValidation/legacy_client_preserves` | pass | absent | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverValidation/preset` | pass | absent | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverValidation/unknown` | pass | absent | Pending |
| `chatnet/cmd/feed::TestTravelTripCoverValidation/unverified_upload` | pass | absent | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/blank_text` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/malformed_JSON` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/missing_configuration` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/oversize` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/provider_failure` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/success` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/target_invalid` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/target_required` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateCharacterizationHTTP/unauthenticated` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslateMembershipCacheIntegration` | absent | skip | Pending |
| `chatnet/cmd/translate::TestTranslationUseCaseOrdering` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslationUseCaseOrdering/Redis_hit_backfills_thread_even_if_storage_fails` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslationUseCaseOrdering/cache_miss_uses_stored_source_and_persists_translated_data` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslationUseCaseOrdering/membership_precedes_all_cache_reads` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslationUseCaseOrdering/provider_failure_changes_no_caches` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslationUseCaseOrdering/thread_cache_survives_missing_provider_config` | absent | pass | Pending |
| `chatnet/cmd/translate::TestTranslationUseCaseOrdering/unconfigured_provider_precedes_Redis_lookup` | absent | pass | Pending |
| `chatnet/cmd/translate::TestUIBundleHTTPCharacterization` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/body_above_limit` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/body_at_limit` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/empty_input` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/incomplete_document` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/one_document` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/second_document` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/trailing_whitespace` | absent | pass | Pending |
| `chatnet/internal/httpx::TestDecodeStrictJSON/unknown_field` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/audio` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/feed_excludes_audio` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/feed_video` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/generic_defaults_to_video` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/profile_excludes_video` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/story_video` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/unspecified_defaults_to_video` | absent | pass | Pending |
| `chatnet/internal/mediax::TestClassifyWebMPrecedenceAndLimits/video` | absent | pass | Pending |

## Remaining coverage

Compare behavior with shared characterization cases across the affected services. Review renamed or removed tests and rerun integration tests with isolated services. Web, Flutter and Desktop comparisons remain open.
