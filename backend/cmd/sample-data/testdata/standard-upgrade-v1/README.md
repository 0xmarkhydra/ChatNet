# Standard upgrade snapshot v1

Run TestStandardUpgradeSnapshotIntegration using local disposable test_d or
chatnet_it. A newly named isolated schema uses production database.Migrate
and the existing sample-data seed. The test adds synthetic cross-domain
relations, including repost, attachment metadata, story, read cursor, receipt,
session, saved places, journal/documents, packing items and confirmed expense
settlements, video-story views/reactions, saved collections, notification and
translation preferences, call/reminder and safety grant, message reactions and
pins, conversation and channel preferences, archives, category assignments,
quick replies and pending/sent/cancelled scheduled messages. The chat-only
queue migration also runs at bootstrap and on replay. The fixture includes
post and comment reactions, a threaded reply with attachment metadata,
post continuations/topics and topic preferences, cart items, trip places,
place reviews and travel collections with both place and post items,
private image/video album metadata, travel questions and helpful answers,
event/companion listings with accepted and pending participants, local discovery
preferences, and unread/read/dismissed travel notices. It also covers open
and decided destination polls with distinct votes, accepted/deferred trip
requests, versioned multi-currency budgets, offline import receipts and wishes.
Marketplace records include pending, received and cancelled orders with item
snapshots, tracking history, notification states and a received-order review.
Social fixtures include profile notes, per-contact labels, a pending friend
request and its ledger, story audience preferences, and event/post
notifications with distinct read and dismissal states. The snapshot also
covers account and per-conversation translation preferences, cached translated
text (no provider), a structured trip card, follows and follow notifications,
post views from three sources, topic onboarding and a trip recap link.
A separate governed group holds settings, member/channel associations, read
cursors, expired/revoked invitation metadata, join decisions and audit rows.
Synthetic report records cover post/comment, message, product and account
reports, a restored moderation decision, pending/reviewed place feedback and
a curated topic alias with its audit history. It retains synthetic translation
history/preferences, expired message media states and document replacement
cleanup/retry records without making storage or provider calls.
No real user or external media bytes are used.

All base tables in the owned schema are compared by ordered canonical row
JSON and SHA-256 digest plus exact row count, without printing values or
credential hashes. Sequence high-water marks cannot regress. A controlled
same-count mutation in a rolled-back transaction confirms that the digest
oracle detects value changes. The simulated pre-102 event table is restored
by actual migration with the public visibility default; all existing columns
are compared. Reopen clients and run two concurrent real migrations, then
compare all restored tables bit-for-bit again. Finally append a new post and
verify its ID advances while all prior rows remain. Only the owned schema
is removed. No production backup or external storage restoration is claimed.

## Intentionally empty tables

All migrated tables are fingerprinted, including empty ones. Every table
must contain synthetic records or have an explicit coverage decision. The
general fixture leaves the following 15 empty, to avoid generating active
credentials, live location or provider state, or enabling features that are
disabled by default. The corresponding specialized tests exercise the domain
in isolation; this does not claim an exact upgrade snapshot of their
nonempty rows.

| Tables | Specialized integration coverage |
| --- | --- |
| account_data_exports, account_data_export_chunks | TestAccountDataExportIntegration, TestDataExportQueueIntegration |
| account_deletion_requests | TestAccountDeletionDraftIntegration |
| e2ee_devices, e2ee_key_packages | TestE2EEDeviceDirectoryIntegration, TestE2EEKeyPackageExchangeIntegration |
| e2ee_mls_groups, e2ee_mls_events, e2ee_pilot_consents | TestMLSRelayThreeAccountsIntegration |
| call_revocations | TestCallRevocationCommitRecoveryIntegration |
| push_subscriptions | TestPushSubscriptionOwnershipIntegration |
| trusted_live_locations | TestTrustedLocationIntegration |
| two_factor_login_tickets, user_two_factor | TestTwoFactorIntegration |
| user_blocks | TestBlockCommitRecoveryIntegration |
| user_chat_locks | TestChatLockSessionIsolationIntegration |

When a migration adds a table, update the synthetic fixture or document why
it belongs in a specialized test. Do not populate these exceptions just to
increase table counts.
