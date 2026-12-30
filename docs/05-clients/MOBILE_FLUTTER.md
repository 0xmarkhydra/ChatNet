---
document_id: MOB-ARC-001
title: Flutter Client for iOS and Android
version: 1.1.2
status: Draft
owner: Mobile Engineering
baseline_commit: df711347df997560d1be2131dd4f02d898563f98
last_updated: 2026-12-30
normative_basis: "ISO/IEC/IEEE 42010:2022"
---

# Flutter Client for iOS and Android

## Summary

[Riverpod](../../mobile/lib/state/app_providers.dart#L43) owns session state and feature providers. Chat has a [local outbox](../../mobile/lib/data/chat_local_state.dart#L127). The [Feed create queue](../../mobile/lib/data/feed_create_queue.dart#L14) accepts posts, stories and comments.

## 1. Scope and audience

Client developers, designers and QA engineers. Source reference: [mobile/lib/state/app_providers.dart:43](../../mobile/lib/state/app_providers.dart#L43).

### Experimental Contacts pilot

[ContactsRepository](../../mobile/lib/data/chatnet_repositories.dart#L142) requests the friends snapshot. Demo uses the legacy array. Only a 404 in the same session permits fallback. A generation change rejects the result. [The Dart SDK](../../mobile/lib/core/api/entity_store.dart#L30) separates readSnapshot from EntityStore and reads list revisions. The [live Contacts repository](../../mobile/lib/features/contacts/data/live_contacts_repository.dart) applies contact events and recovers from revision gaps. The SSE client resumes with the last applied stream ID and handles resync frames.

<a name="1-source-and-support-status"></a>
## 1.1. Source and support status

[pubspec.yaml](../../mobile/pubspec.yaml#L19) declares soco 1.0.0+1 and Dart ^3.11.0. The release candidate requires independent signing, device testing and store approval.

## 2. Application structure

| Domain | Repository | Display state |
|---|---|---|
| Chat | [Rooms and history](../../mobile/lib/data/chatnet_repositories.dart#L11) | [Room query](../../mobile/lib/state/app_providers.dart#L123) |
| Contacts | [Friends](../../mobile/lib/data/chatnet_repositories.dart#L142) | [Snapshot](../../mobile/lib/state/app_providers.dart#L259) |
| Feed and Stories | [Lists, ranking and comments](../../mobile/lib/data/chatnet_repositories.dart#L72) | [Feed](../../mobile/lib/state/app_providers.dart#L228) and [Stories](../../mobile/lib/state/app_providers.dart#L135) |
| Calls | [History](../../mobile/lib/data/chatnet_repositories.dart#L178) | [CallHistoryNotifier](../../mobile/lib/state/app_providers.dart#L291) |
| Profile | [Profile](../../mobile/lib/data/chatnet_repositories.dart#L188) | [Profile provider](../../mobile/lib/state/app_providers.dart#L310) |

[HomeShell](../../mobile/lib/home_shell.dart#L60) reads the selected tab from a provider. Preserve Chat, Contacts, Explore, Feed and Profile.

## 3. API configuration

[Api](../../mobile/lib/api.dart#L147) uses FlutterSecureStorage. Supply [API_URL and WEB_URL](../../mobile/lib/api.dart#L168) at build time. Observe the [HTTPS restriction](../../mobile/lib/api.dart#L209). Never log session credentials.

## 4. Dependencies

Compare [platform packages](../../mobile/pubspec.yaml) with location, camera, file and media permissions. Include denial and background revocation.

## 5. Demo behavior

[DemoApi](../../mobile/lib/demo.dart#L9) uses fixtures. Record live authentication and cross-device synchronization separately.

## 6. Build and test

Run `flutter pub get`, `flutter analyze` and `flutter test` under mobile/. Record device, OS, build type, network and permissions for native acceptance.

## 7. Verification status

Regression sources include [invitations](../../mobile/test/contacts_screen_parity_test.dart), [messages](../../mobile/test/message_screen_parity_test.dart) and [Story replies](../../mobile/test/story_reply_reference_test.dart).

## Verification and limitations

Switch accounts during loading. Disconnect during a send and restart. Verify all five tabs on iOS and Android. Device and release checks: NOT RUN.

## Change history

- 1.1.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
- 1.0.1 (2026-12-15) — Rechecked evidence and coverage against 16071abb.
