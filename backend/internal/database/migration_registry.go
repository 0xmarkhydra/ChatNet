package database

import (
	"crypto/sha256"
	"encoding/hex"
	"strings"
)

// MigrationEntry identifies one ordered occurrence of an existing embedded SQL file.
// Checksums describe the file, not whether it has been applied to any database.
type MigrationEntry struct {
	Lane    string `json:"lane"`
	Ordinal int    `json:"ordinal"`
	Path    string `json:"path"`
	SHA256  string `json:"sha256"`
}

type migrationSource struct{ path, sql string }

// The historical execution order is intentionally not sorted by filename.
// The wiring test reconciles both lists against the existing startup runners.
var sharedMigrationRegistry = []migrationSource{
	{"schema.sql", schemaSQL},
	{"migrations/001_conversation_categories.sql", conversationCategoriesSQL},
	{"migrations/002_default_conversation_categories.sql", defaultConversationCategoriesSQL},
	{"migrations/003_profile_notes.sql", profileNotesSQL},
	{"migrations/004_group_governance.sql", groupGovernanceSQL},
	{"migrations/005_community_channels.sql", communityChannelsSQL},
	{"migrations/004_single_message_reaction.sql", singleMessageReactionSQL},
	{"migrations/005_post_reactions.sql", postReactionsSQL},
	{"migrations/005_chat_pins.sql", chatPinsSQL},
	{"migrations/006_group_activities.sql", groupActivitiesSQL},
	{"migrations/007_group_activity_pins.sql", groupActivityPinsSQL},
	{"migrations/008_group_channel_reads.sql", groupChannelReadsSQL},
	{"migrations/009_group_avatars.sql", groupAvatarsSQL},
	{"migrations/010_channel_profile_notifications.sql", channelProfileNotificationsSQL},
	{"migrations/011_call_revocations.sql", callRevocationsSQL},
	{"migrations/012_call_cleanup_jobs.sql", callCleanupJobsSQL},
	{"migrations/011_e2ee_devices.sql", e2eeDevicesSQL},
	{"migrations/012_e2ee_key_packages.sql", e2eeKeyPackagesSQL},
	{"migrations/013_e2ee_mls_relay.sql", e2eeMLSRelaySQL},
	{"migrations/014_e2ee_keypackage_attestation.sql", e2eeKeyPackageAttestationSQL},
	{"migrations/015_e2ee_pilot_consents.sql", e2eePilotConsentsSQL},
	{"migrations/016_text_stories.sql", textStoriesSQL},
	{"migrations/017_feed_reposts.sql", feedRepostsSQL},
	{"migrations/018_comment_likes.sql", commentLikesSQL},
	{"migrations/020_story_actions.sql", storyActionsSQL},
	{"migrations/021_story_reactions.sql", storyReactionsSQL},
	{"migrations/022_story_views.sql", storyViewsSQL},
	{"migrations/023_chat_timed_mute.sql", chatTimedMuteSQL},
	{"migrations/024_comment_attachments.sql", commentAttachmentsSQL},
	{"migrations/025_activity_notifications.sql", activityNotificationsSQL},
	{"migrations/026_story_music.sql", storyMusicSQL},
	{"migrations/027_feed_create_receipts.sql", feedCreateReceiptsSQL},
	{"migrations/028_travel_passport.sql", travelPassportSQL},
	{"migrations/029_topic_domain.sql", topicDomainSQL},
	{"migrations/030_topic_aliases.sql", topicAliasesSQL},
	{"migrations/031_places.sql", placesSQL},
	{"migrations/032_travel_collections.sql", travelCollectionsSQL},
	{"migrations/033_travel_journal.sql", travelJournalSQL},
	{"migrations/034_travel_private.sql", travelPrivateSQL},
	{"migrations/035_community_reports.sql", communityReportsSQL},
	{"migrations/036_travel_memories.sql", travelMemoriesSQL},
	{"migrations/037_journal_photos.sql", journalPhotosSQL},
	{"migrations/038_travel_trip_covers.sql", travelTripCoversSQL},
	{"migrations/039_trip_places.sql", tripPlacesSQL},
	{"migrations/040_chat_lock.sql", chatLockSQL},
	{"migrations/041_saved_places.sql", savedPlacesSQL},
	{"migrations/042_social_events.sql", socialEventsSQL},
	{"migrations/043_post_thread_parts.sql", postThreadPartsSQL},
	{"migrations/044_travel_pinned_badge.sql", travelPinnedBadgeSQL},
	{"migrations/045_notification_preferences.sql", notificationPreferencesSQL},
	{"migrations/046_group_permissions.sql", groupPermissionsSQL},
	{"migrations/047_two_factor.sql", twoFactorSQL},
	{"migrations/048_password_changed_at.sql", passwordChangedAtSQL},
	{"migrations/049_group_nicknames.sql", groupNicknamesSQL},
	{"migrations/050_group_mention_all.sql", groupMentionAllSQL},
	{"migrations/051_group_reminders.sql", groupRemindersSQL},
	{"migrations/052_group_polls.sql", groupPollsSQL},
	{"migrations/053_conversation_archives.sql", conversationArchivesSQL},
	{"migrations/054_direct_message_privacy.sql", directMessagePrivacySQL},
	{"migrations/055_user_follows.sql", userFollowsSQL},
	{"migrations/056_saved_collections.sql", savedCollectionsSQL},
	{"migrations/057_saved_messages.sql", savedMessagesSQL},
	{"migrations/058_message_reports.sql", messageReportsSQL},
	{"migrations/059_silent_messages.sql", silentMessagesSQL},
	{"migrations/061_structured_messages.sql", structuredMessagesSQL},
	{"migrations/063_call_callback_reminders.sql", callbackRemindersSQL},
	{"migrations/065_call_translation_settings.sql", callTranslationSettingsSQL},
	{"migrations/066_travel_expenses.sql", travelExpensesSQL},
	{"migrations/067_travel_settlements.sql", travelSettlementsSQL},
	{"migrations/068_travel_documents.sql", travelDocumentsSQL},
	{"migrations/069_travel_packing.sql", travelPackingSQL},
	{"migrations/070_travel_stage_versioning.sql", travelStageVersioningSQL},
	{"migrations/071_trusted_contacts.sql", trustedContactsSQL},
	{"migrations/072_safety_alerts.sql", safetyAlertsSQL},
	{"migrations/073_trusted_live_locations.sql", trustedLiveLocationsSQL},
	{"migrations/076_post_insights.sql", postInsightsSQL},
	{"migrations/077_story_hidden_viewers.sql", storyHiddenViewersSQL},
	{"migrations/078_market_order_lifecycle.sql", marketOrderLifecycleSQL},
	{"migrations/079_account_data_exports.sql", accountDataExportsSQL},
	{"migrations/080_account_deletion.sql", accountDeletionSQL},
	{"migrations/081_split_saved_places.sql", splitSavedPlacesSQL},
	{"migrations/082_travel_collection_visibility.sql", travelCollectionVisibilitySQL},
	{"migrations/083_market_product_details.sql", marketProductDetailsSQL},
	{"migrations/084_market_storefront.sql", marketStorefrontSQL},
	{"migrations/085_place_reviews.sql", placeReviewsSQL},
	{"migrations/086_private_group_channels.sql", privateGroupChannelsSQL},
	{"migrations/087_group_reports.sql", groupReportsSQL},
	{"migrations/088_conversation_translation.sql", conversationTranslationSQL},
	{"migrations/089_moderation_appeals.sql", moderationAppealsSQL},
	{"migrations/090_translation_history.sql", translationHistorySQL},
	{"migrations/091_travel_stage_details.sql", travelStageDetailsSQL},
	{"migrations/092_travel_journal_trip.sql", travelJournalTripSQL},
	{"migrations/093_travel_notifications.sql", travelNotificationsSQL},
	{"migrations/094_market_order_notifications.sql", marketOrderNotificationsSQL},
	{"migrations/095_social_event_details.sql", socialEventDetailsSQL},
	{"migrations/096_social_event_notifications.sql", socialEventNotificationsSQL},
	{"migrations/097_market_product_reports.sql", marketProductReportsSQL},
	{"migrations/098_account_security_history.sql", accountSecurityHistorySQL},
	{"migrations/099_notification_indexes.sql", notificationIndexesSQL},
	{"migrations/100_friend_request_read.sql", friendRequestReadSQL},
	{"migrations/102_private_events.sql", privateEventsSQL},
	{"migrations/103_sticker_catalog.sql", stickerCatalogSQL},
	{"migrations/104_sticker_packs_and_suggest.sql", stickerPacksSuggestSQL},
	{"migrations/105_cat_meme_pack.sql", catMemePackSQL},
	{"migrations/106_passport_customization.sql", passportCustomizationSQL},
	{"migrations/107_passport_photos.sql", passportPhotosSQL},
	{"migrations/060_expiring_messages.sql", expiringMessagesSQL},
	{"migrations/050_travel_social.sql", travelSocialSQL},
	{"migrations/101_travel_community.sql", travelCommunitySQL},
	{"migrations/108_entity_versions.sql", entityVersionsSQL},
	{"migrations/109_realtime_outbox.sql", realtimeOutboxSQL},
	{"migrations/110_contact_entity_pages.sql", contactEntityPagesSQL},
	{"migrations/111_contact_sync.sql", contactSyncSQL},
	{"migrations/112_contact_sync_batch.sql", contactSyncBatchSQL},
}

var scheduledMigrationRegistry = []migrationSource{
	{"migrations/019_scheduled_messages.sql", scheduledMessagesSQL},
	{"migrations/059_silent_messages.sql", silentMessagesSQL},
	{"migrations/060_expiring_messages.sql", expiringMessagesSQL},
}

// MigrationManifest returns a fresh, ordered manifest without opening a DB.
// Normalize CRLF from Windows checkouts to the repository LF representation.
func MigrationManifest() []MigrationEntry {
	result := make([]MigrationEntry, 0, len(sharedMigrationRegistry)+len(scheduledMigrationRegistry))
	for _, lane := range []struct {
		name  string
		steps []migrationSource
	}{{"shared", sharedMigrationRegistry}, {"scheduled", scheduledMigrationRegistry}} {
		for i, step := range lane.steps {
			digest := sha256.Sum256([]byte(strings.ReplaceAll(step.sql, "\r\n", "\n")))
			result = append(result, MigrationEntry{
				Lane: lane.name, Ordinal: i + 1, Path: step.path, SHA256: hex.EncodeToString(digest[:]),
			})
		}
	}
	return result
}
