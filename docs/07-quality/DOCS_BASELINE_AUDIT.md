---
document_id: QA-DOC-BASE-001
title: Đối chiếu tài liệu ChatNet tại 16071abb
version: 1.0.0
status: Draft
owner: Build and Quality Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "ChatNet Document Control and Contract Governance"
---

# Đối chiếu tài liệu ChatNet tại 16071abb

Đây là kiểm kê tĩnh của mã tại `16071abb`, không phải kết quả kiểm thử runtime, triển khai hoặc sức tải. Mốc tài liệu trước đợt này là `40c1f1b35958ee22c1278986bf82ff57520137a1`. Các khác biệt dưới đây đối chiếu tài liệu cũ với mã tại mốc mới.

| Phạm vi | Thiếu trước cập nhật | Thừa hoặc sai trước cập nhật | Nguồn kiểm |
|---|---|---|---|
| HTTP | OpenAPI thiếu 39 phương thức/đường dẫn; gồm Story, Feed topics, Travel Passport, lịch gửi tin, trả lời nhanh, contact common groups, interpretation và các thao tác feed/chat khác. | Không có operation cũ nào thừa trong phép so sánh OpenAPI; danh mục Gateway thiếu dòng định tuyến riêng cho link preview. 216 operation có mô tả kiểm kê tuyến, không có hợp đồng payload đã xác nhận. | [Mã service](../../backend/cmd), [Gateway](../../backend/cmd/gateway/main.go), [API](../03-interfaces/API_CATALOG.md), [OpenAPI](../03-interfaces/openapi.json) |
| Realtime và lỗi | Thiếu danh sách 18 giá trị `type` của frame `update`, trong đó có Feed notification và presence; thiếu Chat 416, Feed 410 và trường hợp Gateway 502/503 trong kiểm kê lỗi. | AsyncAPI cũ yêu cầu `conversationId` quá rộng. Sự kiện `presence.changed` chỉ mang `type`. Hai tên SSE frame không phải hai loại cập nhật nghiệp vụ. | [Chat SSE](../../backend/cmd/chat/main.go), [presence](../../backend/cmd/chat/presence.go), [Realtime](../03-interfaces/REALTIME_EVENT_CATALOG.md), [lỗi](../03-interfaces/ERROR_CATALOG.md) |
| Dữ liệu và backend | Thiếu các bước migration sau 015, lịch gửi tin áp dụng riêng, bảng receipt/ràng buộc chống lặp Feed, Travel Passport và chi tiết Story/topics. | Số bảng gốc cũ là 30, thực tế 31 tên khác nhau tại mốc mới. Không quét SQL trong thư mục legacy. `019` không nằm trong chuỗi migration chung; Chat áp dụng nó sau chuỗi chung. | [DDL gốc](../../backend/internal/database/schema.sql), [runner chung](../../backend/internal/database/migrate.go), [runner Chat](../../backend/internal/database/scheduled_messages.go), [migration](../04-backend/DATABASE_MIGRATIONS.md), [Feed](../04-backend/SOCIAL_FEED.md) |
| Travel Passport | Thiếu API, quyền xem và hai bảng settings/trips. | Thư mục [legacy](../../backend/migrations) không đổi so với mốc cũ; schema thực tế ở [028](../../backend/internal/database/migrations/028_travel_passport.sql). Ghi chú riêng tư, wishlist và tổng kết năm của PR #493 không thuộc baseline này. | [Travel routes](../../backend/cmd/feed/travel_routes.go), [Travel Passport](../04-backend/TRAVEL_PASSPORT.md) |
| Kiến trúc, security và client | Thiếu phân biệt Web outbox vs SSE, presence/reconnect, Flutter Web, ranh giới Call translation vs interpretation, và xử lý quyền/độ nhạy của metadata Travel. | Không suy ra E2EE mặc định, replay bền vững, quyền xem media từ khả năng upload hoặc parity giữa các client. | [Web realtime](../../frontend/src/app/hooks/useAppRealtime.ts), [outbox](../../frontend/src/features/chat/lib/chatOutbox.ts), [kiến trúc](../02-architecture/SYSTEM_ARCHITECTURE.md), [security](../06-security/SECURITY_OVERVIEW.md), [Flutter](../05-clients/MOBILE_FLUTTER.md) |
| Vận hành, chất lượng, sản phẩm | Thiếu workflow Flutter Web và mobile policy, biến runtime bổ sung, và khác biệt API origin React trong Compose với backend Nginx. | Mô tả cũ chỉ có hai workflow; không dùng health/CI khai báo để suy ra production đã đạt. Giữ nhận định còn đúng: Desktop CI tham chiếu script không có tại mốc này. | [Compose](../../docker-compose.yml), [workflows](../../.github/workflows), [môi trường](../08-operations/ENVIRONMENT_CONFIGURATION.md), [CI](CI_QUALITY_GATES.md), [trạng thái](../01-product/FEATURE_STATUS_REGISTER.md) |

