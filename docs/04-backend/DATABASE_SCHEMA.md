---
document_id: DB-SCHEMA-001
title: PostgreSQL Schema
version: 1.2.1
status: Draft
owner: Data and Backend Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# PostgreSQL Schema

## Summary

The inventory distinguishes base definitions from additional table names found in embedded migrations.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/internal/database/migrate.go:388](../../backend/internal/database/migrate.go#L388).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| Tables | DDL at the source revision | Base and incremental names | None | None |

### Proposed changes

Add row versions only where concurrency requires them. Assess proposed indexes against actual query plans. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

## 1.1. Schema authority

The base schema is embedded from backend/internal/database/schema.sql. Most incremental SQL is applied by database.Migrate. Chat applies scheduled-message DDL separately with [MigrateScheduledMessages](../../backend/internal/database/scheduled_messages.go). The legacy migration directory is not used by these Go runners.

The base schema contains 31 CREATE TABLE statements. Incremental migrations add or alter more tables, columns, constraints and indexes.

## 2. Base tables by domain

| Domain | Tables | Purpose |
|---|---|---|
| Identity and sessions | users, auth_sessions | User identity, profile fields and authenticated sessions |
| Conversations | conversations, conversation_members | Direct/group conversation and membership/read state |
| Social graph and safety | friend_connections, user_blocks, user_reports, friend_request_events, friend_contact_metadata | Friend lifecycle, block policy, user reports and per-user contact metadata |
| Messaging | messages, message_reactions, message_attachments | Messages, reactions and attachment metadata |
| Feed and moderation | posts, post_mentions, saved_posts, feed_reports, feed_moderators, post_attachments, stories, post_likes, comments, feed_create_receipts | Social content, visibility, media, engagement and moderation |
| Preferences and translation | user_preferences, message_translations | User preferences and stored translation data |
| Push | push_subscriptions | Push endpoint/provider subscription metadata |
| Calls | call_sessions, call_participants | Call lifecycle and participants |
| Marketplace | market_products, market_cart_items, market_orders, market_order_items | Product listing, buyer cart, pending order and item snapshots |

## 3. Important constraints visible in the schema

- Conversation type is constrained to direct or group.
- Friend connection pairs are normalized with user_low less than user_high; request state is pending or accepted.
- Block and report records prevent self-targeting.
- Message replies use a self-reference with delete behavior defined in schema.
- Attachment size must be positive; attachment kind is constrained.
- Post visibility and moderation fields have explicit defaults/constraints.
- Comment parent relationships are constrained to the same post and earlier comment ordering.
- Call media type and status are constrained; participant roles are constrained.
- Marketplace product title, price, unit and stock are validated by database constraints.
- Marketplace cart quantity is constrained to a positive bounded range.
- Marketplace order status is constrained to awaiting_payment_configuration in this baseline.

Always inspect the actual DDL and migration before relying on a summarized constraint.

## 4. Relationships

- User records are the parent for sessions, profile, preferences, friend/block/report records and user-owned content.
- Conversations own members and messages.
- Messages own reactions and attachments and may reference a reply target.
- Posts own attachments, mentions, saves, reactions, comments and reports.
- Calls own participant records.
- Marketplace products reference sellers; carts reference buyers/products; orders reference buyer/seller; order items reference order/product.

Foreign-key ON DELETE actions differ by relationship. Do not infer cascade behavior from this summary.

## 5. Absent economic structures

No Point balance, Coin wallet, financial transaction ledger, payment webhook, payout or withdrawal tables were found in the inspected base schema and migration list. The Point/Coin specification is therefore product documentation, not evidence of implemented wallets or financial operations.

## 6. Data governance gaps

A complete production data governance baseline still needs:
- data classification and lawful-purpose inventory;
- retention and deletion schedule by table/domain;
- account export and deletion behavior;
- backup and restore objectives;
- access logging and audit retention;
- data residency and provider processing assessment;
- schema-level ownership and migration review responsibilities.

## Existing version columns

| Table | Type | DDL |
|---|---|---|
| profile_notes | UUID | [003_profile_notes.sql:5](../../backend/internal/database/migrations/003_profile_notes.sql#L5) |
| travel_trip_stages | BIGINT | [033_travel_journal.sql:11](../../backend/internal/database/migrations/033_travel_journal.sql#L11) |
| travel_expenses | BIGINT | [066_travel_expenses.sql:12](../../backend/internal/database/migrations/066_travel_expenses.sql#L12) |
| travel_trip_budgets | BIGINT | [066_travel_expenses.sql:34](../../backend/internal/database/migrations/066_travel_expenses.sql#L34) |
| trusted_contacts | Sequence-backed BIGINT | [071_trusted_contacts.sql:12](../../backend/internal/database/migrations/071_trusted_contacts.sql#L12) |

UUID versions support equality checks only. Row versions do not identify an SSE replay position.

## DDL inventory

Base table names (31): `auth_sessions`, `call_participants`, `call_sessions`, `comments`, `conversation_members`, `conversations`, `feed_create_receipts`, `feed_moderators`, `feed_reports`, `friend_connections`, `friend_contact_metadata`, `friend_request_events`, `market_cart_items`, `market_order_items`, `market_orders`, `market_products`, `message_attachments`, `message_reactions`, `message_translations`, `messages`, `post_attachments`, `post_likes`, `post_mentions`, `posts`, `push_subscriptions`, `saved_posts`, `stories`, `user_blocks`, `user_preferences`, `user_reports`, `users`.

Additional table names (112): `account_data_export_chunks`, `account_data_exports`, `account_deletion_requests`, `account_security_events`, `activity_notifications`, `call_callback_reminders`, `call_revocations`, `call_translation_settings`, `chat_quick_replies`, `comment_likes`, `contact_sync_changes`, `contact_sync_heads`, `conversation_archives`, `conversation_categories`, `conversation_category_assignments`, `conversation_category_defaults`, `conversation_translation_preferences`, `e2ee_devices`, `e2ee_key_packages`, `e2ee_mls_events`, `e2ee_mls_groups`, `e2ee_pilot_consents`, `event_invitees`, `expired_message_media`, `group_activities`, `group_activity_events`, `group_activity_votes`, `group_admin_audit`, `group_channel_members`, `group_channel_notification_preferences`, `group_channel_reads`, `group_channels`, `group_invite_links`, `group_join_requests`, `group_notification_preferences`, `group_settings`, `market_order_history`, `market_order_notifications`, `market_order_reviews`, `market_product_reports`, `message_pins`, `message_reports`, `message_structured_data`, `moderation_decisions`, `notification_preferences`, `place_feedback`, `place_reviews`, `places`, `post_thread_parts`, `post_topics`, `post_views`, `profile_notes`, `realtime_outbox`, `safety_alert_recipients`, `safety_alerts`, `saved_collection_items`, `saved_collections`, `saved_custom_places`, `saved_places`, `scheduled_messages`, `social_event_notifications`, `social_event_rsvps`, `social_events`, `sticker_packs`, `stickers`, `story_hidden_viewers`, `story_likes`, `story_views`, `topic_aliases`, `topic_categories`, `topic_merge_audit`, `topic_onboarding`, `topic_preferences`, `topics`, `translation_history`, `translation_history_settings`, `travel_collection_items`, `travel_collections`, `travel_document_file_cleanup`, `travel_documents`, `travel_expense_settlements`, `travel_expense_shares`, `travel_expenses`, `travel_hub_answers`, `travel_hub_entries`, `travel_hub_members`, `travel_import_receipts`, `travel_journal_notes`, `travel_local_preferences`, `travel_memories`, `travel_next_poll_options`, `travel_next_poll_votes`, `travel_next_polls`, `travel_notifications`, `travel_packing_items`, `travel_passport_settings`, `travel_trip_budgets`, `travel_trip_join_requests`, `travel_trip_members`, `travel_trip_places`, `travel_trip_recaps`, `travel_trip_stages`, `travel_trips`, `travel_wishes`, `trusted_contacts`, `trusted_live_locations`, `two_factor_login_tickets`, `user_chat_locks`, `user_follow_notifications`, `user_follows`, `user_sticker_favorites`, `user_two_factor`.

## Migration-created tables

See the [execution order](DATABASE_MIGRATIONS.md) and [embedded SQL](../../backend/internal/database/migrations). Story likes/views, scheduled messages, quick replies, activity notifications and Travel Passport have explicit persistence. Feed create receipts occur both in the base schema and the additive migration, so count distinct names rather than CREATE statements when inventorying the complete schema. Feed topic keys/names are arrays on `posts`, not separate Topic/Community membership tables. Passport settings and trips come from [028](../../backend/internal/database/migrations/028_travel_passport.sql); see [Travel Passport](TRAVEL_PASSPORT.md). Source: [base DDL](../../backend/internal/database/schema.sql) and [Go migration runner](../../backend/internal/database/migrate.go).

## Verification and limitations

Compare the static inventory with the database catalog after migration. Renames, dropped tables and dynamic DDL require separate inspection. Runtime tests: NOT RUN.

## Change history

- 1.2.1 (2026-12-31) — Recorded two Contacts synchronization tables from C; no production migration implied.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Reconciled scope with 16071abb.
