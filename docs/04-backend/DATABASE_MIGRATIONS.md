---
document_id: DB-MIG-001
title: PostgreSQL Migration Process
version: 1.2.3
status: Draft
owner: Data and Backend Engineering
baseline_commit: 05f2f3ec999b826c7d8c29beb32928dbab5a240b
last_updated: 2027-01-01
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# PostgreSQL Migration Process

## Summary

Go execution order controls shared migrations. Auth, Chat, Feed and Call invoke the same runner at startup, which serializes the shared schema and embedded migration sequence in one transaction. Chat also invokes a separate scheduled-message migration.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/internal/database/migrate.go:378](../../backend/internal/database/migrate.go#L378).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| DDL | File and commit | tx.Exec order | None | None |

### Proposed changes

Use compatible schema changes, bounded backfills and lock monitoring. Reconcile before switching reads. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

<a name="1-mechanism"></a>
<a name="hiện-trạng-implemented"></a>
## 1.1. Mechanism

[The shared runner](../../backend/internal/database/migrate.go#L385) acquires a transaction-scoped advisory lock, sets a transaction-local lock timeout after acquiring it and executes schema.sql first. [Auth](../../backend/cmd/auth/main.go#L66), [Chat](../../backend/cmd/chat/main.go#L44), [Feed](../../backend/cmd/feed/main.go#L42) and [Call](../../backend/cmd/call/main.go#L62) call the shared runner. Chat then invokes [the scheduled-message runner](../../backend/internal/database/scheduled_messages.go#L15) for 019_scheduled_messages.sql in its own transaction. The shared runner executes all embedded migrations on startup; it does not demonstrate a per-migration applied-version/checksum ledger or independently deployed migration job. Those remain proposals.

<a name="2-embedded-migration-sequence"></a>
<a name="2-trình-tự-triển-khai-implemented"></a>
## 2. Embedded migration sequence

1. 001_conversation_categories.sql
2. 002_default_conversation_categories.sql
3. 003_profile_notes.sql
4. 004_group_governance.sql
5. 005_community_channels.sql
6. 004_single_message_reaction.sql
7. 005_post_reactions.sql
8. 005_chat_pins.sql
9. 006_group_activities.sql
10. 007_group_activity_pins.sql
11. 008_group_channel_reads.sql
12. 009_group_avatars.sql
13. 010_channel_profile_notifications.sql
14. 011_call_revocations.sql
15. 012_call_cleanup_jobs.sql
16. 011_e2ee_devices.sql
17. 012_e2ee_key_packages.sql
18. 013_e2ee_mls_relay.sql
19. 014_e2ee_keypackage_attestation.sql
20. 015_e2ee_pilot_consents.sql
21. 016_text_stories.sql
22. 017_feed_reposts.sql
23. 018_comment_likes.sql
24. 020_story_actions.sql
25. 021_story_reactions.sql
26. 022_story_views.sql
27. 023_chat_timed_mute.sql
28. 024_comment_attachments.sql
29. 025_activity_notifications.sql
30. 026_story_music.sql
31. 027_feed_create_receipts.sql
32. 028_travel_passport.sql
33. 029_topic_domain.sql
34. 030_topic_aliases.sql
35. 031_places.sql
36. 032_travel_collections.sql
37. 033_travel_journal.sql
38. 034_travel_private.sql
39. 035_community_reports.sql
40. 036_travel_memories.sql
41. 037_journal_photos.sql
42. 038_travel_trip_covers.sql
43. 039_trip_places.sql
44. 040_chat_lock.sql
45. 041_saved_places.sql
46. 042_social_events.sql
47. 043_post_thread_parts.sql
48. 044_travel_pinned_badge.sql
49. 045_notification_preferences.sql
50. 046_group_permissions.sql
51. 047_two_factor.sql
52. 048_password_changed_at.sql
53. 049_group_nicknames.sql
54. 050_group_mention_all.sql
55. 051_group_reminders.sql
56. 052_group_polls.sql
57. 053_conversation_archives.sql
58. 054_direct_message_privacy.sql
59. 055_user_follows.sql
60. 056_saved_collections.sql
61. 057_saved_messages.sql
62. 058_message_reports.sql
63. 059_silent_messages.sql
64. 061_structured_messages.sql
65. 063_call_callback_reminders.sql
66. 065_call_translation_settings.sql
67. 066_travel_expenses.sql
68. 067_travel_settlements.sql
69. 068_travel_documents.sql
70. 069_travel_packing.sql
71. 070_travel_stage_versioning.sql
72. 071_trusted_contacts.sql
73. 072_safety_alerts.sql
74. 073_trusted_live_locations.sql
75. 076_post_insights.sql
76. 077_story_hidden_viewers.sql
77. 078_market_order_lifecycle.sql
78. 079_account_data_exports.sql
79. 080_account_deletion.sql
80. 081_split_saved_places.sql
81. 082_travel_collection_visibility.sql
82. 083_market_product_details.sql
83. 084_market_storefront.sql
84. 085_place_reviews.sql
85. 086_private_group_channels.sql
86. 087_group_reports.sql
87. 088_conversation_translation.sql
88. 089_moderation_appeals.sql
89. 090_translation_history.sql
90. 091_travel_stage_details.sql
91. 092_travel_journal_trip.sql
92. 093_travel_notifications.sql
93. 094_market_order_notifications.sql
94. 095_social_event_details.sql
95. 096_social_event_notifications.sql
96. 097_market_product_reports.sql
97. 098_account_security_history.sql
98. 099_notification_indexes.sql
99. 100_friend_request_read.sql
100. 102_private_events.sql
101. 103_sticker_catalog.sql
102. 104_sticker_packs_and_suggest.sql
103. 105_cat_meme_pack.sql
104. 106_passport_customization.sql
105. 107_passport_photos.sql
106. 060_expiring_messages.sql
107. 050_travel_social.sql
108. 101_travel_community.sql
109. 108_entity_versions.sql
110. 109_realtime_outbox.sql
111. 110_contact_entity_pages.sql
112. 111_contact_sync.sql
113. 112_contact_sync_batch.sql

Migration 112 replaces only the Contact journal enqueue function; the tables, trigger contract, event shape, per-owner revision order and retention remain unchanged. The [function rollback](../../backend/internal/database/rollback/112_contact_sync_batch.sql) restores the migration 111 implementation without dropping data. Do not alter migration 111. Coordinate service versions before deployment: an older shared runner can restore the previous function on startup.

## 3. Change control

Inspect go:embed and tx.Exec together. Changes to already applied migration history require explicit review; prefer an additive forward migration. [Lock retries](../../backend/internal/database/migrate.go#L359) cannot replace a recovery plan. On failure, pause rollout, identify which transaction committed, then use a reviewed forward fix or a tested restore. Never delete a shared volume as a recovery shortcut.

### Proposed migration acceptance gates

- Test a fresh database, an old schema with representative synthetic records, partially applied state, a repeated run and concurrent writes on a disposable PostgreSQL instance. Check primary/foreign keys, duplicate/orphan rows, sequences, media references, authorization/lifecycle invariants and old-client compatibility. No production data in test fixtures.
- Expand with compatible additions; backfill in bounded, resumable batches with recorded progress; reconcile new writes and deletes before switching reads or the authoritative writer. Contract only after the rollback window and explicit approval.
- Keep one authoritative writer during transition. A restore of an old backup alone is not a rollback if newer writes exist. Require restore-and-reconcile evidence, measured recovery time and a plan to preserve those writes.
- Measure DDL locks, duration, query plans and WAL on representative fixtures. PostgreSQL 16 [CREATE INDEX CONCURRENTLY](https://www.postgresql.org/docs/16/sql-createindex.html) cannot run inside a transaction block; do not insert it into the current shared transaction runner. A distinct reviewed migration mechanism is required before choosing concurrent builds.
- A separate migration job, applied-version/checksum ledger, lock/statement timeout policy and deployment coordination are proposed. Do not change existing startup or transaction behavior without a tested compatibility and recovery plan.

## Verification and limitations

Source inventory and migration wiring checks are PASS at the stated baseline: 114 migration SQL files, 113 in the shared transaction order and one separate scheduled-message migration. Focused migration, legacy data preservation, lock-wait, Contact Sync and outbox tests ran on an isolated PostgreSQL/Redis fixture; data and sequence restore checks and the function-only rollback were verified. This is not production load, full regression, hosted CI, or release certification. Keep deployment and rollout approval separate.

## Change history

- 1.2.3 (2027-01-01) - Recorded forward migration 112, non-destructive function rollback, mixed-version startup constraint and fixture verification boundary. Draft only; no release approval.

- 1.2.2 (2027-01-01) — Reconciled source startup/transaction ownership, declared safe forward-migration gates and isolation limits; no migration behavior or approval changed.

- 1.2.1 (2026-12-31) — Recorded migration 111 from C; empty and upgraded isolated database verification remains required.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Reconciled scope with 16071abb.
