# Database ownership and cross-service access (SOCCO-237)

Date: 2026-12-20. Branch: refactor/solid. Source of truth: `backend/internal/database/ownership_test.go`.

All services share one PostgreSQL database. Each of the 78 tables that service code touches now has one owner. Another service may read or write it only through an entry in `crossServiceAccess`, with the reason written down. A new cross-service query fails `go test ./internal/database` until it is declared or moved behind the owner. `auth_sessions` is also read by every service through `internal/authx` (session check); that shared library is the intended path and is not counted.

## Owners

| Service | Tables owned |
| --- | --- |
| auth | users, auth_sessions, e2ee_devices, e2ee_key_packages |
| chat | conversations, conversation_members, messages and the message_*, group_*, friend_*, user_blocks, user_preferences, push_subscriptions, scheduled_messages, e2ee_mls_* tables |
| call | call_sessions, call_participants, call_revocations |
| feed | posts, comments, stories, topics, places, travel_*, market_*, activity_notifications |
| translate | message_translations |

## Cross-service access (23 entries)

Writes outside the owner (the ones to remove first):

| Table | Writer | Why it exists today | Way out |
| --- | --- | --- | --- |
| users | chat | profile and privacy columns are edited in chat | move profile columns to a chat-owned `user_profiles` table, or an auth profile API |
| conversations | feed | moderation makes a reported public group private | chat endpoint or event for moderation actions |
| call_revocations | chat | removing a member or blocking revokes call access in the same transaction | outbox event consumed by call |
| activity_notifications | chat | group activity events notify members in the same transaction | outbox event consumed by feed |
| message_translations | chat | editing or deleting a message drops stale translations | `ON DELETE CASCADE` plus an edit event to translate |

Reads outside the owner are membership, block and friendship checks (call, feed, translate, auth), push subscriptions (call, feed), story replies in chat, MLS device lookup in chat, author names in feed, and translate reading message text. These are read-only and safe to keep until a service API exists; moving them is a performance and coupling decision, not a correctness fix.

## Decision

Splitting the transactional writes needs an outbox/event channel and a deployment plan, so this change only freezes the current set and documents it. The five writes above are the backlog for that work.
