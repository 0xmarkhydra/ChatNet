---
document_id: API-CAT-001
title: ChatNet HTTP API Catalog
version: 1.2.0
status: Draft
owner: Backend Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: OpenAPI Specification 3.2.1; IETF RFC 9110
---

# ChatNet HTTP API Catalog

## Tóm tắt

Tra method và path theo dịch vụ. Khai báo route không xác nhận quyền, availability hay schema. Những thao tác đã đối chiếu tới phản hồi được ghi trong OpenAPI giới hạn.

## Phạm vi và nguồn

Level A: 219 thao tác HTTP qua Gateway. [OpenAPI](openapi.json) đặc tả ba thao tác đã kiểm tới handler; 216 thao tác còn lại chỉ kiểm kê đăng ký và nguồn, không suy ra schema, mã trạng thái hoặc yêu cầu xác thực. Tất cả 218 thao tác upstream khớp đường dẫn proxy trong [Gateway](../../backend/cmd/gateway/main.go).

## Auth (21)

| Method | Path | Source |
|---|---|---|
| GET | /api/auth/e2ee/devices | [auth/main.go](../../backend/cmd/auth/main.go) |
| GET | /api/auth/e2ee/users/{userId}/devices | [auth/main.go](../../backend/cmd/auth/main.go) |
| GET | /api/auth/me | [auth/main.go](../../backend/cmd/auth/main.go) |
| GET | /api/auth/session/status | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/e2ee/challenge | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/e2ee/devices | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/e2ee/devices/{deviceId}/revoke | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/e2ee/key-packages | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/e2ee/key-packages/claim | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/email/resend | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/email/start | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/email/verify | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/login | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/logout | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/refresh | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/register/resend | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/register/start | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/register/verify | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/sessions/list | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/sessions/revoke | [auth/main.go](../../backend/cmd/auth/main.go) |
| POST | /api/auth/sessions/revoke-others | [auth/main.go](../../backend/cmd/auth/main.go) |

## Chat (119)

