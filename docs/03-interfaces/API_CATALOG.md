---
document_id: API-CAT-001
title: ChatNet HTTP API Catalog
version: 1.2.1
status: Draft
owner: Backend Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-31
normative_basis: OpenAPI Specification 3.2.1; IETF RFC 9110
---

# ChatNet HTTP API Catalog

## Summary

Look up the service and registration for each HTTP method and path. Use the operation in OpenAPI to determine how much of the contract has been modeled.

## 1. Scope and audience

Backend, client and QA teams use the [route parser](../../scripts/check-openapi-routes.mjs#L26) to expand registered constants, tables and loops. Count each explicit method and path under /api/ once. Exclude implicit HEAD, internal routes and duplicate proxy declarations.

## 2. Implemented routes

500 operations across 379 path templates. [OpenAPI](openapi.json) includes 278 route-inventory entries, 193 handler-derived entries, 3 handler-verified entries and 26 entries without a coverage label. The four Contacts reads use [friends.go:115–166](../../backend/cmd/chat/friends.go#L115). The other labels were inherited. A registration proves the route exists in source. It does not establish runtime availability, authorization or full schema coverage.

### auth (44)

| Method | Path | Source |
|---|---|---|
| GET | /api/auth/2fa | [main.go:128](../../backend/cmd/auth/main.go#L128) |
| GET | /api/auth/data-exports/{id} | [data_exports.go:30](../../backend/cmd/auth/data_exports.go#L30) |
| GET | /api/auth/e2ee/devices | [main.go:148](../../backend/cmd/auth/main.go#L148) |
| GET | /api/auth/e2ee/users/{userId}/devices | [main.go:151](../../backend/cmd/auth/main.go#L151) |
| GET | /api/auth/me | [main.go:152](../../backend/cmd/auth/main.go#L152) |
| GET | /api/auth/password | [main.go:132](../../backend/cmd/auth/main.go#L132) |
| GET | /api/auth/security/history | [main.go:144](../../backend/cmd/auth/main.go#L144) |
| GET | /api/auth/session/status | [main.go:155](../../backend/cmd/auth/main.go#L155) |
| GET | /api/auth/username-available | [main.go:129](../../backend/cmd/auth/main.go#L129) |
| POST | /api/auth/2fa/disable | [main.go:138](../../backend/cmd/auth/main.go#L138) |
| POST | /api/auth/2fa/enable | [main.go:136](../../backend/cmd/auth/main.go#L136) |
| POST | /api/auth/2fa/recovery-codes | [main.go:137](../../backend/cmd/auth/main.go#L137) |
| POST | /api/auth/2fa/setup | [main.go:135](../../backend/cmd/auth/main.go#L135) |
| POST | /api/auth/2fa/verify | [main.go:127](../../backend/cmd/auth/main.go#L127) |
| POST | /api/auth/account-deletion | [account_deletion.go:23](../../backend/cmd/auth/account_deletion.go#L23) |
| POST | /api/auth/account-deletion/cancel | [account_deletion.go:24](../../backend/cmd/auth/account_deletion.go#L24) |
| POST | /api/auth/data-exports | [data_exports.go:29](../../backend/cmd/auth/data_exports.go#L29) |
| POST | /api/auth/data-exports/{id}/download | [data_exports.go:31](../../backend/cmd/auth/data_exports.go#L31) |
| POST | /api/auth/e2ee/challenge | [main.go:145](../../backend/cmd/auth/main.go#L145) |
| POST | /api/auth/e2ee/devices | [main.go:146](../../backend/cmd/auth/main.go#L146) |
| POST | /api/auth/e2ee/devices/{deviceId}/revoke | [main.go:147](../../backend/cmd/auth/main.go#L147) |
| POST | /api/auth/e2ee/key-packages | [main.go:149](../../backend/cmd/auth/main.go#L149) |
| POST | /api/auth/e2ee/key-packages/claim | [main.go:150](../../backend/cmd/auth/main.go#L150) |
| POST | /api/auth/email/resend | [main.go:124](../../backend/cmd/auth/main.go#L124) |
| POST | /api/auth/email/start | [main.go:122](../../backend/cmd/auth/main.go#L122) |
| POST | /api/auth/email/verify | [main.go:123](../../backend/cmd/auth/main.go#L123) |
| POST | /api/auth/login | [main.go:125](../../backend/cmd/auth/main.go#L125) |
| POST | /api/auth/logout | [main.go:140](../../backend/cmd/auth/main.go#L140) |
| POST | /api/auth/password/code | [main.go:133](../../backend/cmd/auth/main.go#L133) |
| POST | /api/auth/password/forgot | [main.go:130](../../backend/cmd/auth/main.go#L130) |
| POST | /api/auth/password/reset | [main.go:131](../../backend/cmd/auth/main.go#L131) |
| POST | /api/auth/qr/decision | [qr_login.go:131](../../backend/cmd/auth/qr_login.go#L131) |
| POST | /api/auth/qr/poll | [qr_login.go:129](../../backend/cmd/auth/qr_login.go#L129) |
| POST | /api/auth/qr/scan | [qr_login.go:130](../../backend/cmd/auth/qr_login.go#L130) |
| POST | /api/auth/qr/start | [qr_login.go:128](../../backend/cmd/auth/qr_login.go#L128) |
| POST | /api/auth/refresh | [main.go:139](../../backend/cmd/auth/main.go#L139) |
| POST | /api/auth/register/resend | [main.go:121](../../backend/cmd/auth/main.go#L121) |
| POST | /api/auth/register/start | [main.go:119](../../backend/cmd/auth/main.go#L119) |
| POST | /api/auth/register/verify | [main.go:120](../../backend/cmd/auth/main.go#L120) |
| POST | /api/auth/sessions/list | [main.go:141](../../backend/cmd/auth/main.go#L141) |
| POST | /api/auth/sessions/revoke | [main.go:142](../../backend/cmd/auth/main.go#L142) |
| POST | /api/auth/sessions/revoke-others | [main.go:143](../../backend/cmd/auth/main.go#L143) |
| POST | /api/auth/testflight | [main.go:118](../../backend/cmd/auth/main.go#L118) |
| PUT | /api/auth/password | [main.go:134](../../backend/cmd/auth/main.go#L134) |

### call (25)

| Method | Path | Source |
|---|---|---|
| DELETE | /api/calls/{id}/reminder | [main.go:128](../../backend/cmd/call/main.go#L128) |
| GET | /api/calls/{id} | [main.go:113](../../backend/cmd/call/main.go#L113) |
| GET | /api/calls/{id}/e2ee/envelope | [main.go:134](../../backend/cmd/call/main.go#L134) |
| GET | /api/calls/{id}/e2ee/public-keys | [main.go:132](../../backend/cmd/call/main.go#L132) |
| GET | /api/calls/{id}/participants | [main.go:114](../../backend/cmd/call/main.go#L114) |
| GET | /api/calls/{id}/translation-consent | [main.go:120](../../backend/cmd/call/main.go#L120) |
| GET | /api/calls/{id}/translation-stream | [main.go:123](../../backend/cmd/call/main.go#L123) |
| GET | /api/calls/current | [main.go:111](../../backend/cmd/call/main.go#L111) |
| GET | /api/calls/history | [main.go:112](../../backend/cmd/call/main.go#L112) |
| GET | /api/calls/interpretation/stream | [main.go:125](../../backend/cmd/call/main.go#L125) |
| GET | /api/calls/translation/languages | [main.go:117](../../backend/cmd/call/main.go#L117) |
| GET | /api/calls/translation/settings | [main.go:118](../../backend/cmd/call/main.go#L118) |
| POST | /api/calls | [main.go:110](../../backend/cmd/call/main.go#L110) |
| POST | /api/calls/{id}/decline | [main.go:126](../../backend/cmd/call/main.go#L126) |
| POST | /api/calls/{id}/e2ee/envelopes | [main.go:133](../../backend/cmd/call/main.go#L133) |
| POST | /api/calls/{id}/e2ee/public-key | [main.go:131](../../backend/cmd/call/main.go#L131) |
| POST | /api/calls/{id}/end | [main.go:130](../../backend/cmd/call/main.go#L130) |
| POST | /api/calls/{id}/invite | [main.go:116](../../backend/cmd/call/main.go#L116) |
| POST | /api/calls/{id}/join | [main.go:115](../../backend/cmd/call/main.go#L115) |
| POST | /api/calls/{id}/leave | [main.go:129](../../backend/cmd/call/main.go#L129) |
| POST | /api/calls/{id}/translation-consent | [main.go:121](../../backend/cmd/call/main.go#L121) |
| POST | /api/calls/{id}/translation-session | [main.go:122](../../backend/cmd/call/main.go#L122) |
| POST | /api/calls/interpretation/session | [main.go:124](../../backend/cmd/call/main.go#L124) |
| PUT | /api/calls/{id}/reminder | [main.go:127](../../backend/cmd/call/main.go#L127) |
| PUT | /api/calls/translation/settings | [main.go:119](../../backend/cmd/call/main.go#L119) |

### chat (188)

| Method | Path | Source |
|---|---|---|
| DELETE | /api/chat-lock/pin | [chat_lock.go:131](../../backend/cmd/chat/chat_lock.go#L131) |
| DELETE | /api/chat/quick-replies/{key} | [main.go:120](../../backend/cmd/chat/main.go#L120) |
| DELETE | /api/chat/trusted-location | [trusted_locations.go:39](../../backend/cmd/chat/trusted_locations.go#L39) |
| DELETE | /api/conversation-categories/{categoryId} | [main.go:147](../../backend/cmd/chat/main.go#L147) |
| DELETE | /api/conversations/{id}/activities/{activityId} | [main.go:188](../../backend/cmd/chat/main.go#L188) |
| DELETE | /api/conversations/{id}/activities/{activityId}/pin | [main.go:193](../../backend/cmd/chat/main.go#L193) |
| DELETE | /api/conversations/{id}/archive | [main.go:154](../../backend/cmd/chat/main.go#L154) |
| DELETE | /api/conversations/{id}/channels/{channelId} | [main.go:178](../../backend/cmd/chat/main.go#L178) |
| DELETE | /api/conversations/{id}/channels/{channelId}/members/{userId} | [main.go:181](../../backend/cmd/chat/main.go#L181) |
| DELETE | /api/conversations/{id}/history | [main.go:201](../../backend/cmd/chat/main.go#L201) |
| DELETE | /api/conversations/{id}/invites/{inviteId} | [main.go:226](../../backend/cmd/chat/main.go#L226) |
| DELETE | /api/conversations/{id}/lock | [chat_lock.go:135](../../backend/cmd/chat/chat_lock.go#L135) |
| DELETE | /api/conversations/{id}/members/{userId} | [main.go:221](../../backend/cmd/chat/main.go#L221) |
| DELETE | /api/conversations/{id}/pin | [main.go:156](../../backend/cmd/chat/main.go#L156) |
| DELETE | /api/conversations/{id}/scheduled-messages/{scheduleId} | [scheduled_messages_http.go:22](../../backend/cmd/chat/scheduled_messages_http.go#L22) |
| DELETE | /api/friends/{id} | [main.go:127](../../backend/cmd/chat/main.go#L127) |
| DELETE | /api/messages/{id} | [main.go:206](../../backend/cmd/chat/main.go#L206) |
| DELETE | /api/messages/{id}/location | [structured_locations.go:60](../../backend/cmd/chat/structured_locations.go#L60) |
| DELETE | /api/messages/{id}/pin | [main.go:212](../../backend/cmd/chat/main.go#L212) |
| DELETE | /api/places/saved/{id} | [saved_places.go:39](../../backend/cmd/chat/saved_places.go#L39) |
| DELETE | /api/profile/note | [main.go:103](../../backend/cmd/chat/main.go#L103) |
| DELETE | /api/push/subscription | [main.go:94](../../backend/cmd/chat/main.go#L94) |
| DELETE | /api/stickers/favorites/{slug} | [stickers.go:54](../../backend/cmd/chat/stickers.go#L54) |
| DELETE | /api/users/{id}/block | [main.go:136](../../backend/cmd/chat/main.go#L136) |
| DELETE | /api/users/{id}/follow | [user_follows.go:27](../../backend/cmd/chat/user_follows.go#L27) |
| DELETE | /api/users/{id}/trusted-contact | [trusted_contacts.go:51](../../backend/cmd/chat/trusted_contacts.go#L51) |
| DELETE | /api/users/{id}/trusted-contact/invitation | [trusted_contacts.go:50](../../backend/cmd/chat/trusted_contacts.go#L50) |
| DELETE | /api/users/nearby | [main.go:113](../../backend/cmd/chat/main.go#L113) |
| GET | /api/chat-lock | [chat_lock.go:129](../../backend/cmd/chat/chat_lock.go#L129) |
| GET | /api/chat/quick-replies | [main.go:118](../../backend/cmd/chat/main.go#L118) |
| GET | /api/chat/safety-alerts/{id} | [safety_alerts.go:41](../../backend/cmd/chat/safety_alerts.go#L41) |
| GET | /api/chat/search | [main.go:158](../../backend/cmd/chat/main.go#L158) |
| GET | /api/chat/trusted-location | [trusted_locations.go:36](../../backend/cmd/chat/trusted_locations.go#L36) |
| GET | /api/chat/trusted-location/{ownerId} | [trusted_locations.go:37](../../backend/cmd/chat/trusted_locations.go#L37) |
| GET | /api/contacts | [main.go:121](../../backend/cmd/chat/main.go#L121) |
| GET | /api/contacts/{id}/common-groups | [main.go:116](../../backend/cmd/chat/main.go#L116) |
| GET | /api/conversation-categories | [main.go:144](../../backend/cmd/chat/main.go#L144) |
| GET | /api/conversations | [main.go:152](../../backend/cmd/chat/main.go#L152) |
| GET | /api/conversations/{id}/activities | [main.go:186](../../backend/cmd/chat/main.go#L186) |
| GET | /api/conversations/{id}/admin-audit | [main.go:232](../../backend/cmd/chat/main.go#L232) |
| GET | /api/conversations/{id}/avatar | [main.go:172](../../backend/cmd/chat/main.go#L172) |
| GET | /api/conversations/{id}/channels | [main.go:174](../../backend/cmd/chat/main.go#L174) |
| GET | /api/conversations/{id}/channels/{channelId}/avatar | [main.go:184](../../backend/cmd/chat/main.go#L184) |
| GET | /api/conversations/{id}/channels/{channelId}/members | [main.go:179](../../backend/cmd/chat/main.go#L179) |
| GET | /api/conversations/{id}/channels/{channelId}/notifications | [main.go:182](../../backend/cmd/chat/main.go#L182) |
| GET | /api/conversations/{id}/community | [main.go:166](../../backend/cmd/chat/main.go#L166) |
| GET | /api/conversations/{id}/e2ee/consents | [main.go:196](../../backend/cmd/chat/main.go#L196) |
| GET | /api/conversations/{id}/e2ee/events | [main.go:195](../../backend/cmd/chat/main.go#L195) |
| GET | /api/conversations/{id}/e2ee/status | [main.go:194](../../backend/cmd/chat/main.go#L194) |
| GET | /api/conversations/{id}/group-settings | [main.go:222](../../backend/cmd/chat/main.go#L222) |
| GET | /api/conversations/{id}/invites | [main.go:225](../../backend/cmd/chat/main.go#L225) |
| GET | /api/conversations/{id}/join-requests | [main.go:230](../../backend/cmd/chat/main.go#L230) |
| GET | /api/conversations/{id}/members | [main.go:217](../../backend/cmd/chat/main.go#L217) |
| GET | /api/conversations/{id}/messages | [main.go:200](../../backend/cmd/chat/main.go#L200) |
| GET | /api/conversations/{id}/notification-settings | [main.go:170](../../backend/cmd/chat/main.go#L170) |
| GET | /api/conversations/{id}/pins | [main.go:157](../../backend/cmd/chat/main.go#L157) |
| GET | /api/conversations/{id}/scheduled-messages | [scheduled_messages_http.go:17](../../backend/cmd/chat/scheduled_messages_http.go#L17) |
| GET | /api/conversations/{id}/shared | [main.go:202](../../backend/cmd/chat/main.go#L202) |
| GET | /api/conversations/{id}/shared/stats | [main.go:203](../../backend/cmd/chat/main.go#L203) |
| GET | /api/conversations/{id}/translation-settings | [main.go:168](../../backend/cmd/chat/main.go#L168) |
| GET | /api/conversations/memberships | [main.go:160](../../backend/cmd/chat/main.go#L160) |
| GET | /api/conversations/saved | [saved_messages.go:25](../../backend/cmd/chat/saved_messages.go#L25) |
| GET | /api/conversations/saved/messages/{id}/source | [saved_messages.go:28](../../backend/cmd/chat/saved_messages.go#L28) |
| GET | /api/conversations/unread | [main.go:159](../../backend/cmd/chat/main.go#L159) |
| GET | /api/events | [main.go:233](../../backend/cmd/chat/main.go#L233) |
| GET | /api/friends | [main.go:114](../../backend/cmd/chat/main.go#L114) |
| GET | /api/friends/requests | [main.go:123](../../backend/cmd/chat/main.go#L123) |
| GET | /api/v1/entities/friends | [main.go:115](../../backend/cmd/chat/main.go#L115) |
| GET | /api/v1/entities/friends/requests | [main.go:124](../../backend/cmd/chat/main.go#L124) |
| GET | /api/v1/entities/contacts | [main.go:237](../../backend/cmd/chat/main.go#L237) |
| POST | /api/v1/entities/users/batch | [main.go:234](../../backend/cmd/chat/main.go#L234) |
| GET | /api/group-invites/{token} | [main.go:227](../../backend/cmd/chat/main.go#L227) |
| GET | /api/groups/joined | [main.go:163](../../backend/cmd/chat/main.go#L163) |
| GET | /api/groups/public | [main.go:164](../../backend/cmd/chat/main.go#L164) |
| GET | /api/link-preview | [main.go:149](../../backend/cmd/chat/main.go#L149) |
| GET | /api/media/chat/{id} | [main.go:99](../../backend/cmd/chat/main.go#L99) |
| GET | /api/messages/{id}/contact-card | [contact_cards.go:26](../../backend/cmd/chat/contact_cards.go#L26) |
| GET | /api/messages/{id}/contact-card/avatar | [contact_cards.go:27](../../backend/cmd/chat/contact_cards.go#L27) |
| GET | /api/messages/{id}/location | [structured_locations.go:58](../../backend/cmd/chat/structured_locations.go#L58) |
| GET | /api/messages/{id}/reactions | [main.go:210](../../backend/cmd/chat/main.go#L210) |
| GET | /api/messages/{id}/trip-card | [trip_cards.go:51](../../backend/cmd/chat/trip_cards.go#L51) |
| GET | /api/places/saved | [saved_places.go:37](../../backend/cmd/chat/saved_places.go#L37) |
| GET | /api/preferences | [main.go:138](../../backend/cmd/chat/main.go#L138) |
| GET | /api/preferences/notifications | [main.go:139](../../backend/cmd/chat/main.go#L139) |
| GET | /api/preferences/translation | [main.go:142](../../backend/cmd/chat/main.go#L142) |
| GET | /api/privacy | [main.go:128](../../backend/cmd/chat/main.go#L128) |
| GET | /api/profile | [main.go:105](../../backend/cmd/chat/main.go#L105) |
| GET | /api/profile/note | [main.go:101](../../backend/cmd/chat/main.go#L101) |
| GET | /api/push/config | [main.go:92](../../backend/cmd/chat/main.go#L92) |
| GET | /api/stickers/favorites | [stickers.go:52](../../backend/cmd/chat/stickers.go#L52) |
| GET | /api/stickers/packs | [stickers.go:50](../../backend/cmd/chat/stickers.go#L50) |
| GET | /api/stickers/suggest | [stickers.go:51](../../backend/cmd/chat/stickers.go#L51) |
| GET | /api/users/{id}/followers | [user_follows.go:28](../../backend/cmd/chat/user_follows.go#L28) |
| GET | /api/users/{id}/following | [user_follows.go:29](../../backend/cmd/chat/user_follows.go#L29) |
| GET | /api/users/{username}/avatar | [main.go:108](../../backend/cmd/chat/main.go#L108) |
| GET | /api/users/{username}/cover | [main.go:109](../../backend/cmd/chat/main.go#L109) |
| GET | /api/users/{username}/note | [main.go:104](../../backend/cmd/chat/main.go#L104) |
| GET | /api/users/{username}/profile | [main.go:100](../../backend/cmd/chat/main.go#L100) |
| GET | /api/users/blocked | [main.go:134](../../backend/cmd/chat/main.go#L134) |
| GET | /api/users/search | [main.go:110](../../backend/cmd/chat/main.go#L110) |
| GET | /api/users/suggestions | [main.go:111](../../backend/cmd/chat/main.go#L111) |
| GET | /api/users/trusted-contacts | [trusted_contacts.go:46](../../backend/cmd/chat/trusted_contacts.go#L46) |
| PATCH | /api/conversations/{id} | [main.go:216](../../backend/cmd/chat/main.go#L216) |
| PATCH | /api/conversations/{id}/channels/{channelId} | [main.go:177](../../backend/cmd/chat/main.go#L177) |
| PATCH | /api/conversations/{id}/community | [main.go:167](../../backend/cmd/chat/main.go#L167) |
| PATCH | /api/conversations/{id}/group-settings | [main.go:223](../../backend/cmd/chat/main.go#L223) |
| PATCH | /api/conversations/{id}/members/{userId} | [main.go:219](../../backend/cmd/chat/main.go#L219) |
| PATCH | /api/conversations/{id}/scheduled-messages/{scheduleId} | [scheduled_messages_http.go:21](../../backend/cmd/chat/scheduled_messages_http.go#L21) |
| PATCH | /api/messages/{id} | [main.go:205](../../backend/cmd/chat/main.go#L205) |
| POST | /api/chat-lock/lock | [chat_lock.go:133](../../backend/cmd/chat/chat_lock.go#L133) |
| POST | /api/chat-lock/unlock | [chat_lock.go:132](../../backend/cmd/chat/chat_lock.go#L132) |
| POST | /api/chat/safety-alerts | [safety_alerts.go:40](../../backend/cmd/chat/safety_alerts.go#L40) |
| POST | /api/chat/stickers/create | [main.go:117](../../backend/cmd/chat/main.go#L117) |
| POST | /api/chat/trusted-location | [trusted_locations.go:35](../../backend/cmd/chat/trusted_locations.go#L35) |
| POST | /api/conversation-categories | [main.go:145](../../backend/cmd/chat/main.go#L145) |
| POST | /api/conversations/{id}/activities | [main.go:187](../../backend/cmd/chat/main.go#L187) |
| POST | /api/conversations/{id}/activities/{activityId}/close | [main.go:189](../../backend/cmd/chat/main.go#L189) |
| POST | /api/conversations/{id}/activities/{activityId}/options | [main.go:190](../../backend/cmd/chat/main.go#L190) |
| POST | /api/conversations/{id}/activities/{activityId}/vote | [main.go:191](../../backend/cmd/chat/main.go#L191) |
| POST | /api/conversations/{id}/channel-read | [main.go:175](../../backend/cmd/chat/main.go#L175) |
| POST | /api/conversations/{id}/channels | [main.go:176](../../backend/cmd/chat/main.go#L176) |
| POST | /api/conversations/{id}/contact-cards | [contact_cards.go:25](../../backend/cmd/chat/contact_cards.go#L25) |
| POST | /api/conversations/{id}/e2ee/bootstrap | [main.go:198](../../backend/cmd/chat/main.go#L198) |
| POST | /api/conversations/{id}/e2ee/consents | [main.go:197](../../backend/cmd/chat/main.go#L197) |
| POST | /api/conversations/{id}/e2ee/events | [main.go:199](../../backend/cmd/chat/main.go#L199) |
| POST | /api/conversations/{id}/invites | [main.go:224](../../backend/cmd/chat/main.go#L224) |
| POST | /api/conversations/{id}/join-requests/{requestId} | [main.go:231](../../backend/cmd/chat/main.go#L231) |
| POST | /api/conversations/{id}/locations | [structured_locations.go:57](../../backend/cmd/chat/structured_locations.go#L57) |
| POST | /api/conversations/{id}/members | [main.go:218](../../backend/cmd/chat/main.go#L218) |
| POST | /api/conversations/{id}/messages | [main.go:204](../../backend/cmd/chat/main.go#L204) |
| POST | /api/conversations/{id}/read | [main.go:215](../../backend/cmd/chat/main.go#L215) |
| POST | /api/conversations/{id}/report | [main.go:207](../../backend/cmd/chat/main.go#L207) |
| POST | /api/conversations/{id}/scheduled-messages | [scheduled_messages_http.go:17](../../backend/cmd/chat/scheduled_messages_http.go#L17) |
| POST | /api/conversations/{id}/trip-cards | [trip_cards.go:50](../../backend/cmd/chat/trip_cards.go#L50) |
| POST | /api/conversations/{id}/typing | [typing.go:17](../../backend/cmd/chat/typing.go#L17) |
| POST | /api/conversations/direct | [main.go:161](../../backend/cmd/chat/main.go#L161) |
| POST | /api/conversations/groups | [main.go:162](../../backend/cmd/chat/main.go#L162) |
| POST | /api/conversations/saved/import | [saved_messages.go:26](../../backend/cmd/chat/saved_messages.go#L26) |
| POST | /api/conversations/saved/source/{sourceId} | [saved_messages.go:27](../../backend/cmd/chat/saved_messages.go#L27) |
| POST | /api/friends/{id} | [main.go:125](../../backend/cmd/chat/main.go#L125) |
| POST | /api/friends/{id}/accept | [main.go:126](../../backend/cmd/chat/main.go#L126) |
| POST | /api/group-invites/{token}/join | [main.go:228](../../backend/cmd/chat/main.go#L228) |
| POST | /api/group-invites/event/{id}/join | [main.go:229](../../backend/cmd/chat/main.go#L229) |
| POST | /api/groups/{id}/join | [main.go:165](../../backend/cmd/chat/main.go#L165) |
| POST | /api/media/discard | [main.go:97](../../backend/cmd/chat/main.go#L97) |
| POST | /api/media/presign | [main.go:96](../../backend/cmd/chat/main.go#L96) |
| POST | /api/messages/{id}/reactions | [main.go:209](../../backend/cmd/chat/main.go#L209) |
| POST | /api/messages/{id}/report | [main.go:208](../../backend/cmd/chat/main.go#L208) |
| POST | /api/places/saved | [saved_places.go:38](../../backend/cmd/chat/saved_places.go#L38) |
| POST | /api/profile/note | [main.go:102](../../backend/cmd/chat/main.go#L102) |
| POST | /api/push/subscription | [main.go:93](../../backend/cmd/chat/main.go#L93) |
| POST | /api/push/test | [main.go:95](../../backend/cmd/chat/main.go#L95) |
| POST | /api/users/{id}/block | [main.go:135](../../backend/cmd/chat/main.go#L135) |
| POST | /api/users/{id}/report | [main.go:137](../../backend/cmd/chat/main.go#L137) |
| POST | /api/users/{id}/trusted-contact/accept | [trusted_contacts.go:48](../../backend/cmd/chat/trusted_contacts.go#L48) |
| POST | /api/users/{id}/trusted-contact/decline | [trusted_contacts.go:49](../../backend/cmd/chat/trusted_contacts.go#L49) |
| POST | /api/users/nearby | [main.go:112](../../backend/cmd/chat/main.go#L112) |
| PUT | /api/chat-lock/pin | [chat_lock.go:130](../../backend/cmd/chat/chat_lock.go#L130) |
| PUT | /api/chat/quick-replies/{key} | [main.go:119](../../backend/cmd/chat/main.go#L119) |
| PUT | /api/chat/trusted-location | [trusted_locations.go:38](../../backend/cmd/chat/trusted_locations.go#L38) |
| PUT | /api/contacts/{id} | [main.go:122](../../backend/cmd/chat/main.go#L122) |
| PUT | /api/conversation-categories/{categoryId} | [main.go:146](../../backend/cmd/chat/main.go#L146) |
| PUT | /api/conversations/{id}/activities/{activityId}/pin | [main.go:192](../../backend/cmd/chat/main.go#L192) |
| PUT | /api/conversations/{id}/archive | [main.go:153](../../backend/cmd/chat/main.go#L153) |
| PUT | /api/conversations/{id}/avatar | [main.go:173](../../backend/cmd/chat/main.go#L173) |
| PUT | /api/conversations/{id}/category | [main.go:148](../../backend/cmd/chat/main.go#L148) |
| PUT | /api/conversations/{id}/channels/{channelId}/avatar | [main.go:185](../../backend/cmd/chat/main.go#L185) |
| PUT | /api/conversations/{id}/channels/{channelId}/members/{userId} | [main.go:180](../../backend/cmd/chat/main.go#L180) |
| PUT | /api/conversations/{id}/channels/{channelId}/notifications | [main.go:183](../../backend/cmd/chat/main.go#L183) |
| PUT | /api/conversations/{id}/lock | [chat_lock.go:134](../../backend/cmd/chat/chat_lock.go#L134) |
| PUT | /api/conversations/{id}/members/{userId}/nickname | [main.go:220](../../backend/cmd/chat/main.go#L220) |
| PUT | /api/conversations/{id}/notification-settings | [main.go:171](../../backend/cmd/chat/main.go#L171) |
| PUT | /api/conversations/{id}/pin | [main.go:155](../../backend/cmd/chat/main.go#L155) |
| PUT | /api/conversations/{id}/read-state | [main.go:214](../../backend/cmd/chat/main.go#L214) |
| PUT | /api/conversations/{id}/translation-settings | [main.go:169](../../backend/cmd/chat/main.go#L169) |
| PUT | /api/conversations/{id}/wallpaper | [main.go:213](../../backend/cmd/chat/main.go#L213) |
| PUT | /api/media/relay | [main.go:98](../../backend/cmd/chat/main.go#L98) |
| PUT | /api/messages/{id}/location | [structured_locations.go:59](../../backend/cmd/chat/structured_locations.go#L59) |
| PUT | /api/messages/{id}/pin | [main.go:211](../../backend/cmd/chat/main.go#L211) |
| PUT | /api/preferences | [main.go:141](../../backend/cmd/chat/main.go#L141) |
| PUT | /api/preferences/notifications | [main.go:140](../../backend/cmd/chat/main.go#L140) |
| PUT | /api/preferences/translation | [main.go:143](../../backend/cmd/chat/main.go#L143) |
| PUT | /api/privacy | [main.go:129](../../backend/cmd/chat/main.go#L129) |
| PUT | /api/profile | [main.go:106](../../backend/cmd/chat/main.go#L106) |
| PUT | /api/profile/media | [main.go:107](../../backend/cmd/chat/main.go#L107) |
| PUT | /api/stickers/favorites/{slug} | [stickers.go:53](../../backend/cmd/chat/stickers.go#L53) |
| PUT | /api/users/{id}/follow | [user_follows.go:26](../../backend/cmd/chat/user_follows.go#L26) |
| PUT | /api/users/{id}/trusted-contact | [trusted_contacts.go:47](../../backend/cmd/chat/trusted_contacts.go#L47) |

### feed (234)

| Method | Path | Source |
|---|---|---|
| DELETE | /api/feed/community/entry/{id} | [travel_community.go:42](../../backend/cmd/feed/travel_community.go#L42) |
| DELETE | /api/feed/community/entry/{id}/answer/{answer} | [travel_community.go:45](../../backend/cmd/feed/travel_community.go#L45) |
| DELETE | /api/feed/community/entry/{id}/answer/{answer}/helpful | [travel_community.go:47](../../backend/cmd/feed/travel_community.go#L47) |
| DELETE | /api/feed/community/entry/{id}/join | [travel_community.go:49](../../backend/cmd/feed/travel_community.go#L49) |
| DELETE | /api/feed/community/entry/{id}/members/{member} | [travel_community.go:52](../../backend/cmd/feed/travel_community.go#L52) |
| DELETE | /api/feed/events/{id} | [events.go:100](../../backend/cmd/feed/events.go#L100) |
| DELETE | /api/feed/places/{place}/reviews/me | [places.go:44](../../backend/cmd/feed/places.go#L44) |
| DELETE | /api/feed/places/{place}/save | [places.go:48](../../backend/cmd/feed/places.go#L48) |
| DELETE | /api/feed/saved-collections/{id} | [saved_collections.go:39](../../backend/cmd/feed/saved_collections.go#L39) |
| DELETE | /api/feed/saved-collections/{id}/posts/{postId} | [saved_collections.go:41](../../backend/cmd/feed/saved_collections.go#L41) |
| DELETE | /api/feed/topics/preference | [main.go:90](../../backend/cmd/feed/main.go#L90) |
| DELETE | /api/feed/travel/me/collections/{id} | [travel_routes.go:84](../../backend/cmd/feed/travel_routes.go#L84) |
| DELETE | /api/feed/travel/me/collections/{id}/items/{item} | [travel_routes.go:86](../../backend/cmd/feed/travel_routes.go#L86) |
| DELETE | /api/feed/travel/me/invitations/{username}/{id} | [travel_routes.go:41](../../backend/cmd/feed/travel_routes.go#L41) |
| DELETE | /api/feed/travel/me/journal/{id} | [travel_routes.go:33](../../backend/cmd/feed/travel_routes.go#L33) |
| DELETE | /api/feed/travel/me/memories/{id} | [travel_routes.go:68](../../backend/cmd/feed/travel_routes.go#L68) |
| DELETE | /api/feed/travel/me/notes/{id} | [travel_routes.go:73](../../backend/cmd/feed/travel_routes.go#L73) |
| DELETE | /api/feed/travel/me/photos/{slot} | [travel_routes.go:60](../../backend/cmd/feed/travel_routes.go#L60) |
| DELETE | /api/feed/travel/me/social/poll | [travel_routes.go:45](../../backend/cmd/feed/travel_routes.go#L45) |
| DELETE | /api/feed/travel/me/trips/{id} | [travel_routes.go:63](../../backend/cmd/feed/travel_routes.go#L63) |
| DELETE | /api/feed/travel/me/trips/{id}/documents/{documentId} | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| DELETE | /api/feed/travel/me/trips/{id}/expenses/{expenseId} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| DELETE | /api/feed/travel/me/trips/{id}/members/{username} | [travel_routes.go:37](../../backend/cmd/feed/travel_routes.go#L37) |
| DELETE | /api/feed/travel/me/trips/{id}/packing/{itemId} | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| DELETE | /api/feed/travel/me/trips/{id}/places/{place} | [travel_routes.go:65](../../backend/cmd/feed/travel_routes.go#L65) |
| DELETE | /api/feed/travel/me/trips/{id}/stages/{item} | [travel_routes.go:89](../../backend/cmd/feed/travel_routes.go#L89) |
| DELETE | /api/feed/travel/me/wishes/{code} | [travel_routes.go:76](../../backend/cmd/feed/travel_routes.go#L76) |
| DELETE | /api/feed/travel/shared/{username}/{id}/documents/{documentId} | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| DELETE | /api/feed/travel/shared/{username}/{id}/expenses/{expenseId} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| DELETE | /api/feed/travel/shared/{username}/{id}/packing/{itemId} | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| DELETE | /api/feed/travel/shared/{username}/{id}/stages/{item} | [travel_routes.go:52](../../backend/cmd/feed/travel_routes.go#L52) |
| DELETE | /api/marketplace/cart/{id} | [marketplace.go:77](../../backend/cmd/feed/marketplace.go#L77) |
| DELETE | /api/posts/{id} | [main.go:98](../../backend/cmd/feed/main.go#L98) |
| DELETE | /api/posts/{id}/comments/{commentId} | [main.go:101](../../backend/cmd/feed/main.go#L101) |
| DELETE | /api/posts/{id}/comments/{commentId}/like | [main.go:128](../../backend/cmd/feed/main.go#L128) |
| DELETE | /api/posts/{id}/repost | [main.go:108](../../backend/cmd/feed/main.go#L108) |
| DELETE | /api/stories/{id} | [main.go:136](../../backend/cmd/feed/main.go#L136) |
| DELETE | /api/stories/{id}/highlight | [main.go:144](../../backend/cmd/feed/main.go#L144) |
| DELETE | /api/stories/{id}/like | [main.go:139](../../backend/cmd/feed/main.go#L139) |
| GET | /api/feed/community/entries | [travel_community.go:39](../../backend/cmd/feed/travel_community.go#L39) |
| GET | /api/feed/community/entry/{id}/answers | [travel_community.go:43](../../backend/cmd/feed/travel_community.go#L43) |
| GET | /api/feed/community/entry/{id}/members | [travel_community.go:50](../../backend/cmd/feed/travel_community.go#L50) |
| GET | /api/feed/community/local-preference | [travel_community.go:53](../../backend/cmd/feed/travel_community.go#L53) |
| GET | /api/feed/community/locals | [travel_community.go:55](../../backend/cmd/feed/travel_community.go#L55) |
| GET | /api/feed/community/trips | [travel_community.go:56](../../backend/cmd/feed/travel_community.go#L56) |
| GET | /api/feed/discover/posts | [main.go:83](../../backend/cmd/feed/main.go#L83) |
| GET | /api/feed/events | [events.go:95](../../backend/cmd/feed/events.go#L95) |
| GET | /api/feed/events/{id} | [events.go:98](../../backend/cmd/feed/events.go#L98) |
| GET | /api/feed/mentions | [main.go:113](../../backend/cmd/feed/main.go#L113) |
| GET | /api/feed/moderation/appeals | [moderation_appeals.go:63](../../backend/cmd/feed/moderation_appeals.go#L63) |
| GET | /api/feed/moderation/decisions | [moderation_appeals.go:60](../../backend/cmd/feed/moderation_appeals.go#L60) |
| GET | /api/feed/moderation/decisions/{id} | [moderation_appeals.go:61](../../backend/cmd/feed/moderation_appeals.go#L61) |
| GET | /api/feed/moderation/me | [main.go:103](../../backend/cmd/feed/main.go#L103) |
| GET | /api/feed/moderation/places | [places.go:39](../../backend/cmd/feed/places.go#L39) |
| GET | /api/feed/moderation/reports | [main.go:104](../../backend/cmd/feed/main.go#L104) |
| GET | /api/feed/notifications | [main.go:110](../../backend/cmd/feed/main.go#L110) |
| GET | /api/feed/places | [places.go:41](../../backend/cmd/feed/places.go#L41) |
| GET | /api/feed/places/{place}/media | [places.go:45](../../backend/cmd/feed/places.go#L45) |
| GET | /api/feed/places/{place}/posts | [places.go:46](../../backend/cmd/feed/places.go#L46) |
| GET | /api/feed/places/{place}/reviews | [places.go:42](../../backend/cmd/feed/places.go#L42) |
| GET | /api/feed/saved-collections | [saved_collections.go:36](../../backend/cmd/feed/saved_collections.go#L36) |
| GET | /api/feed/topics | [main.go:86](../../backend/cmd/feed/main.go#L86) |
| GET | /api/feed/topics/onboarding | [main.go:87](../../backend/cmd/feed/main.go#L87) |
| GET | /api/feed/travel/catalog | [travel_routes.go:27](../../backend/cmd/feed/travel_routes.go#L27) |
| GET | /api/feed/travel/companions | [travel_routes.go:26](../../backend/cmd/feed/travel_routes.go#L26) |
| GET | /api/feed/travel/emergency/{country} | [travel_routes.go:28](../../backend/cmd/feed/travel_routes.go#L28) |
| GET | /api/feed/travel/me/annual | [travel_routes.go:79](../../backend/cmd/feed/travel_routes.go#L79) |
| GET | /api/feed/travel/me/checkins | [travel_routes.go:77](../../backend/cmd/feed/travel_routes.go#L77) |
| GET | /api/feed/travel/me/collections | [travel_routes.go:81](../../backend/cmd/feed/travel_routes.go#L81) |
| GET | /api/feed/travel/me/invitations | [travel_routes.go:39](../../backend/cmd/feed/travel_routes.go#L39) |
| GET | /api/feed/travel/me/memories | [travel_routes.go:66](../../backend/cmd/feed/travel_routes.go#L66) |
| GET | /api/feed/travel/me/notes | [travel_routes.go:69](../../backend/cmd/feed/travel_routes.go#L69) |
| GET | /api/feed/travel/me/notes/{id} | [travel_routes.go:70](../../backend/cmd/feed/travel_routes.go#L70) |
| GET | /api/feed/travel/me/social | [travel_routes.go:42](../../backend/cmd/feed/travel_routes.go#L42) |
| GET | /api/feed/travel/me/trips | [travel_routes.go:56](../../backend/cmd/feed/travel_routes.go#L56) |
| GET | /api/feed/travel/me/trips/{id}/balances | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| GET | /api/feed/travel/me/trips/{id}/documents | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| GET | /api/feed/travel/me/trips/{id}/documents/{documentId} | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| GET | /api/feed/travel/me/trips/{id}/documents/{documentId}/file | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| GET | /api/feed/travel/me/trips/{id}/expenses | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| GET | /api/feed/travel/me/trips/{id}/expenses/{expenseId} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| GET | /api/feed/travel/me/trips/{id}/members | [travel_routes.go:35](../../backend/cmd/feed/travel_routes.go#L35) |
| GET | /api/feed/travel/me/trips/{id}/offline-package | [travel_routes.go:29](../../backend/cmd/feed/travel_routes.go#L29) |
| GET | /api/feed/travel/me/trips/{id}/packing | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| GET | /api/feed/travel/me/trips/{id}/recaps | [travel_routes.go:34](../../backend/cmd/feed/travel_routes.go#L34) |
| GET | /api/feed/travel/me/trips/{id}/settlements | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| GET | /api/feed/travel/me/trips/{id}/stages | [travel_routes.go:87](../../backend/cmd/feed/travel_routes.go#L87) |
| GET | /api/feed/travel/me/visited | [travel_routes.go:78](../../backend/cmd/feed/travel_routes.go#L78) |
| GET | /api/feed/travel/me/wishes | [travel_routes.go:74](../../backend/cmd/feed/travel_routes.go#L74) |
| GET | /api/feed/travel/passports/{username} | [travel_routes.go:54](../../backend/cmd/feed/travel_routes.go#L54) |
| GET | /api/feed/travel/passports/{username}/collections | [travel_routes.go:80](../../backend/cmd/feed/travel_routes.go#L80) |
| GET | /api/feed/travel/passports/{username}/collections/{id}/items | [travel_routes.go:82](../../backend/cmd/feed/travel_routes.go#L82) |
| GET | /api/feed/travel/passports/{username}/journal | [travel_routes.go:31](../../backend/cmd/feed/travel_routes.go#L31) |
| GET | /api/feed/travel/passports/{username}/social | [travel_routes.go:47](../../backend/cmd/feed/travel_routes.go#L47) |
| GET | /api/feed/travel/passports/{username}/trips | [travel_routes.go:55](../../backend/cmd/feed/travel_routes.go#L55) |
| GET | /api/feed/travel/shared/{username}/{id}/balances | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| GET | /api/feed/travel/shared/{username}/{id}/documents | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| GET | /api/feed/travel/shared/{username}/{id}/documents/{documentId} | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| GET | /api/feed/travel/shared/{username}/{id}/documents/{documentId}/file | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| GET | /api/feed/travel/shared/{username}/{id}/expenses | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| GET | /api/feed/travel/shared/{username}/{id}/expenses/{expenseId} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| GET | /api/feed/travel/shared/{username}/{id}/offline-package | [travel_routes.go:30](../../backend/cmd/feed/travel_routes.go#L30) |
| GET | /api/feed/travel/shared/{username}/{id}/packing | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| GET | /api/feed/travel/shared/{username}/{id}/settlements | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| GET | /api/feed/travel/shared/{username}/{id}/stages | [travel_routes.go:50](../../backend/cmd/feed/travel_routes.go#L50) |
| GET | /api/marketplace/cart | [marketplace.go:75](../../backend/cmd/feed/marketplace.go#L75) |
| GET | /api/marketplace/orders | [marketplace.go:92](../../backend/cmd/feed/marketplace.go#L92) |
| GET | /api/marketplace/orders/{id} | [marketplace.go:94](../../backend/cmd/feed/marketplace.go#L94) |
| GET | /api/marketplace/orders/seller | [marketplace.go:93](../../backend/cmd/feed/marketplace.go#L93) |
| GET | /api/marketplace/products | [marketplace.go:71](../../backend/cmd/feed/marketplace.go#L71) |
| GET | /api/marketplace/products/{id} | [marketplace.go:81](../../backend/cmd/feed/marketplace.go#L81) |
| GET | /api/marketplace/products/mine | [marketplace.go:72](../../backend/cmd/feed/marketplace.go#L72) |
| GET | /api/marketplace/sellers/{id} | [marketplace.go:82](../../backend/cmd/feed/marketplace.go#L82) |
| GET | /api/marketplace/sellers/{id}/products | [marketplace.go:83](../../backend/cmd/feed/marketplace.go#L83) |
| GET | /api/marketplace/sellers/{id}/reviews | [marketplace.go:84](../../backend/cmd/feed/marketplace.go#L84) |
| GET | /api/posts | [main.go:93](../../backend/cmd/feed/main.go#L93) |
| GET | /api/posts/{id} | [main.go:94](../../backend/cmd/feed/main.go#L94) |
| GET | /api/posts/{id}/comments | [main.go:122](../../backend/cmd/feed/main.go#L122) |
| GET | /api/posts/{id}/comments/{commentId}/reactions | [main.go:126](../../backend/cmd/feed/main.go#L126) |
| GET | /api/posts/{id}/insights | [main.go:96](../../backend/cmd/feed/main.go#L96) |
| GET | /api/posts/{id}/reactions | [main.go:121](../../backend/cmd/feed/main.go#L121) |
| GET | /api/stories | [main.go:129](../../backend/cmd/feed/main.go#L129) |
| GET | /api/stories/{id}/like | [main.go:137](../../backend/cmd/feed/main.go#L137) |
| GET | /api/stories/{id}/media | [main.go:133](../../backend/cmd/feed/main.go#L133) |
| GET | /api/stories/{id}/views | [main.go:141](../../backend/cmd/feed/main.go#L141) |
| GET | /api/stories/highlights | [main.go:142](../../backend/cmd/feed/main.go#L142) |
| GET | /api/stories/privacy/hidden-viewers | [main.go:130](../../backend/cmd/feed/main.go#L130) |
| GET | /api/stories/references | [main.go:134](../../backend/cmd/feed/main.go#L134) |
| PATCH | /api/feed/community/entry/{id} | [travel_community.go:41](../../backend/cmd/feed/travel_community.go#L41) |
| PATCH | /api/feed/events/{id} | [events.go:99](../../backend/cmd/feed/events.go#L99) |
| PATCH | /api/feed/moderation/appeals/{id} | [moderation_appeals.go:64](../../backend/cmd/feed/moderation_appeals.go#L64) |
| PATCH | /api/feed/moderation/reports/{id} | [main.go:105](../../backend/cmd/feed/main.go#L105) |
| PATCH | /api/feed/saved-collections/{id} | [saved_collections.go:38](../../backend/cmd/feed/saved_collections.go#L38) |
| PATCH | /api/marketplace/orders/{id}/review | [marketplace.go:87](../../backend/cmd/feed/marketplace.go#L87) |
| PATCH | /api/marketplace/products/{id} | [marketplace.go:89](../../backend/cmd/feed/marketplace.go#L89) |
| PATCH | /api/posts/{id} | [main.go:97](../../backend/cmd/feed/main.go#L97) |
| PATCH | /api/posts/{id}/comments/{commentId} | [main.go:100](../../backend/cmd/feed/main.go#L100) |
| POST | /api/feed/events | [events.go:96](../../backend/cmd/feed/events.go#L96) |
| POST | /api/feed/events/private | [events.go:97](../../backend/cmd/feed/events.go#L97) |
| POST | /api/feed/events/{id}/rsvp | [events.go:101](../../backend/cmd/feed/events.go#L101) |
| POST | /api/feed/mentions/{id}/hide | [main.go:116](../../backend/cmd/feed/main.go#L116) |
| POST | /api/feed/mentions/{id}/read | [main.go:114](../../backend/cmd/feed/main.go#L114) |
| POST | /api/feed/mentions/{id}/unread | [main.go:116](../../backend/cmd/feed/main.go#L116) |
| POST | /api/feed/mentions/read-all | [main.go:118](../../backend/cmd/feed/main.go#L118) |
| POST | /api/feed/moderation/decisions/{id}/appeal | [moderation_appeals.go:62](../../backend/cmd/feed/moderation_appeals.go#L62) |
| POST | /api/feed/notifications/{source}/{id}/read | [main.go:112](../../backend/cmd/feed/main.go#L112) |
| POST | /api/feed/notifications/read-all | [main.go:111](../../backend/cmd/feed/main.go#L111) |
| POST | /api/feed/reports | [main.go:102](../../backend/cmd/feed/main.go#L102) |
| POST | /api/feed/saved-collections | [saved_collections.go:37](../../backend/cmd/feed/saved_collections.go#L37) |
| POST | /api/feed/travel/me/memories | [travel_routes.go:67](../../backend/cmd/feed/travel_routes.go#L67) |
| POST | /api/feed/travel/me/trips/{id}/documents | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| POST | /api/feed/travel/me/trips/{id}/expenses | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| POST | /api/feed/travel/me/trips/{id}/settlements | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| POST | /api/feed/travel/me/trips/{id}/settlements/{settlementId}/cancel | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| POST | /api/feed/travel/me/trips/{id}/settlements/{settlementId}/confirm | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| POST | /api/feed/travel/shared/{username}/{id}/documents | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| POST | /api/feed/travel/shared/{username}/{id}/expenses | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| POST | /api/feed/travel/shared/{username}/{id}/settlements | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| POST | /api/feed/travel/shared/{username}/{id}/settlements/{settlementId}/cancel | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| POST | /api/feed/travel/shared/{username}/{id}/settlements/{settlementId}/confirm | [travel_settlements.go:83](../../backend/cmd/feed/travel_settlements.go#L83) |
| POST | /api/marketplace/orders | [marketplace.go:91](../../backend/cmd/feed/marketplace.go#L91) |
| POST | /api/marketplace/orders/{id}/reorder | [marketplace.go:88](../../backend/cmd/feed/marketplace.go#L88) |
| POST | /api/marketplace/orders/{id}/review | [marketplace.go:86](../../backend/cmd/feed/marketplace.go#L86) |
| POST | /api/marketplace/products | [marketplace.go:73](../../backend/cmd/feed/marketplace.go#L73) |
| POST | /api/marketplace/products/{id}/publish | [marketplace.go:74](../../backend/cmd/feed/marketplace.go#L74) |
| POST | /api/marketplace/products/{id}/unpublish | [marketplace.go:90](../../backend/cmd/feed/marketplace.go#L90) |
| POST | /api/posts | [main.go:109](../../backend/cmd/feed/main.go#L109) |
| POST | /api/posts/{id}/comments | [main.go:123](../../backend/cmd/feed/main.go#L123) |
| POST | /api/posts/{id}/like | [main.go:119](../../backend/cmd/feed/main.go#L119) |
| POST | /api/posts/{id}/reactions | [main.go:120](../../backend/cmd/feed/main.go#L120) |
| POST | /api/posts/{id}/repost | [main.go:106](../../backend/cmd/feed/main.go#L106) |
| POST | /api/posts/{id}/save | [main.go:99](../../backend/cmd/feed/main.go#L99) |
| POST | /api/posts/{id}/thread-parts | [main.go:107](../../backend/cmd/feed/main.go#L107) |
| POST | /api/posts/nearby | [main.go:84](../../backend/cmd/feed/main.go#L84) |
| POST | /api/stories | [main.go:135](../../backend/cmd/feed/main.go#L135) |
| PUT | /api/feed/community/entries/{client} | [travel_community.go:40](../../backend/cmd/feed/travel_community.go#L40) |
| PUT | /api/feed/community/entry/{id}/answer/{answer}/helpful | [travel_community.go:46](../../backend/cmd/feed/travel_community.go#L46) |
| PUT | /api/feed/community/entry/{id}/answers/{client} | [travel_community.go:44](../../backend/cmd/feed/travel_community.go#L44) |
| PUT | /api/feed/community/entry/{id}/join | [travel_community.go:48](../../backend/cmd/feed/travel_community.go#L48) |
| PUT | /api/feed/community/entry/{id}/members/{member} | [travel_community.go:51](../../backend/cmd/feed/travel_community.go#L51) |
| PUT | /api/feed/community/local-preference | [travel_community.go:54](../../backend/cmd/feed/travel_community.go#L54) |
| PUT | /api/feed/moderation/places/{id} | [places.go:40](../../backend/cmd/feed/places.go#L40) |
| PUT | /api/feed/places/{place}/feedback | [places.go:49](../../backend/cmd/feed/places.go#L49) |
| PUT | /api/feed/places/{place}/reviews/me | [places.go:43](../../backend/cmd/feed/places.go#L43) |
| PUT | /api/feed/places/{place}/save | [places.go:47](../../backend/cmd/feed/places.go#L47) |
| PUT | /api/feed/saved-collections/{id}/posts/{postId} | [saved_collections.go:40](../../backend/cmd/feed/saved_collections.go#L40) |
| PUT | /api/feed/topics/merge | [main.go:85](../../backend/cmd/feed/main.go#L85) |
| PUT | /api/feed/topics/onboarding | [main.go:88](../../backend/cmd/feed/main.go#L88) |
| PUT | /api/feed/topics/preference | [main.go:89](../../backend/cmd/feed/main.go#L89) |
| PUT | /api/feed/travel/me/appearance | [travel_routes.go:58](../../backend/cmd/feed/travel_routes.go#L58) |
| PUT | /api/feed/travel/me/collections/{id} | [travel_routes.go:83](../../backend/cmd/feed/travel_routes.go#L83) |
| PUT | /api/feed/travel/me/collections/{id}/items/{item} | [travel_routes.go:85](../../backend/cmd/feed/travel_routes.go#L85) |
| PUT | /api/feed/travel/me/import/{id} | [travel_routes.go:71](../../backend/cmd/feed/travel_routes.go#L71) |
| PUT | /api/feed/travel/me/invitations/{username}/{id} | [travel_routes.go:40](../../backend/cmd/feed/travel_routes.go#L40) |
| PUT | /api/feed/travel/me/journal/{id} | [travel_routes.go:32](../../backend/cmd/feed/travel_routes.go#L32) |
| PUT | /api/feed/travel/me/notes/{id} | [travel_routes.go:72](../../backend/cmd/feed/travel_routes.go#L72) |
| PUT | /api/feed/travel/me/photos/{slot} | [travel_routes.go:59](../../backend/cmd/feed/travel_routes.go#L59) |
| PUT | /api/feed/travel/me/pinned-badge | [travel_routes.go:61](../../backend/cmd/feed/travel_routes.go#L61) |
| PUT | /api/feed/travel/me/settings | [travel_routes.go:57](../../backend/cmd/feed/travel_routes.go#L57) |
| PUT | /api/feed/travel/me/social/draft | [travel_routes.go:46](../../backend/cmd/feed/travel_routes.go#L46) |
| PUT | /api/feed/travel/me/social/join-requests/{id}/{username} | [travel_routes.go:43](../../backend/cmd/feed/travel_routes.go#L43) |
| PUT | /api/feed/travel/me/social/poll | [travel_routes.go:44](../../backend/cmd/feed/travel_routes.go#L44) |
| PUT | /api/feed/travel/me/trips/{id} | [travel_routes.go:62](../../backend/cmd/feed/travel_routes.go#L62) |
| PUT | /api/feed/travel/me/trips/{id}/budgets/{currency} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| PUT | /api/feed/travel/me/trips/{id}/documents/{documentId} | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| PUT | /api/feed/travel/me/trips/{id}/expenses/{expenseId} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| PUT | /api/feed/travel/me/trips/{id}/members/{username} | [travel_routes.go:36](../../backend/cmd/feed/travel_routes.go#L36) |
| PUT | /api/feed/travel/me/trips/{id}/members/{username}/editor | [travel_routes.go:38](../../backend/cmd/feed/travel_routes.go#L38) |
| PUT | /api/feed/travel/me/trips/{id}/packing/{itemId} | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| PUT | /api/feed/travel/me/trips/{id}/packing/order | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| PUT | /api/feed/travel/me/trips/{id}/places/{place} | [travel_routes.go:64](../../backend/cmd/feed/travel_routes.go#L64) |
| PUT | /api/feed/travel/me/trips/{id}/stages/{item} | [travel_routes.go:88](../../backend/cmd/feed/travel_routes.go#L88) |
| PUT | /api/feed/travel/me/trips/{id}/stages/order | [travel_routes.go:90](../../backend/cmd/feed/travel_routes.go#L90) |
| PUT | /api/feed/travel/me/wishes/{code} | [travel_routes.go:75](../../backend/cmd/feed/travel_routes.go#L75) |
| PUT | /api/feed/travel/passports/{username}/social/join | [travel_routes.go:48](../../backend/cmd/feed/travel_routes.go#L48) |
| PUT | /api/feed/travel/passports/{username}/social/vote | [travel_routes.go:49](../../backend/cmd/feed/travel_routes.go#L49) |
| PUT | /api/feed/travel/shared/{username}/{id}/budgets/{currency} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| PUT | /api/feed/travel/shared/{username}/{id}/documents/{documentId} | [travel_documents.go:61](../../backend/cmd/feed/travel_documents.go#L61) |
| PUT | /api/feed/travel/shared/{username}/{id}/expenses/{expenseId} | [travel_expenses.go:144](../../backend/cmd/feed/travel_expenses.go#L144) |
| PUT | /api/feed/travel/shared/{username}/{id}/packing/{itemId} | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| PUT | /api/feed/travel/shared/{username}/{id}/packing/order | [travel_packing.go:38](../../backend/cmd/feed/travel_packing.go#L38) |
| PUT | /api/feed/travel/shared/{username}/{id}/stages/{item} | [travel_routes.go:51](../../backend/cmd/feed/travel_routes.go#L51) |
| PUT | /api/feed/travel/shared/{username}/{id}/stages/order | [travel_routes.go:53](../../backend/cmd/feed/travel_routes.go#L53) |
| PUT | /api/marketplace/cart/{id} | [marketplace.go:76](../../backend/cmd/feed/marketplace.go#L76) |
| PUT | /api/marketplace/orders/{id}/status | [marketplace.go:95](../../backend/cmd/feed/marketplace.go#L95) |
| PUT | /api/marketplace/sellers/me/introduction | [marketplace.go:85](../../backend/cmd/feed/marketplace.go#L85) |
| PUT | /api/posts/{id}/archive | [main.go:125](../../backend/cmd/feed/main.go#L125) |
| PUT | /api/posts/{id}/comments/{commentId}/like | [main.go:127](../../backend/cmd/feed/main.go#L127) |
| PUT | /api/posts/{id}/comments/settings | [main.go:124](../../backend/cmd/feed/main.go#L124) |
| PUT | /api/posts/{id}/view | [main.go:95](../../backend/cmd/feed/main.go#L95) |
| PUT | /api/stories/{id}/highlight | [main.go:143](../../backend/cmd/feed/main.go#L143) |
| PUT | /api/stories/{id}/like | [main.go:138](../../backend/cmd/feed/main.go#L138) |
| PUT | /api/stories/{id}/view | [main.go:140](../../backend/cmd/feed/main.go#L140) |
| PUT | /api/stories/privacy/hidden-viewers | [main.go:131](../../backend/cmd/feed/main.go#L131) |

### gateway (1)

| Method | Path | Source |
|---|---|---|
| GET | /api/health | [main.go:41](../../backend/cmd/gateway/main.go#L41) |

### translate (8)

| Method | Path | Source |
|---|---|---|
| DELETE | /api/translate/history | [translation_history.go:38](../../backend/cmd/translate/translation_history.go#L38) |
| DELETE | /api/translate/history/{id} | [translation_history.go:37](../../backend/cmd/translate/translation_history.go#L37) |
| GET | /api/translate/history | [translation_history.go:33](../../backend/cmd/translate/translation_history.go#L33) |
| GET | /api/translate/history/settings | [translation_history.go:34](../../backend/cmd/translate/translation_history.go#L34) |
| PATCH | /api/translate/history/{id}/favorite | [translation_history.go:36](../../backend/cmd/translate/translation_history.go#L36) |
| POST | /api/i18n/bundle | [main.go:103](../../backend/cmd/translate/main.go#L103) |
| POST | /api/translate | [main.go:102](../../backend/cmd/translate/main.go#L102) |
| PUT | /api/translate/history/settings | [translation_history.go:35](../../backend/cmd/translate/translation_history.go#L35) |

See the [baseline change log](../00-governance/BASELINE_AND_CHANGE_CONTROL.md).

## Verification and limitations

Run `node scripts/check-openapi-routes.mjs` and `node docs/03-interfaces/verify-inventory.cjs` from the repository root. Check the [contract policy](CONTRACT_GOVERNANCE.md) before relying on a schema. Runtime verification: NOT RUN.

## Change history

- 1.2.1 (2026-12-31) — Recorded private event route and current OpenAPI inventory counts on the merged draft; runtime acceptance unchanged.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.1.0 (2026-11-19) — Classified OpenAPI coverage as a route inventory.
- 1.0.0 (2026-11-19) — Aligned the content and reconciled it with the baseline.