## 39 thao tác HTTP thiếu trước cập nhật

```text
DELETE /api/chat/quick-replies/{key}
DELETE /api/conversations/{id}/scheduled-messages/{scheduleId}
DELETE /api/feed/travel/me/trips/{id}
DELETE /api/posts/{id}/comments/{commentId}/like
DELETE /api/posts/{id}/repost
DELETE /api/stories/{id}/highlight
DELETE /api/stories/{id}/like
GET /api/calls/interpretation/stream
GET /api/chat/quick-replies
GET /api/contacts/{id}/common-groups
GET /api/conversations/{id}/scheduled-messages
GET /api/feed/topics
GET /api/feed/travel/catalog
GET /api/feed/travel/passports/{username}
GET /api/feed/travel/passports/{username}/trips
GET /api/posts/{id}/comments
GET /api/posts/{id}/comments/{commentId}/reactions
GET /api/stories/highlights
GET /api/stories/references
GET /api/stories/{id}/like
GET /api/stories/{id}/views
PATCH /api/conversations/{id}/scheduled-messages/{scheduleId}
POST /api/calls/interpretation/session
POST /api/chat/stickers/create
POST /api/conversations/{id}/scheduled-messages
POST /api/feed/mentions/read-all
POST /api/feed/mentions/{id}/hide
POST /api/feed/mentions/{id}/unread
POST /api/posts/nearby
POST /api/posts/{id}/repost
PUT /api/chat/quick-replies/{key}
PUT /api/conversations/{id}/read-state
PUT /api/conversations/{id}/wallpaper
PUT /api/feed/travel/me/settings
PUT /api/feed/travel/me/trips/{id}
PUT /api/posts/{id}/comments/{commentId}/like
PUT /api/stories/{id}/highlight
PUT /api/stories/{id}/like
PUT /api/stories/{id}/view
```

## Kiểm tra lại

Tại repo root, chạy `node docs/03-interfaces/verify-inventory.cjs` với Node và Go có trong PATH. Phạm vi kiểm gồm:

- 219 operation công khai, 218 route chuyển tiếp qua Gateway, 18 giá trị `type` trong frame `update`, tên các frame và sáu kiểm kê mã HTTP theo service.
- 32 migration chung theo thứ tự gọi thực thi và một migration Chat riêng; 31 tên bảng gốc cộng 30 tên có thêm từ DDL migration.
- 12 package trực tiếp dưới `backend/internal` và 44 tên biến môi trường đọc qua lời gọi Go dạng literal được tài liệu đề cập.

Kết quả 0 sai lệch giới hạn trong tập được trích xuất và quy tắc khai báo ở trên. Không suy ra toàn bộ chữ ký handler, body, trạng thái trả qua wrapper, env được compose bằng tên động, sự kiện dạng dữ liệu ngoài nguồn hay quyền truy cập runtime. Mô tả API cấp A tách biệt với ba operation có schema đã đối chiếu tới handler.

Chạy thêm `jsonschema` với [schema OpenAPI 3.2](https://spec.openapis.org/oas/3.2/schema/2026-11-12) và [schema AsyncAPI 3.1.0](https://github.com/asyncapi/spec-json-schemas/blob/1ae5c69d7679f1925a20ab93fd2c7faeef0916cf/schemas/3.1.0-without-%24id.json), kiểm tra liên kết/metadata và `git diff --check`. Kết quả schema xác nhận cấu trúc tài liệu, không xác nhận mọi payload hoặc hành vi production.

## Lịch sử thay đổi

- 1.0.0 (2026-12-15) — Ghi chênh lệch, cách đối chiếu lại và phạm vi đảm bảo.