| Method | Path | Source |
|---|---|---|
| DELETE | /api/chat/quick-replies/{key} | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversation-categories/{categoryId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversations/{id}/activities/{activityId}/pin | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversations/{id}/channels/{channelId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversations/{id}/history | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversations/{id}/invites/{inviteId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversations/{id}/members/{userId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversations/{id}/pin | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/conversations/{id}/scheduled-messages/{scheduleId} | [chat/scheduled_messages_http.go](../../backend/cmd/chat/scheduled_messages_http.go) |
| DELETE | /api/friends/{id} | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/messages/{id} | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/messages/{id}/pin | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/profile/note | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/push/subscription | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/users/{id}/block | [chat/main.go](../../backend/cmd/chat/main.go) |
| DELETE | /api/users/nearby | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/chat/quick-replies | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/chat/search | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/contacts | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/contacts/{id}/common-groups | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversation-categories | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/activities | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/admin-audit | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/avatar | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/channels | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/channels/{channelId}/avatar | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/channels/{channelId}/notifications | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/community | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/e2ee/consents | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/e2ee/events | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/e2ee/status | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/group-settings | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/invites | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/join-requests | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/members | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/messages | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/notification-settings | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/pins | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/{id}/scheduled-messages | [chat/scheduled_messages_http.go](../../backend/cmd/chat/scheduled_messages_http.go) |
| GET | /api/conversations/{id}/shared | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/memberships | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/conversations/unread | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/events | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/friends | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/friends/requests | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/group-invites/{token} | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/groups/public | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/link-preview | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/media/chat/{id} | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/messages/{id}/reactions | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/preferences | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/preferences/translation | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/privacy | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/profile | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/profile/note | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/push/config | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/users/{username}/avatar | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/users/{username}/cover | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/users/{username}/note | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/users/{username}/profile | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/users/blocked | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/users/search | [chat/main.go](../../backend/cmd/chat/main.go) |
| GET | /api/users/suggestions | [chat/main.go](../../backend/cmd/chat/main.go) |
| PATCH | /api/conversations/{id} | [chat/main.go](../../backend/cmd/chat/main.go) |
| PATCH | /api/conversations/{id}/channels/{channelId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| PATCH | /api/conversations/{id}/community | [chat/main.go](../../backend/cmd/chat/main.go) |
| PATCH | /api/conversations/{id}/group-settings | [chat/main.go](../../backend/cmd/chat/main.go) |
| PATCH | /api/conversations/{id}/members/{userId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| PATCH | /api/conversations/{id}/scheduled-messages/{scheduleId} | [chat/scheduled_messages_http.go](../../backend/cmd/chat/scheduled_messages_http.go) |
| PATCH | /api/messages/{id} | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/chat/stickers/create | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversation-categories | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/activities | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/activities/{activityId}/vote | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/channel-read | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/channels | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/e2ee/bootstrap | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/e2ee/consents | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/e2ee/events | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/invites | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/join-requests/{requestId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/members | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/messages | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/read | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/{id}/scheduled-messages | [chat/scheduled_messages_http.go](../../backend/cmd/chat/scheduled_messages_http.go) |
| POST | /api/conversations/direct | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/conversations/groups | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/friends/{id} | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/friends/{id}/accept | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/group-invites/{token}/join | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/groups/{id}/join | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/media/presign | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/messages/{id}/reactions | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/profile/note | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/push/subscription | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/push/test | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/users/{id}/block | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/users/{id}/report | [chat/main.go](../../backend/cmd/chat/main.go) |
| POST | /api/users/nearby | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/chat/quick-replies/{key} | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/contacts/{id} | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversation-categories/{categoryId} | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/activities/{activityId}/pin | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/avatar | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/category | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/channels/{channelId}/avatar | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/channels/{channelId}/notifications | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/notification-settings | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/pin | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/read-state | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/conversations/{id}/wallpaper | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/media/relay | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/messages/{id}/pin | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/preferences | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/preferences/translation | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/privacy | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/profile | [chat/main.go](../../backend/cmd/chat/main.go) |
| PUT | /api/profile/media | [chat/main.go](../../backend/cmd/chat/main.go) |

## Feed (56)

| Method | Path | Source |
|---|---|---|
| DELETE | /api/feed/travel/me/trips/{id} | [feed/travel_routes.go](../../backend/cmd/feed/travel_routes.go) |
| DELETE | /api/marketplace/cart/{id} | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| DELETE | /api/posts/{id} | [feed/main.go](../../backend/cmd/feed/main.go) |
| DELETE | /api/posts/{id}/comments/{commentId} | [feed/main.go](../../backend/cmd/feed/main.go) |
| DELETE | /api/posts/{id}/comments/{commentId}/like | [feed/main.go](../../backend/cmd/feed/main.go) |
| DELETE | /api/posts/{id}/repost | [feed/main.go](../../backend/cmd/feed/main.go) |
| DELETE | /api/stories/{id} | [feed/main.go](../../backend/cmd/feed/main.go) |
| DELETE | /api/stories/{id}/highlight | [feed/main.go](../../backend/cmd/feed/main.go) |
| DELETE | /api/stories/{id}/like | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/feed/mentions | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/feed/moderation/me | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/feed/moderation/reports | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/feed/topics | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/feed/travel/catalog | [feed/travel_routes.go](../../backend/cmd/feed/travel_routes.go) |
| GET | /api/feed/travel/passports/{username} | [feed/travel_routes.go](../../backend/cmd/feed/travel_routes.go) |
| GET | /api/feed/travel/passports/{username}/trips | [feed/travel_routes.go](../../backend/cmd/feed/travel_routes.go) |
| GET | /api/marketplace/cart | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| GET | /api/marketplace/orders | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| GET | /api/marketplace/products | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| GET | /api/marketplace/products/mine | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| GET | /api/posts | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/posts/{id} | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/posts/{id}/comments | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/posts/{id}/comments/{commentId}/reactions | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/posts/{id}/reactions | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/stories | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/stories/{id}/like | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/stories/{id}/views | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/stories/highlights | [feed/main.go](../../backend/cmd/feed/main.go) |
| GET | /api/stories/references | [feed/main.go](../../backend/cmd/feed/main.go) |
| PATCH | /api/feed/moderation/reports/{id} | [feed/main.go](../../backend/cmd/feed/main.go) |
| PATCH | /api/posts/{id} | [feed/main.go](../../backend/cmd/feed/main.go) |
| PATCH | /api/posts/{id}/comments/{commentId} | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/feed/mentions/{id}/hide | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/feed/mentions/{id}/read | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/feed/mentions/{id}/unread | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/feed/mentions/read-all | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/feed/reports | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/marketplace/orders | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| POST | /api/marketplace/products | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| POST | /api/marketplace/products/{id}/publish | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| POST | /api/posts | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/posts/{id}/comments | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/posts/{id}/like | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/posts/{id}/reactions | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/posts/{id}/repost | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/posts/{id}/save | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/posts/nearby | [feed/main.go](../../backend/cmd/feed/main.go) |
| POST | /api/stories | [feed/main.go](../../backend/cmd/feed/main.go) |
| PUT | /api/feed/travel/me/settings | [feed/travel_routes.go](../../backend/cmd/feed/travel_routes.go) |
| PUT | /api/feed/travel/me/trips/{id} | [feed/travel_routes.go](../../backend/cmd/feed/travel_routes.go) |
| PUT | /api/marketplace/cart/{id} | [feed/marketplace.go](../../backend/cmd/feed/marketplace.go) |
| PUT | /api/posts/{id}/comments/{commentId}/like | [feed/main.go](../../backend/cmd/feed/main.go) |
| PUT | /api/stories/{id}/highlight | [feed/main.go](../../backend/cmd/feed/main.go) |
| PUT | /api/stories/{id}/like | [feed/main.go](../../backend/cmd/feed/main.go) |
| PUT | /api/stories/{id}/view | [feed/main.go](../../backend/cmd/feed/main.go) |

## Call (20)

| Method | Path | Source |
|---|---|---|
| GET | /api/calls/{id} | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/{id}/e2ee/envelope | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/{id}/e2ee/public-keys | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/{id}/participants | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/{id}/translation-consent | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/{id}/translation-stream | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/current | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/history | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/interpretation/stream | [call/main.go](../../backend/cmd/call/main.go) |
| GET | /api/calls/translation/languages | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/decline | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/e2ee/envelopes | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/e2ee/public-key | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/end | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/join | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/leave | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/translation-consent | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/{id}/translation-session | [call/main.go](../../backend/cmd/call/main.go) |
| POST | /api/calls/interpretation/session | [call/main.go](../../backend/cmd/call/main.go) |

## Translation (2)

| Method | Path | Source |
|---|---|---|
| POST | /api/i18n/bundle | [translate/main.go](../../backend/cmd/translate/main.go) |
| POST | /api/translate | [translate/main.go](../../backend/cmd/translate/main.go) |

## Gateway (1)

| Method | Path | Source |
|---|---|---|
| GET | /api/health | [gateway/main.go](../../backend/cmd/gateway/main.go) |

## Ngoài phạm vi OpenAPI

| Dịch vụ | Method | Path | Nguồn |
|---|---|---|---|
| Auth | GET | /health | [auth/main.go](../../backend/cmd/auth/main.go) |
| Call | GET | /health | [call/main.go](../../backend/cmd/call/main.go) |
| Chat | GET | /health | [chat/main.go](../../backend/cmd/chat/main.go) |
| Feed | GET | /health | [feed/main.go](../../backend/cmd/feed/main.go) |
| Gateway | GET | /__chatnet_copy_image | [gateway/main.go](../../backend/cmd/gateway/main.go) |
| Translation | GET | /health | [translate/main.go](../../backend/cmd/translate/main.go) |
| Translation | GET | /health/provider | [translate/main.go](../../backend/cmd/translate/main.go) |

SPA fallback, HEAD do ServeMux phát sinh, CORS preflight và khung WebSocket không thuộc kiểm kê thao tác đăng ký. Đăng ký không có wrapper auth không chứng minh endpoint public: xem kiểm tra trong handler (capability media, ticket Call) và [danh mục lỗi](ERROR_CATALOG.md).

## Lịch sử thay đổi

- 1.2.0 (2026-12-15) — Đối chiếu toàn bộ route public với Gateway và các dịch vụ.
- 1.1.0 (2026-11-19) — Cập nhật trạng thái OpenAPI sang bản kiểm kê route.
- 1.0.0 (2026-11-19) — Chuẩn hóa nội dung và đối chiếu baseline.
