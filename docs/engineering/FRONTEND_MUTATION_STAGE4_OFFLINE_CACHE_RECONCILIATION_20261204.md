# Chặng 4 — Offline-first Cache Synchronization & Server Reconciliation

**Ngày:** 2026-12-04
**Worktree:** `refactor/frontend-mutation-foundation`, cập nhật `origin/main` sau PR #410.
**Phạm vi:** Frontend React/PWA, shared cache read coordinator + Marketplace read-only catalog adapter. Không thay API hoặc contract backend, Chat/MLS/E2EE, WebRTC, auth, Flutter.

## 1. Nguyên tắc

- **Read-only revalidation khi kết nối lại.** `online`, `visibilitychange`, và account-scoped `storage` event có thể khởi động GET lấy dữ liệu authoritative; **không tự phát lại write** từ Persistent Queue của Chặng 3.
- **Latest-wins:** mỗi lần revalidate tạo revision; `AbortController` yêu cầu hủy GET cũ. Dù transport không tôn trọng abort, kết quả cũ không thể commit nếu revision đã thay đổi.
- **Session-scoped:** kết quả chỉ commit khi session/account còn hiệu lực; dispose dừng callback. `storage` key phải khớp account chính xác (`25` không khớp `251`).
- **Mutation-first:** khi có mutation, invalidation hủy hiệu lực mọi read cũ; các event revalidation được trì hoãn đến lúc mutation hoàn tất. Không khóa tương tác UI do GET đồng bộ.
- **Cache không phải ACK.** Offline snapshot chỉ dùng cho dữ liệu công khai đã kiểm duyệt schema; không xác nhận một checkout/create/toggle đã commit khi backend không phản hồi.

## 2. Các file chính

- `frontend/src/shared/lib/cacheSynchronization.ts`: `createCacheSynchronizer`, `attachCacheRevalidation`. API `synchronize`, `requestRevalidation`, `invalidate`, `beginMutation`/release và `dispose`. Nhận callback GET/validate/apply do feature sở hữu.
- `frontend/src/features/discover/utils/marketplaceCatalogCache.ts`: snapshot **read-only**, account scoped, 24h TTL, tối đa 200 sản phẩm và 150 KB. Chỉ lưu `id, sellerId, title, description, priceAmount, priceUnit, stock, status=published`. Không lưu cart, orders, drafts, thông tin thanh toán, cookies/tokens, dữ liệu nhắn tin.
- `Marketplace.tsx`: online/tab-visible/storage revalidation qua `createCacheSynchronizer`. GET Marketplace luôn có `cache: 'no-store'`; session + readRevision + abort guard. Mutation làm mất hiệu lực GET cũ. Sau API GET thành công lưu snapshot public và bỏ stale indicator; khi GET lỗi có thể hiển thị snapshot cũ với thông báo rõ ràng.
- `frontend/src/shared/i18n/locales/{vi,en,zh,ja,ko}/discover.ts`: bổ sung thông báo dữ liệu công khai được lấy từ cache và có thể hết hạn.
- `frontend/src/shared/lib/cacheSynchronization.test.ts`, `frontend/src/features/discover/utils/marketplaceCatalogCache.test.ts`, `frontend/src/features/discover/components/Marketplace.test.tsx`: test unit và integration cho logic.

## 3. Test matrix

| Tình huống | Expected |
|---|---|
| GET đồng thời do online/visible | Hợp nhất request, commit 1 snapshot |
| GET cũ trả sau GET mới; transport không abort | Bỏ kết quả cũ, chỉ dùng kết quả mới |
| A → B → A, unmount/remount | Không dùng dữ liệu riêng tư tài khoản khác, bỏ callback phiên trước |
| Mutation đang pending, nhận online/storage | Đợi mutation kết thúc mới đọc lại |
| API GET thất bại | Không xóa cache tốt hiện tại, báo lỗi chính xác |
| Public catalog offline sau reload | Đọc bản cache hợp lệ trong TTL, hiện cảnh báo dữ liệu cũ |
| GET thành công sau offline | Dùng catalog mới từ server, bỏ stale banner |
| Storage event account 25 vs account 251 | Bỏ event tài khoản khác |
| Tab khác thay đổi queue account hiện tại | Cập nhật Pending count + GET, không POST |
| Cache bẩn/quá hạn/sai account/vượt giới hạn | Fail closed, không deserialize làm dữ liệu đáng tin |
| Cache contains arbitrary private fields | Loại bỏ tất cả trường không thuộc allowlist trước khi ghi |
| Offline queue bị mất ACK | Vẫn giữ key, **không tự replay** |

## 4. Những phần chưa hoàn thành/không cam kết

- Chỉ **public Marketplace catalog** có offline snapshot bền vững. Cart/orders không cache xuống trình duyệt để tránh lộ dữ liệu riêng tư.
- Chưa có durable offline cache/adapters cho toàn bộ Feed, Profile, Contacts, Notifications, Flutter. Chặng này tạo nền tảng reusable nhưng chưa tuyên bố toàn ứng dụng Offline-first Production-ready.
- Không tự replay POST create Post/Comment/Story/Quote hoặc toggle, và không tham gia vào Chat/MLS/E2EE outbox.
- Không có backend order-status-by-idempotency-key, server revision/ETag/CAS; không thể khẳng định exactly-once xuyên nhiều thiết bị hoặc xử lý tất cả xung đột.
- Browser E2E dưới mạng thật (Offline/Slow 3G, tắt tab, Web Locks đa tab) phải kiểm tra trên staging; không đặt đơn thật trên production để test.
- TTL 24h chỉ giới hạn thời gian hiển thị catalog cũ; không bảo đảm giá/stock chính xác.

## 5. QA thủ công trước khi merge

1. Dùng staging hoặc mock test: truy cập Marketplace và tải public catalog. Tắt mạng, reload tab: bản cũ vẫn hiển thị với nhãn có thể hết hạn; **không** hiển thị cart/order private cũ từ localStorage.
2. Bật mạng: chỉ GET `/api/marketplace/products`, `/cart`, `/orders`, `/products/mine`; UI bỏ stale banner sau khi các GET thành công. Không auto POST Checkout.
3. Cố ý chặn một request GET rồi bật Online. Cho request mới hoàn tất trước response cũ; xác nhận dữ liệu cũ không ghi đè.
4. Tab A tạo Pending Checkout ở staging, tab B quan sát Pending/refresh; chuyển tài khoản và kiểm tra cách ly queue/cache.
5. Thử storage disabled/quota error; cache public có thể không được lưu, nhưng request live phải tiếp tục và checkout chỉ gửi khi durable journal ghi được.

## 6. Quality gates

Các mốc PASS dưới đây chỉ ghi theo log hiện thực thi trong Chặng 4, không thay thế E2E thủ công:

- **Unit tests toàn frontend: 1.178/1.178 PASS** (294/294 files), sau khi bổ sung cache coordinator, public catalog và Marketplace integration.
- **Lint + i18n: PASS**, 0 Rules of React findings, 1.870 keys/locale × 5, 0 missing/invalid.
- **Architecture PASS** (1.012 files), **Feed API Contract PASS**, **Tailwind policy 7/7 PASS**.
- **Production build PASS** (TypeScript + Vite). Có cảnh báo không chặn về kích thước chunk và dynamic/static import từ thư viện MLS sẵn có.

**Mức độ hoàn thành:** Read-only revalidation + public catalog offline fallback đã triển khai cho Web Marketplace, shared framework có thể áp dụng ở feature khác sau khi kiểm tra ownership/cache privacy. Chưa phải Offline-first toàn ứng dụng.