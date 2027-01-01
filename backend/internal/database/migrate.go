package database

import (
	"context"
	_ "embed"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed schema.sql
var schemaSQL string

//go:embed migrations/001_conversation_categories.sql
var conversationCategoriesSQL string

//go:embed migrations/002_default_conversation_categories.sql
var defaultConversationCategoriesSQL string

//go:embed migrations/003_profile_notes.sql
var profileNotesSQL string

//go:embed migrations/004_group_governance.sql
var groupGovernanceSQL string

//go:embed migrations/005_community_channels.sql
var communityChannelsSQL string

//go:embed migrations/004_single_message_reaction.sql
var singleMessageReactionSQL string

//go:embed migrations/005_post_reactions.sql
var postReactionsSQL string

//go:embed migrations/006_group_activities.sql
var groupActivitiesSQL string

//go:embed migrations/007_group_activity_pins.sql
var groupActivityPinsSQL string

//go:embed migrations/011_call_revocations.sql
var callRevocationsSQL string

//go:embed migrations/012_call_cleanup_jobs.sql
var callCleanupJobsSQL string

//go:embed migrations/005_chat_pins.sql
var chatPinsSQL string

//go:embed migrations/008_group_channel_reads.sql
var groupChannelReadsSQL string

//go:embed migrations/009_group_avatars.sql
var groupAvatarsSQL string

//go:embed migrations/010_channel_profile_notifications.sql
var channelProfileNotificationsSQL string

//go:embed migrations/011_e2ee_devices.sql
var e2eeDevicesSQL string

//go:embed migrations/012_e2ee_key_packages.sql
var e2eeKeyPackagesSQL string

//go:embed migrations/013_e2ee_mls_relay.sql
var e2eeMLSRelaySQL string

//go:embed migrations/014_e2ee_keypackage_attestation.sql
var e2eeKeyPackageAttestationSQL string

//go:embed migrations/015_e2ee_pilot_consents.sql
var e2eePilotConsentsSQL string

//go:embed migrations/016_text_stories.sql
var textStoriesSQL string

//go:embed migrations/017_feed_reposts.sql
var feedRepostsSQL string

//go:embed migrations/018_comment_likes.sql
var commentLikesSQL string

//go:embed migrations/020_story_actions.sql
var storyActionsSQL string

//go:embed migrations/021_story_reactions.sql
var storyReactionsSQL string

//go:embed migrations/022_story_views.sql
var storyViewsSQL string

//go:embed migrations/023_chat_timed_mute.sql
var chatTimedMuteSQL string

//go:embed migrations/024_comment_attachments.sql
var commentAttachmentsSQL string

//go:embed migrations/025_activity_notifications.sql
var activityNotificationsSQL string

//go:embed migrations/026_story_music.sql
var storyMusicSQL string

//go:embed migrations/027_feed_create_receipts.sql
var feedCreateReceiptsSQL string

//go:embed migrations/028_travel_passport.sql
var travelPassportSQL string

//go:embed migrations/031_places.sql
var placesSQL string

//go:embed migrations/032_travel_collections.sql
var travelCollectionsSQL string

//go:embed migrations/033_travel_journal.sql
var travelJournalSQL string

//go:embed migrations/034_travel_private.sql
var travelPrivateSQL string

//go:embed migrations/036_travel_memories.sql
var travelMemoriesSQL string

//go:embed migrations/037_journal_photos.sql
var journalPhotosSQL string

//go:embed migrations/038_travel_trip_covers.sql
var travelTripCoversSQL string

//go:embed migrations/039_trip_places.sql
var tripPlacesSQL string

//go:embed migrations/101_travel_community.sql
var travelCommunitySQL string

//go:embed migrations/050_travel_social.sql
var travelSocialSQL string

//go:embed migrations/030_topic_aliases.sql
var topicAliasesSQL string

//go:embed migrations/029_topic_domain.sql
var topicDomainSQL string

//go:embed migrations/035_community_reports.sql
var communityReportsSQL string

//go:embed migrations/040_chat_lock.sql
var chatLockSQL string

//go:embed migrations/041_saved_places.sql
var savedPlacesSQL string

//go:embed migrations/042_social_events.sql
var socialEventsSQL string

//go:embed migrations/043_post_thread_parts.sql
var postThreadPartsSQL string

//go:embed migrations/044_travel_pinned_badge.sql
var travelPinnedBadgeSQL string

//go:embed migrations/045_notification_preferences.sql
var notificationPreferencesSQL string

//go:embed migrations/046_group_permissions.sql
var groupPermissionsSQL string

//go:embed migrations/047_two_factor.sql
var twoFactorSQL string

//go:embed migrations/048_password_changed_at.sql
var passwordChangedAtSQL string

//go:embed migrations/049_group_nicknames.sql
var groupNicknamesSQL string

//go:embed migrations/050_group_mention_all.sql
var groupMentionAllSQL string

//go:embed migrations/051_group_reminders.sql
var groupRemindersSQL string

//go:embed migrations/052_group_polls.sql
var groupPollsSQL string

//go:embed migrations/053_conversation_archives.sql
var conversationArchivesSQL string

//go:embed migrations/054_direct_message_privacy.sql
var directMessagePrivacySQL string

//go:embed migrations/055_user_follows.sql
var userFollowsSQL string

//go:embed migrations/056_saved_collections.sql
var savedCollectionsSQL string

//go:embed migrations/057_saved_messages.sql
var savedMessagesSQL string

//go:embed migrations/058_message_reports.sql
var messageReportsSQL string

//go:embed migrations/059_silent_messages.sql
var silentMessagesSQL string

//go:embed migrations/060_expiring_messages.sql
var expiringMessagesSQL string

//go:embed migrations/061_structured_messages.sql
var structuredMessagesSQL string

//go:embed migrations/063_call_callback_reminders.sql
var callbackRemindersSQL string

//go:embed migrations/065_call_translation_settings.sql
var callTranslationSettingsSQL string

//go:embed migrations/066_travel_expenses.sql
var travelExpensesSQL string

//go:embed migrations/067_travel_settlements.sql
var travelSettlementsSQL string

//go:embed migrations/068_travel_documents.sql
var travelDocumentsSQL string

//go:embed migrations/069_travel_packing.sql
var travelPackingSQL string

//go:embed migrations/070_travel_stage_versioning.sql
var travelStageVersioningSQL string

//go:embed migrations/071_trusted_contacts.sql
var trustedContactsSQL string

//go:embed migrations/072_safety_alerts.sql
var safetyAlertsSQL string

//go:embed migrations/073_trusted_live_locations.sql
var trustedLiveLocationsSQL string

//go:embed migrations/076_post_insights.sql
var postInsightsSQL string

//go:embed migrations/077_story_hidden_viewers.sql
var storyHiddenViewersSQL string

//go:embed migrations/078_market_order_lifecycle.sql
var marketOrderLifecycleSQL string

//go:embed migrations/079_account_data_exports.sql
var accountDataExportsSQL string

//go:embed migrations/080_account_deletion.sql
var accountDeletionSQL string

//go:embed migrations/081_split_saved_places.sql
var splitSavedPlacesSQL string

//go:embed migrations/082_travel_collection_visibility.sql
var travelCollectionVisibilitySQL string

//go:embed migrations/083_market_product_details.sql
var marketProductDetailsSQL string

//go:embed migrations/084_market_storefront.sql
var marketStorefrontSQL string

//go:embed migrations/085_place_reviews.sql
var placeReviewsSQL string

//go:embed migrations/086_private_group_channels.sql
var privateGroupChannelsSQL string

//go:embed migrations/087_group_reports.sql
var groupReportsSQL string

//go:embed migrations/088_conversation_translation.sql
var conversationTranslationSQL string

//go:embed migrations/089_moderation_appeals.sql
var moderationAppealsSQL string

//go:embed migrations/090_translation_history.sql
var translationHistorySQL string

//go:embed migrations/091_travel_stage_details.sql
var travelStageDetailsSQL string

//go:embed migrations/092_travel_journal_trip.sql
var travelJournalTripSQL string

//go:embed migrations/093_travel_notifications.sql
var travelNotificationsSQL string

//go:embed migrations/094_market_order_notifications.sql
var marketOrderNotificationsSQL string

//go:embed migrations/095_social_event_details.sql
var socialEventDetailsSQL string

//go:embed migrations/096_social_event_notifications.sql
var socialEventNotificationsSQL string

//go:embed migrations/097_market_product_reports.sql
var marketProductReportsSQL string

//go:embed migrations/098_account_security_history.sql
var accountSecurityHistorySQL string

//go:embed migrations/100_friend_request_read.sql
var friendRequestReadSQL string

//go:embed migrations/102_private_events.sql
var privateEventsSQL string

//go:embed migrations/103_sticker_catalog.sql
var stickerCatalogSQL string

//go:embed migrations/104_sticker_packs_and_suggest.sql
var stickerPacksSuggestSQL string

//go:embed migrations/105_cat_meme_pack.sql
var catMemePackSQL string

//go:embed migrations/106_passport_customization.sql
var passportCustomizationSQL string

//go:embed migrations/107_passport_photos.sql
var passportPhotosSQL string

//go:embed migrations/108_entity_versions.sql
var entityVersionsSQL string

//go:embed migrations/109_realtime_outbox.sql
var realtimeOutboxSQL string

//go:embed migrations/110_contact_entity_pages.sql
var contactEntityPagesSQL string

//go:embed migrations/111_contact_sync.sql
var contactSyncSQL string

//go:embed migrations/112_contact_sync_batch.sql
var contactSyncBatchSQL string

//go:embed migrations/099_notification_indexes.sql
var notificationIndexesSQL string

// Below deadlock_timeout (1s by default), so the migration usually gives way
// before PostgreSQL cancels a live request.
const migrationLockTimeoutSQL = "SET LOCAL lock_timeout = '300ms'"

const migrationAttempts = 100

// retryMigration reruns a whole migration transaction that lost a lock race
// against a server that is still handling requests.
func retryMigration(ctx context.Context, run func() error) error {
	delay := 100 * time.Millisecond
	for attempt := 1; ; attempt++ {
		err := run()
		var pgErr *pgconn.PgError
		if err == nil || attempt == migrationAttempts || !errors.As(err, &pgErr) || (pgErr.Code != "40P01" && pgErr.Code != "55P03") {
			return err
		}
		select {
		case <-ctx.Done():
			return err
		case <-time.After(delay):
		}
		delay = min(2*delay, 500*time.Millisecond)
	}
}

func Migrate(ctx context.Context, pool *pgxpool.Pool) error {
	if pool == nil {
		return fmt.Errorf("postgres pool is nil")
	}
	return retryMigration(ctx, func() error { return migrate(ctx, pool) })
}

func migrate(ctx context.Context, pool *pgxpool.Pool) error {
	tx, err := pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin migration transaction: %w", err)
	}
	defer tx.Rollback(ctx)
	// Every service starts against the same database. Serialize DDL and seed work
	// so concurrent containers cannot create the same PostgreSQL type/trigger.
	if _, err = tx.Exec(ctx, "SELECT pg_advisory_xact_lock(hashtextextended($1, 0))", "chatnet:schema-migrations"); err != nil {
		return fmt.Errorf("lock migrations: %w", err)
	}
	// Only after the advisory lock: services waiting for each other must not time out.
	if _, err = tx.Exec(ctx, migrationLockTimeoutSQL); err != nil {
		return fmt.Errorf("set migration lock timeout: %w", err)
	}
	if _, err = tx.Exec(ctx, schemaSQL); err != nil {
		return fmt.Errorf("apply schema: %w", err)
	}
	if _, err = tx.Exec(ctx, conversationCategoriesSQL); err != nil {
		return fmt.Errorf("apply conversation categories migration: %w", err)
	}
	if _, err = tx.Exec(ctx, defaultConversationCategoriesSQL); err != nil {
		return fmt.Errorf("apply default conversation categories migration: %w", err)
	}
	if _, err = tx.Exec(ctx, profileNotesSQL); err != nil {
		return fmt.Errorf("apply profile notes migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupGovernanceSQL); err != nil {
		return fmt.Errorf("apply group governance migration: %w", err)
	}
	if _, err = tx.Exec(ctx, communityChannelsSQL); err != nil {
		return fmt.Errorf("apply community channels migration: %w", err)
	}
	if _, err = tx.Exec(ctx, singleMessageReactionSQL); err != nil {
		return fmt.Errorf("apply message reaction migration: %w", err)
	}
	if _, err = tx.Exec(ctx, postReactionsSQL); err != nil {
		return fmt.Errorf("apply post reaction migration: %w", err)
	}
	if _, err = tx.Exec(ctx, chatPinsSQL); err != nil {
		return fmt.Errorf("apply chat pins migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupActivitiesSQL); err != nil {
		return fmt.Errorf("apply group activities migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupActivityPinsSQL); err != nil {
		return fmt.Errorf("apply group activity pins migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupChannelReadsSQL); err != nil {
		return fmt.Errorf("apply group channel reads migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupAvatarsSQL); err != nil {
		return fmt.Errorf("apply group avatars migration: %w", err)
	}
	if _, err = tx.Exec(ctx, channelProfileNotificationsSQL); err != nil {
		return fmt.Errorf("apply channel profile notifications migration: %w", err)
	}
	if _, err = tx.Exec(ctx, callRevocationsSQL); err != nil {
		return fmt.Errorf("apply call revocations migration: %w", err)
	}
	if _, err = tx.Exec(ctx, callCleanupJobsSQL); err != nil {
		return fmt.Errorf("apply call cleanup migration: %w", err)
	}
	if _, err = tx.Exec(ctx, e2eeDevicesSQL); err != nil {
		return fmt.Errorf("apply E2EE device migration: %w", err)
	}
	if _, err = tx.Exec(ctx, e2eeKeyPackagesSQL); err != nil {
		return fmt.Errorf("apply E2EE KeyPackage migration: %w", err)
	}
	if _, err = tx.Exec(ctx, e2eeMLSRelaySQL); err != nil {
		return fmt.Errorf("apply E2EE MLS relay migration: %w", err)
	}
	if _, err = tx.Exec(ctx, e2eeKeyPackageAttestationSQL); err != nil {
		return fmt.Errorf("apply E2EE KeyPackage attestation migration: %w", err)
	}
	if _, err = tx.Exec(ctx, e2eePilotConsentsSQL); err != nil {
		return fmt.Errorf("apply E2EE pilot consent migration: %w", err)
	}
	if _, err = tx.Exec(ctx, textStoriesSQL); err != nil {
		return fmt.Errorf("apply text stories migration: %w", err)
	}
	if _, err = tx.Exec(ctx, feedRepostsSQL); err != nil {
		return fmt.Errorf("apply feed reposts migration: %w", err)
	}
	if _, err = tx.Exec(ctx, commentLikesSQL); err != nil {
		return fmt.Errorf("apply comment likes migration: %w", err)
	}
	if _, err = tx.Exec(ctx, storyActionsSQL); err != nil {
		return fmt.Errorf("apply story actions migration: %w", err)
	}
	if _, err = tx.Exec(ctx, storyReactionsSQL); err != nil {
		return fmt.Errorf("apply story reactions migration: %w", err)
	}
	if _, err = tx.Exec(ctx, storyViewsSQL); err != nil {
		return fmt.Errorf("apply story views migration: %w", err)
	}
	if _, err = tx.Exec(ctx, chatTimedMuteSQL); err != nil {
		return fmt.Errorf("apply chat timed mute migration: %w", err)
	}
	if _, err = tx.Exec(ctx, commentAttachmentsSQL); err != nil {
		return fmt.Errorf("apply comment attachments migration: %w", err)
	}
	if _, err = tx.Exec(ctx, activityNotificationsSQL); err != nil {
		return fmt.Errorf("apply activity notifications migration: %w", err)
	}
	if _, err = tx.Exec(ctx, storyMusicSQL); err != nil {
		return fmt.Errorf("apply story music migration: %w", err)
	}
	if _, err = tx.Exec(ctx, feedCreateReceiptsSQL); err != nil {
		return fmt.Errorf("apply Feed create idempotency migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelPassportSQL); err != nil {
		return fmt.Errorf("apply travel passport migration: %w", err)
	}
	if _, err = tx.Exec(ctx, topicDomainSQL); err != nil {
		return fmt.Errorf("apply topic domain migration: %w", err)
	}
	if _, err = tx.Exec(ctx, topicAliasesSQL); err != nil {
		return fmt.Errorf("apply topic aliases migration: %w", err)
	}
	if _, err = tx.Exec(ctx, placesSQL); err != nil {
		return fmt.Errorf("apply places migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelCollectionsSQL); err != nil {
		return fmt.Errorf("apply travel collections migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelJournalSQL); err != nil {
		return fmt.Errorf("apply travel journal migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelPrivateSQL); err != nil {
		return fmt.Errorf("apply private travel migration: %w", err)
	}
	if _, err = tx.Exec(ctx, communityReportsSQL); err != nil {
		return fmt.Errorf("apply community reports migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelMemoriesSQL); err != nil {
		return fmt.Errorf("apply travel memories migration: %w", err)
	}
	if _, err = tx.Exec(ctx, journalPhotosSQL); err != nil {
		return fmt.Errorf("apply journal photos migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelTripCoversSQL); err != nil {
		return fmt.Errorf("apply travel trip covers migration: %w", err)
	}
	if _, err = tx.Exec(ctx, tripPlacesSQL); err != nil {
		return fmt.Errorf("apply trip places migration: %w", err)
	}
	if _, err = tx.Exec(ctx, chatLockSQL); err != nil {
		return fmt.Errorf("apply chat lock migration: %w", err)
	}
	if _, err = tx.Exec(ctx, savedPlacesSQL); err != nil {
		return fmt.Errorf("apply saved places migration: %w", err)
	}
	if _, err = tx.Exec(ctx, socialEventsSQL); err != nil {
		return fmt.Errorf("apply social events migration: %w", err)
	}
	if _, err = tx.Exec(ctx, postThreadPartsSQL); err != nil {
		return fmt.Errorf("apply social events migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelPinnedBadgeSQL); err != nil {
		return fmt.Errorf("apply social events migration: %w", err)
	}
	if _, err = tx.Exec(ctx, notificationPreferencesSQL); err != nil {
		return fmt.Errorf("apply notification preferences migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupPermissionsSQL); err != nil {
		return fmt.Errorf("apply group permissions migration: %w", err)
	}
	if _, err = tx.Exec(ctx, twoFactorSQL); err != nil {
		return fmt.Errorf("apply two-factor migration: %w", err)
	}
	if _, err = tx.Exec(ctx, passwordChangedAtSQL); err != nil {
		return fmt.Errorf("apply password changed at migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupNicknamesSQL); err != nil {
		return fmt.Errorf("apply group nicknames migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupMentionAllSQL); err != nil {
		return fmt.Errorf("apply group mention-all migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupRemindersSQL); err != nil {
		return fmt.Errorf("apply group reminders migration: %w", err)
	}
	if _, err = tx.Exec(ctx, groupPollsSQL); err != nil {
		return fmt.Errorf("apply group polls migration: %w", err)
	}
	if _, err = tx.Exec(ctx, conversationArchivesSQL); err != nil {
		return fmt.Errorf("apply conversation archives migration: %w", err)
	}
	if _, err = tx.Exec(ctx, directMessagePrivacySQL); err != nil {
		return fmt.Errorf("apply direct message privacy migration: %w", err)
	}
	if _, err = tx.Exec(ctx, userFollowsSQL); err != nil {
		return fmt.Errorf("apply user follows migration: %w", err)
	}
	if _, err = tx.Exec(ctx, savedCollectionsSQL); err != nil {
		return fmt.Errorf("apply saved collections migration: %w", err)
	}
	if _, err = tx.Exec(ctx, savedMessagesSQL); err != nil {
		return fmt.Errorf("apply saved messages migration: %w", err)
	}
	if _, err = tx.Exec(ctx, messageReportsSQL); err != nil {
		return fmt.Errorf("apply message reports migration: %w", err)
	}
	if _, err = tx.Exec(ctx, silentMessagesSQL); err != nil {
		return fmt.Errorf("apply silent messages migration: %w", err)
	}
	if _, err = tx.Exec(ctx, structuredMessagesSQL); err != nil {
		return fmt.Errorf("apply structured messages migration: %w", err)
	}
	if _, err = tx.Exec(ctx, callbackRemindersSQL); err != nil {
		return fmt.Errorf("migration 063 call callback reminders: %w", err)
	}
	if _, err = tx.Exec(ctx, callTranslationSettingsSQL); err != nil {
		return fmt.Errorf("migration 065 call translation settings: %w", err)
	}
	if _, err = tx.Exec(ctx, travelExpensesSQL); err != nil {
		return fmt.Errorf("apply travel expenses migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelSettlementsSQL); err != nil {
		return fmt.Errorf("apply travel settlements migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelDocumentsSQL); err != nil {
		return fmt.Errorf("migration 068 travel documents: %w", err)
	}
	if _, err = tx.Exec(ctx, travelPackingSQL); err != nil {
		return fmt.Errorf("migration 069 travel packing: %w", err)
	}
	if _, err = tx.Exec(ctx, travelStageVersioningSQL); err != nil {
		return fmt.Errorf("migration 070 travel stage versioning: %w", err)
	}
	if _, err = tx.Exec(ctx, trustedContactsSQL); err != nil {
		return fmt.Errorf("apply trusted contacts migration: %w", err)
	}
	if _, err = tx.Exec(ctx, safetyAlertsSQL); err != nil {
		return fmt.Errorf("apply safety alerts migration: %w", err)
	}
	if _, err = tx.Exec(ctx, trustedLiveLocationsSQL); err != nil {
		return fmt.Errorf("migration 073 trusted live locations: %w", err)
	}
	if _, err = tx.Exec(ctx, postInsightsSQL); err != nil {
		return fmt.Errorf("migration 076 post insights: %w", err)
	}
	if _, err = tx.Exec(ctx, storyHiddenViewersSQL); err != nil {
		return fmt.Errorf("migration 077 story hidden viewers: %w", err)
	}
	if _, err = tx.Exec(ctx, marketOrderLifecycleSQL); err != nil {
		return fmt.Errorf("migration 078 market order lifecycle: %w", err)
	}
	if _, err = tx.Exec(ctx, accountDataExportsSQL); err != nil {
		return fmt.Errorf("apply account data exports migration: %w", err)
	}
	if _, err = tx.Exec(ctx, accountDeletionSQL); err != nil {
		return fmt.Errorf("apply account deletion migration: %w", err)
	}
	if _, err = tx.Exec(ctx, splitSavedPlacesSQL); err != nil {
		return fmt.Errorf("migration 081 split saved places: %w", err)
	}
	if _, err = tx.Exec(ctx, travelCollectionVisibilitySQL); err != nil {
		return fmt.Errorf("migration 082 travel collection visibility: %w", err)
	}
	if _, err = tx.Exec(ctx, marketProductDetailsSQL); err != nil {
		return fmt.Errorf("migration 083 marketplace product details: %w", err)
	}
	if _, err = tx.Exec(ctx, marketStorefrontSQL); err != nil {
		return fmt.Errorf("migration 084 marketplace storefront: %w", err)
	}
	if _, err = tx.Exec(ctx, placeReviewsSQL); err != nil {
		return fmt.Errorf("migration 085 place reviews: %w", err)
	}
	if _, err = tx.Exec(ctx, privateGroupChannelsSQL); err != nil {
		return fmt.Errorf("migration 086 private group channels: %w", err)
	}
	if _, err = tx.Exec(ctx, groupReportsSQL); err != nil {
		return fmt.Errorf("migration 087 group reports: %w", err)
	}
	if _, err = tx.Exec(ctx, conversationTranslationSQL); err != nil {
		return fmt.Errorf("migration 088 conversation translation: %w", err)
	}
	if _, err = tx.Exec(ctx, moderationAppealsSQL); err != nil {
		return fmt.Errorf("migration 089 moderation appeals: %w", err)
	}
	// The expiry view must see all additive message columns.
	if _, err = tx.Exec(ctx, translationHistorySQL); err != nil {
		return fmt.Errorf("migration 090 translation history: %w", err)
	}
	if _, err = tx.Exec(ctx, travelStageDetailsSQL); err != nil {
		return fmt.Errorf("migration 091 travel stage details: %w", err)
	}
	if _, err = tx.Exec(ctx, travelJournalTripSQL); err != nil {
		return fmt.Errorf("migration 092 travel journal trip: %w", err)
	}
	if _, err = tx.Exec(ctx, travelNotificationsSQL); err != nil {
		return fmt.Errorf("migration 093 travel notifications: %w", err)
	}
	if _, err = tx.Exec(ctx, marketOrderNotificationsSQL); err != nil {
		return fmt.Errorf("migration 094 market order notifications: %w", err)
	}
	if _, err = tx.Exec(ctx, socialEventDetailsSQL); err != nil {
		return fmt.Errorf("migration 095 social event details: %w", err)
	}
	if _, err = tx.Exec(ctx, socialEventNotificationsSQL); err != nil {
		return fmt.Errorf("migration 096 social event notifications: %w", err)
	}
	if _, err = tx.Exec(ctx, marketProductReportsSQL); err != nil {
		return fmt.Errorf("migration 097 market product reports: %w", err)
	}
	if _, err = tx.Exec(ctx, accountSecurityHistorySQL); err != nil {
		return fmt.Errorf("migration 098 account security history: %w", err)
	}
	if _, err = tx.Exec(ctx, notificationIndexesSQL); err != nil {
		return fmt.Errorf("migration 099 notification indexes: %w", err)
	}
	if _, err = tx.Exec(ctx, friendRequestReadSQL); err != nil {
		return fmt.Errorf("migration 100 friend request read: %w", err)
	}
	if _, err = tx.Exec(ctx, privateEventsSQL); err != nil {
		return fmt.Errorf("migration 102 private events: %w", err)
	}
	if _, err = tx.Exec(ctx, stickerCatalogSQL); err != nil {
		return fmt.Errorf("migration 103 sticker catalog: %w", err)
	}
	if _, err = tx.Exec(ctx, stickerPacksSuggestSQL); err != nil {
		return fmt.Errorf("migration 104 sticker packs and suggest: %w", err)
	}
	if _, err = tx.Exec(ctx, catMemePackSQL); err != nil {
		return fmt.Errorf("migration 105 cat meme pack: %w", err)
	}
	if _, err = tx.Exec(ctx, passportCustomizationSQL); err != nil {
		return fmt.Errorf("migration 106 passport customization: %w", err)
	}
	if _, err = tx.Exec(ctx, passportPhotosSQL); err != nil {
		return fmt.Errorf("migration 107 passport photos: %w", err)
	}
	if _, err = tx.Exec(ctx, expiringMessagesSQL); err != nil {
		return fmt.Errorf("apply expiring messages migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelSocialSQL); err != nil {
		return fmt.Errorf("apply travel social migration: %w", err)
	}
	if _, err = tx.Exec(ctx, travelCommunitySQL); err != nil {
		return fmt.Errorf("apply travel community migration: %w", err)
	}
	if _, err = tx.Exec(ctx, entityVersionsSQL); err != nil {
		return fmt.Errorf("migration 108 entity versions: %w", err)
	}
	if _, err = tx.Exec(ctx, realtimeOutboxSQL); err != nil {
		return fmt.Errorf("migration 109 realtime outbox: %w", err)
	}
	if _, err = tx.Exec(ctx, contactEntityPagesSQL); err != nil {
		return fmt.Errorf("migration 110 contact entity pages: %w", err)
	}
	if _, err = tx.Exec(ctx, contactSyncSQL); err != nil {
		return fmt.Errorf("migration 111 contact sync: %w", err)
	}
	if _, err = tx.Exec(ctx, contactSyncBatchSQL); err != nil {
		return fmt.Errorf("migration 112 contact sync batch: %w", err)
	}
	if err = tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit migrations: %w", err)
	}
	return nil
}
