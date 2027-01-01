# Chặng 6 — Network Resilience & Failure Recovery

**Ngày:** 2026-12-04
**Nhánh:** `refactor/frontend-mutation-foundation` (giữ cả thay đổi Chặng 4–5 chưa commit).
**Phạm vi:** React Web/PWA Checkout + shared read/queue coordinator. Không thêm mutation replay vào Chat, Feed tạo bài, Flutter hay backend.

## Implemented

- Marketplace Checkout: mọi lỗi sau `submitCheckoutExplicitly` (ngoại trừ offline chưa gửi) hiển thị rõ **chưa xác nhận**; không suy diễn một HTTP 500/timeout/lost ACK là thất bại chắc chắn. Có nút GET-only `Kiểm tra đơn hàng`; khi người dùng tự retry, đúng account/seller/cart/idempotency key được dùng lại.
- `persistentMutationQueue.test.ts`: fault injection cho server đã commit nhưng ACK thất lạc; ACK đến nhưng xóa journal thất bại; thao tác đã `unconfirmed` rồi chuyển offline; hai instance trên một document, quota, session switch, invalid ACK.
- `cacheSynchronization.ts`: `online`/ `storage` supersede GET trước đó khi cần; online burst cùng lý do được coalesce, không gây hàng loạt GET. `beginMutation` trì hoãn revalidation đến khi mọi mutation hoàn tất; abort/revision/session guard chặn response cũ.
- Thông báo `discover.checkoutUnconfirmed` dịch đủ `vi/en/zh/ja/ko`.

## Failure matrix và dự kiến hành vi

| Tình huống | Hành vi |
|---|---|
| Offline trước POST | Lưu `queued`, không gửi POST; Pending UI |
| Backend commit, mất HTTP ACK | Journal `unconfirmed`, không tự retry; explicit retry cùng key, backend có thể trả lại cùng order |
| Server trả ID không hợp lệ | Giữ `unconfirmed`, không báo thành công |
| Xóa journal thất bại sau ACK | Không báo thành công; lưu pending để chủ động retry |
| Quota/storage bị chặn trước request | Fail closed; không gửi request |
| Đổi tài khoản trong khi request đang pending | Không commit UI tài khoản mới; pending của account cũ còn |
| Sau lỗi mạng chuyển offline | Không thử lại POST trên sự kiện online/visible |
| Concurrent submit cùng account+seller | Lock chung ngăn gửi trùng trong cùng JS realm; Web Locks điều phối nhiều tab nếu được hỗ trợ |
| 100 online event khi GET pending | Coalesce thành một read cùng lý do |
| GET chậm trả sau mutation/new GET | Revision + AbortSignal ngăn ghi đè trạng thái mới |

## Boundary / lý do chưa auto-replay

Chỉ `POST /api/marketplace/orders` đã xác minh backend idempotency đủ để explicit retry cùng key. Toggle Save/Reaction chỉ GET authoritative, không retry POST. Không có đảm bảo exactly-once khi trình duyệt không hỗ trợ Web Locks hoặc ở nhiều thiết bị, do đó cần backend request-status endpoint, transaction/version semantics hoặc nền tảng coordination bổ sung.

## Verification

- Targeted unit/fault tests: PASS (xem log Vitest).
- Browser QA mock API: offline click tạo pending với **0 POST**, online không tự POST, click lại gửi 1 POST và xóa Pending; simulated lost ACK giữ Pending, review chỉ GET và explicit retry dùng nguyên key.
- QA này **không gọi backend production**. Không đánh đồng mocked-browser QA với kiểm thử mạng thật/đa tab/backend idempotency dưới tải.
