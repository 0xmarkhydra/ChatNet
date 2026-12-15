---
document_id: EVT-CAT-001
title: ChatNet Realtime Event Catalog
version: 1.1.1
status: Draft
owner: Backend Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "RFC 9110"
---

# ChatNet Realtime Event Catalog

## Tóm tắt

SSE giúp client nhận cập nhật nhanh nhưng Redis Pub/Sub không thay thế nguồn dữ liệu đọc lại. Sau reconnect, đồng bộ lại hội thoại và số chưa đọc. Đừng coi lỗi kết nối là bằng chứng phiên đã bị thu hồi.

## 1. Purpose

This document records realtime transport mechanisms identified in the current source baseline. It is a source-derived inventory, not yet a versioned event contract.

## 2. Chat Server-Sent Events

The Chat service exposes GET /api/events. The handler sets Content-Type to text/event-stream and writes an SSE event named update containing a JSON realtime payload. It also emits session-revoked with an empty JSON payload when the session is revoked or invalidated.

The table indexes source-emitted `type` values carried in the SSE `update` event. The `type` value is not the SSE event name. Push-only payloads such as `friend.request` and `group.member.added` are not included here.

| Giá trị type trong SSE update | Nguồn phát |
|---|---|
| call.created | [call/main.go](../../backend/cmd/call/main.go) |
| call.e2ee.key-request | [call/main.go](../../backend/cmd/call/main.go) |
| call.e2ee.updated | [call/main.go](../../backend/cmd/call/main.go) |
| call.ended | [call/main.go](../../backend/cmd/call/main.go) |
| call.updated | [call/main.go](../../backend/cmd/call/main.go), [call/revocations.go](../../backend/cmd/call/revocations.go) |
| category.updated | [chat/categories.go](../../backend/cmd/chat/categories.go) |
| conversation.created | [chat/main.go](../../backend/cmd/chat/main.go) |
| conversation.read | [chat/main.go](../../backend/cmd/chat/main.go), [chat/read_state.go](../../backend/cmd/chat/read_state.go) |
| conversation.removed | [chat/groups.go](../../backend/cmd/chat/groups.go) |
| conversation.updated | [chat/chat_wallpaper.go](../../backend/cmd/chat/chat_wallpaper.go), [chat/communities.go](../../backend/cmd/chat/communities.go), [chat/group_avatars.go](../../backend/cmd/chat/group_avatars.go), [chat/group_channel_settings.go](../../backend/cmd/chat/group_channel_settings.go), [chat/group_channels.go](../../backend/cmd/chat/group_channels.go), [chat/group_governance.go](../../backend/cmd/chat/group_governance.go), [chat/groups.go](../../backend/cmd/chat/groups.go), [chat/main.go](../../backend/cmd/chat/main.go), [chat/pins.go](../../backend/cmd/chat/pins.go), [chat/read_state.go](../../backend/cmd/chat/read_state.go) |
| feed.notification.updated | [chat/group_activities.go](../../backend/cmd/chat/group_activities.go), [feed/mentions.go](../../backend/cmd/feed/mentions.go) |
| friend.updated | [chat/friends.go](../../backend/cmd/chat/friends.go), [chat/moderation.go](../../backend/cmd/chat/moderation.go) |
| group.activity | [chat/group_activities.go](../../backend/cmd/chat/group_activities.go) |
| message | [chat/main.go](../../backend/cmd/chat/main.go), [chat/scheduled_messages_worker.go](../../backend/cmd/chat/scheduled_messages_worker.go) |
| message.updated | [chat/main.go](../../backend/cmd/chat/main.go) |
| pins.updated | [chat/main.go](../../backend/cmd/chat/main.go), [chat/pins.go](../../backend/cmd/chat/pins.go) |
| presence.changed | [chat/presence.go](../../backend/cmd/chat/presence.go) |
| privacy.updated | [chat/moderation.go](../../backend/cmd/chat/moderation.go) |

