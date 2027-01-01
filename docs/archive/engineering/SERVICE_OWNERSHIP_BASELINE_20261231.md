# Historical ownership inventory — refactor/solid, 2026-12-31

**Archive, optional evidence.** Source baseline `e5022dd9f9a8830b5cabf5d072869121e8dc8740`; the candidate scanner additionally traversed nested runtime Go files and returned a byte-identical inventory. No database, deployment or runtime grants were inspected.

This source inventory is derived from the Go ownership scanner, which recognizes known table names in SQL-like source text. A logical owner can be explicitly designated or inferred from the only writer (or sole reader). This is not a physical database ACL, and does not prove that dynamic SQL, database-side effects or unmounted routes execute. A shared helper is not an independent service. Do not treat a historical count as current approval.

- 143 table declarations from base and migration SQL; 141 referenced in scanned source.
- 12 explicit owner overrides, 80 cross-owner read pairs and 13 cross-owner write pairs; no ambiguous owner among recognized references.
- Unreferenced declarations: `conversation_category_defaults`, `topic_categories`. Not assigned by inference; absence of a recognized reference does not authorize deletion.

## Owners and known direct accesses

| Table | Logical owner | Writers | Non-owner readers | Non-owner writers |
| --- | --- | --- | --- | --- |
| `account_data_export_chunks` | auth | auth | — | — |
| `account_data_exports` | auth | auth | — | — |
| `account_deletion_requests` | auth | auth | — | — |
| `account_security_events` | auth | auth | — | — |
| `activity_notifications` | feed | chat, feed | — | chat |
| `auth_sessions` | auth | auth | chat, internal/authx | — |
| `call_callback_reminders` | call | call | — | — |
| `call_participants` | call | call | — | — |
| `call_revocations` | call | call, chat | — | chat |
| `call_sessions` | call | call | — | — |
| `call_translation_settings` | call | call | — | — |
| `chat_quick_replies` | chat | chat | — | — |
| `comment_likes` | feed | feed | — | — |
| `comments` | feed | feed | auth | — |
| `contact_sync_changes` | chat | — | — | — |
| `contact_sync_heads` | chat | — | — | — |
| `conversation_archives` | chat | chat | — | — |
| `conversation_categories` | chat | chat | — | — |
| `conversation_category_assignments` | chat | chat | — | — |
| `conversation_members` | chat | chat | auth, call, feed, internal/onesignalx, translate | — |
| `conversation_translation_preferences` | chat | chat | — | — |
| `conversations` | chat | chat, feed | auth, call, feed, translate | feed |
| `e2ee_devices` | auth | auth | chat | — |
| `e2ee_key_packages` | auth | auth | — | — |
| `e2ee_mls_events` | chat | chat | — | — |
| `e2ee_mls_groups` | chat | chat | — | — |
| `e2ee_pilot_consents` | chat | chat | — | — |
| `event_invitees` | feed | feed | auth, chat | — |
| `expired_message_media` | chat | chat | — | — |
| `feed_create_receipts` | feed | feed | — | — |
| `feed_moderators` | feed | — | — | — |
| `feed_reports` | feed | feed | chat | — |
| `friend_connections` | chat | chat | auth, feed | — |
| `friend_contact_metadata` | chat | chat | — | — |
| `friend_request_events` | chat | chat | feed | — |
| `group_activities` | chat | chat | feed | — |
| `group_activity_events` | chat | chat | — | — |
| `group_activity_votes` | chat | chat | — | — |
| `group_admin_audit` | chat | chat | — | — |
| `group_channel_members` | chat | chat | — | — |
| `group_channel_notification_preferences` | chat | chat | — | — |
| `group_channel_reads` | chat | chat | — | — |
| `group_channels` | chat | chat | translate | — |
| `group_invite_links` | chat | chat | — | — |
| `group_join_requests` | chat | chat | — | — |
| `group_notification_preferences` | chat | chat | — | — |
| `group_settings` | chat | chat | — | — |
| `market_cart_items` | feed | feed | — | — |
| `market_order_history` | feed | feed | — | — |
| `market_order_items` | feed | feed | auth | — |
| `market_order_notifications` | feed | feed | — | — |
| `market_order_reviews` | feed | feed | auth | — |
| `market_orders` | feed | feed | auth | — |
| `market_product_reports` | feed | feed | — | — |
| `market_products` | feed | feed | auth | — |
| `message_attachments` | chat | chat, feed | auth | feed |
| `message_pins` | chat | chat, feed | — | feed |
| `message_reactions` | chat | chat | — | — |
| `message_reports` | chat | chat, feed | feed | feed |
| `message_structured_data` | chat | chat | — | — |
| `message_translations` | translate | chat, feed, translate | chat | chat, feed |
| `messages` | chat | chat, feed | — | feed |
| `moderation_decisions` | feed | feed | — | — |
| `notification_preferences` | internal/onesignalx | internal/onesignalx | auth | — |
| `place_feedback` | feed | feed | — | — |
| `place_reviews` | feed | feed | auth | — |
| `places` | feed | feed | chat | — |
| `post_attachments` | feed | feed | auth, chat | — |
| `post_likes` | feed | feed | — | — |
| `post_mentions` | feed | feed | — | — |
| `post_thread_parts` | feed | feed | — | — |
| `post_topics` | feed | — | — | — |
| `post_views` | feed | feed | — | — |
| `posts` | feed | feed | auth | — |
| `profile_notes` | chat | chat | — | — |
| `push_subscriptions` | chat | chat | internal/onesignalx | — |
| `realtime_outbox` | chat | chat | — | — |
| `safety_alert_recipients` | chat | chat, feed | feed | feed |
| `safety_alerts` | chat | chat | feed | — |
| `saved_collection_items` | feed | feed | — | — |
| `saved_collections` | feed | feed | — | — |
| `saved_custom_places` | chat | chat | auth | — |
| `saved_places` | feed | feed | auth | — |
| `saved_posts` | feed | feed | — | — |
| `scheduled_messages` | chat | chat | — | — |
| `social_event_notifications` | feed | feed | — | — |
| `social_event_rsvps` | feed | feed | auth, chat | — |
| `social_events` | feed | feed | auth, chat | — |
| `sticker_packs` | chat | — | — | — |
| `stickers` | chat | — | auth | — |
| `stories` | feed | feed | auth, chat | — |
| `story_hidden_viewers` | feed | feed | — | — |
| `story_likes` | feed | feed | — | — |
| `story_views` | feed | feed | — | — |
| `topic_aliases` | feed | feed | — | — |
| `topic_merge_audit` | feed | feed | — | — |
| `topic_onboarding` | feed | feed | — | — |
| `topic_preferences` | feed | feed | — | — |
| `topics` | feed | — | — | — |
| `translation_history` | translate | translate | auth | — |
| `translation_history_settings` | translate | translate | auth | — |
| `travel_collection_items` | feed | feed | — | — |
| `travel_collections` | feed | feed | auth | — |
| `travel_document_file_cleanup` | feed | feed | — | — |
| `travel_documents` | feed | feed | auth | — |
| `travel_expense_settlements` | feed | feed | — | — |
| `travel_expense_shares` | feed | feed | auth | — |
| `travel_expenses` | feed | feed | auth | — |
| `travel_hub_answers` | feed | feed | auth | — |
| `travel_hub_entries` | feed | feed | auth | — |
| `travel_hub_members` | feed | feed | auth | — |
| `travel_import_receipts` | feed | feed | — | — |
| `travel_journal_notes` | feed | feed | auth | — |
| `travel_local_preferences` | feed | feed | auth | — |
| `travel_memories` | feed | feed | auth | — |
| `travel_next_poll_options` | feed | feed | — | — |
| `travel_next_poll_votes` | feed | feed | — | — |
| `travel_next_polls` | feed | feed | — | — |
| `travel_notifications` | feed | feed | — | — |
| `travel_packing_items` | feed | feed | auth | — |
| `travel_passport_settings` | feed | feed | auth | — |
| `travel_trip_budgets` | feed | feed | — | — |
| `travel_trip_join_requests` | feed | feed | — | — |
| `travel_trip_members` | feed | feed | chat | — |
| `travel_trip_places` | feed | feed | — | — |
| `travel_trip_recaps` | feed | feed | — | — |
| `travel_trip_stages` | feed | feed | auth, chat | — |
| `travel_trips` | feed | feed | auth, chat | — |
| `travel_wishes` | feed | feed | auth | — |
| `trusted_contacts` | chat | chat | auth | — |
| `trusted_live_locations` | chat | chat | — | — |
| `two_factor_login_tickets` | auth | auth | — | — |
| `user_blocks` | chat | chat | auth, call, feed, translate | — |
| `user_chat_locks` | chat | chat | — | — |
| `user_follow_notifications` | chat | chat, feed | feed | feed |
| `user_follows` | chat | chat | auth, feed | — |
| `user_preferences` | chat | chat | auth, internal/onesignalx | — |
| `user_reports` | chat | chat | — | — |
| `user_sticker_favorites` | chat | chat | auth | — |
| `user_two_factor` | auth | auth | — | — |
| `users` | auth | auth, chat, feed | chat, feed, internal/onesignalx | chat, feed |

## Existing write debt by operation family

| Family | Known legacy writer/owner relationships |
| --- | --- |
| Moderation | Feed writes Chat conversations, messages, attachments, pins, reports, and Translate message translations. |
| Identity | Chat profile/privacy and Feed storefront edit Auth's users row. |
| Notifications | Chat writes Feed activity notifications; Feed marks Chat safety/follower notification rows. |
| Call lifecycle | Chat writes Call revocations. |
| Translation lifecycle | Chat writes Translate message translations. |

## Reproduction

- [Ownership guard](../../../backend/internal/database/ownership_test.go) — static Go tests. Baseline guard and candidate guard both PASS; full database integration NOT RUN.
- [Current ownership rules (draft)](../../02-architecture/SERVICE_DATA_OWNERSHIP.md).
