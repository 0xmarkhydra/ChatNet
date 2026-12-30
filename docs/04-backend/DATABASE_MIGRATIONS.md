---
document_id: DB-MIG-001
title: PostgreSQL Migration Process
version: 1.2.1
status: Draft
owner: Data and Backend Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# PostgreSQL Migration Process

## Summary

Go execution order controls migrations. The shared runner and Chat use separate transactions.

## 1. Scope and audience

Service owners, client developers and integration testers. Source reference: [backend/internal/database/migrate.go:381](../../backend/internal/database/migrate.go#L381).

### Implemented data model

| Entity | Version or identifier | List | Event | Pagination |
|---|---|---|---|---|
| DDL | File and commit | tx.Exec order | None | None |

### Proposed changes

Use compatible schema changes, bounded backfills and lock monitoring. Reconcile before switching reads. See the [data contract](../03-interfaces/DATA_CONTRACT_STANDARD.md) and [HTTP catalog](../03-interfaces/API_CATALOG.md).

<a name="1-mechanism"></a>
<a name="hiện-trạng-implemented"></a>
## 1.1. Mechanism

[The shared runner](../../backend/internal/database/migrate.go#L366) acquires a transaction-scoped advisory lock and executes schema.sql first. [Chat startup](../../backend/cmd/chat/main.go#L44) then invokes [the scheduled-message runner](../../backend/internal/database/scheduled_messages.go#L15) for 019_scheduled_messages.sql in its own transaction.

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

## 3. Change control

Inspect go:embed and tx.Exec together. Run twice on disposable PostgreSQL and check constraints, lock waits and compatibility with older clients. [Lock retries](../../backend/internal/database/migrate.go#L343) cannot replace a recovery plan. On failure, pause rollout, identify which transaction committed, then use a reviewed forward fix or a tested restore. Never delete a shared volume as a recovery shortcut.

## Verification and limitations

Run the inventory verifier and test both an empty database and an upgraded disposable copy. Runtime tests: NOT RUN.

## Change history

- 1.2.1 (2026-12-31) — Recorded migration 111 from C; empty and upgraded isolated database verification remains required.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.1.0 (2026-12-15) — Reconciled scope with 16071abb.
