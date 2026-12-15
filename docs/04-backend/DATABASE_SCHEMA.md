---
document_id: DB-SCHEMA-001
title: ChatNet Database Schema
version: 1.1.0
status: Draft
owner: Data and Backend Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# ChatNet Database Schema

## Tóm tắt

Tra bảng chính và khóa qua schema và migration. Không coi thống kê CREATE TABLE là số bảng đầy đủ sau migration. Baseline không có ledger Point/Coin tương ứng.

## 1. Schema authority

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

## DDL inventory

Base table names (31): `auth_sessions`, `call_participants`, `call_sessions`, `comments`, `conversation_members`, `conversations`, `feed_create_receipts`, `feed_moderators`, `feed_reports`, `friend_connections`, `friend_contact_metadata`, `friend_request_events`, `market_cart_items`, `market_order_items`, `market_orders`, `market_products`, `message_attachments`, `message_reactions`, `message_translations`, `messages`, `post_attachments`, `post_likes`, `post_mentions`, `posts`, `push_subscriptions`, `saved_posts`, `stories`, `user_blocks`, `user_preferences`, `user_reports`, `users`.

Additional table names introduced by the shared and Chat-only migrations (30): `activity_notifications`, `call_revocations`, `chat_quick_replies`, `comment_likes`, `conversation_categories`, `conversation_category_assignments`, `conversation_category_defaults`, `e2ee_devices`, `e2ee_key_packages`, `e2ee_mls_events`, `e2ee_mls_groups`, `e2ee_pilot_consents`, `group_activities`, `group_activity_events`, `group_activity_votes`, `group_admin_audit`, `group_channel_notification_preferences`, `group_channel_reads`, `group_channels`, `group_invite_links`, `group_join_requests`, `group_notification_preferences`, `group_settings`, `message_pins`, `profile_notes`, `scheduled_messages`, `story_likes`, `story_views`, `travel_passport_settings`, `travel_trips`.

## Migration-created tables

See the [execution order](DATABASE_MIGRATIONS.md) and [embedded SQL](../../backend/internal/database/migrations). Story likes/views, scheduled messages, quick replies, activity notifications and Travel Passport have explicit persistence. Feed create receipts occur both in the base schema and the additive migration, so count distinct names rather than CREATE statements when inventorying the complete schema. Feed topic keys/names are arrays on `posts`, not separate Topic/Community membership tables. Passport settings and trips come from [028](../../backend/internal/database/migrations/028_travel_passport.sql); see [Travel Passport](TRAVEL_PASSPORT.md). Source: [base DDL](../../backend/internal/database/schema.sql) and [Go migration runner](../../backend/internal/database/migrate.go).

## Lịch sử thay đổi

- 1.0.0 (2026-11-19) — Chuẩn hóa nội dung và đối chiếu baseline.
- 1.1.0 (2026-12-15) — Reconciled implementation and scope against 16071abb.