Presence thay đổi theo lease per-stream; chỉ bạn bè đã chấp nhận, không bị block mới nhận invalidation nếu người phát bật hiển thị online. payload presence.changed chỉ có type, không mang user ID hoặc conversationId. feed.notification.updated dùng conversationId = 0; client đọc lại nguồn thông báo.

The server may personalize message payloads for the receiving user before writing the generic SSE update event. Do not assume that every client receives identical message content or attachment visibility.

Trong [AsyncAPI](realtime.asyncapi.json), frame `update` có `presence.changed` chỉ chấp nhận trường `type`. Các giá trị đã quan sát khác bắt buộc có `conversationId`. Với giá trị `type` mới chưa nằm trong danh mục, schema không yêu cầu mã hội thoại; việc schema chấp nhận không chứng minh client đã xử lý tính năng đó.

## 3. Session lifecycle event

| SSE event name | Payload | Meaning |
|---|---|---|
| session-revoked | Empty JSON object | Client must treat the current session as invalid and re-authenticate or clear local state |

## 4. Other realtime channels

| Channel | Source evidence | Protocol |
|---|---|---|
| Call translation | GET /api/calls/{id}/translation-stream upgrades to WebSocket | WebSocket; one-time call-scoped ticket and consent checks |
| Redis Pub/Sub | Chat service publishes per-user channel data through Redis | Internal backend event transport |
| Push notifications | Chat/Call service calls OneSignal adapter | External push provider; not a realtime socket contract |

## 5. Security and delivery notes

- SSE authentication uses cached session middleware. The Web client uses native `EventSource` with a query bearer because it cannot attach an Authorization header. This is an active baseline path, not just legacy compatibility. Keep the token and URL out of access/debug logs.
- Chat message payloads are rechecked and personalized before forwarding. Other event types also rely on recipient selection by the publishing handler. Do not infer a uniform membership recheck for every event type.
- Redis Pub/Sub is an internal transport and does not by itself prove durable event delivery.
- The [Web realtime hook](../../frontend/src/app/hooks/useAppRealtime.ts) signals re-open and reconciles membership from the server. [Message history](../../frontend/src/features/chat/hooks/useMessageData.ts) listens for the signal to reload the active conversation. Clients must not depend on full replay of missed SSE data.
- Call translation WebSocket requires a short-lived one-time ticket, call-scoped identity, participant verification and active consent.
- No exactly-once delivery guarantee is established by this catalog.

## 6. Contract gaps

The following require further source extraction and tests:
- complete event payload schemas;
- ordering and replay/cursor guarantees;
- heartbeat and reconnect behavior;
- maximum event size and backpressure policy;
- event versioning and backward compatibility;
- duplicate delivery and missed-event recovery;
- behavior for multiple active devices and revoked sessions.

[AsyncAPI 3.1.0](realtime.asyncapi.json) mô tả envelope tối thiểu của `update` gồm trường Call được xác nhận ở baseline và payload rỗng của `session-revoked`, không thay thế kiểm thử tương thích. Handler `events` trong [Chat service](../../backend/cmd/chat/main.go) gửi SSE comment lúc kết nối và ping sau khoảng 20 giây trên tick 5 giây. Presence TTL là 45 giây. Các kết nối của cùng người dùng giữ lease riêng; việc đóng một stream không đồng nghĩa offline. Stream đóng khi không thể kiểm tra phiên, nhưng trường hợp lỗi hệ thống không phát `session-revoked`.

## Lịch sử thay đổi

- 1.1.1 (2026-12-15) — Làm rõ quy tắc payload cho presence, loại đã quan sát và loại chưa biết.

- 1.1.0 (2026-12-15) — Bổ sung sự kiện presence và Feed, quy tắc SSE và nguồn phát.
- 1.0.0 (2026-11-19) — Chuẩn hóa nội dung và đối chiếu baseline.
