# Chặng 5 — Recovery UX & Race/Concurrency Hardening

**Ngày:** 2026-12-04
**Branch/worktree:** `refactor/frontend-mutation-foundation` trên `origin/main` đã có PR #410.
**Điều kiện:** giữ nguyên các thay đổi Chặng 4 đang phát triển trong worktree; không commit, push, tạo PR hoặc merge nếu chưa được yêu cầu.

## Mục tiêu và giới hạn

Chặng này gia cố các tình huống cạnh tranh và phục hồi thao tác Checkout Pending đã có từ Chặng 3–4, **không** mở rộng auto-replay sang những endpoint backend chưa bảo đảm idempotency.

- `frontend/src/shared/lib/checkoutExecutionLock.ts`: khóa toàn bộ quá trình tạo intent + lưu journal + gọi POST Checkout, thay vì chỉ khóa network request. Same-document lock theo `buyerId:sellerId` chặn nhiều component cùng chạy. Browser Web Locks, nếu hỗ trợ, phối hợp thứ tự giữa các tab.
- `frontend/src/shared/lib/persistentMutationQueue.ts`: thêm seller lock **giữa những queue instance khác nhau trong cùng document**. Giữ lock cả khi journal chuẩn bị `unconfirmed`; `finally` giải phóng ngay cả khi storage quota hoặc request thất bại. Cho phép các seller khác độc lập.
- `Marketplace.tsx`: hiển thị nút **Kiểm tra đơn hàng** bên cạnh Pending count. Nút chỉ mở mục Đơn hàng và tải lại GET; **không** gửi lại Checkout, không xóa journal, không diễn giải danh sách đơn như một ACK cho idempotency key. Retry write vẫn phải do người dùng bấm Checkout sau khi xác minh cùng cart/key.
- Bản dịch vi/en/zh/ja/ko cho action.

## Bộ tình huống kiểm thử

| Tình huống | Hành vi mong đợi |
|---|---|
| 2 component, cùng buyer/seller, cùng tab | Chỉ 1 execution trong thời gian pending; thao tác thứ hai từ chối |
| 2 `createPersistentMutationQueue()` với cùng buyer/seller/key | Chỉ 1 HTTP request |
| Hai seller hoặc hai buyer khác nhau | Không khóa lẫn nhau |
| Browser hỗ trợ `navigator.locks` | Yêu cầu Web Lock tên `chatnet:checkout:<buyer>:<seller>` trước khi sinh intent và gửi |
| Storage quota error trước network | Không gửi request; lock được giải phóng để thử lại |
| Lost ACK hoặc thay account trong khi gửi | Giữ journal `unconfirmed`; không auto retry |
| Pending → Kiểm tra đơn hàng | Chỉ GET và điều hướng tới Orders; không POST |
| Offline reload / online reconnect | Chặng 4 chỉ GET/cache revalidation, không gửi queued write |
| Khôi phục Checkout sau sessionStorage reset | Giữ key cùng seller/cart dựa vào journal localStorage |
| Multiple tab không hỗ trợ Web Locks | **Không có bảo đảm exactly-once xuyên tab**; cần staging E2E và server contract |

## Nguyên tắc an toàn

1. Backend Marketplace Checkout bảo đảm key duy nhất theo buyer; không suy luận các API post/comment/story cũng idempotent.
2. Không lưu token, nội dung Chat/MLS, dữ liệu thanh toán hoặc giỏ riêng tư trong public catalog cache.
3. Không áp đặt generic queue vào Chat E2EE / WebRTC, không sửa backend API.
4. **Lệnh GET orders không xác minh được idempotency key** nếu backend chưa trả key tương ứng. Do đó nút Review không tự xóa Pending và không khẳng định order đã thành công.
5. Không coi `navigator.onLine` là chứng minh server reachable. Khi POST timeout/503 hoặc ACK không hợp lệ, giữ trạng thái Unconfirmed.
6. Không thêm CSS mới; dùng Tailwind và i18n locale.

## Gates / Release status

- [x] Targeted tests cho khóa đa instance, quota, browser-lock delegation và Pending review.
- [x] **Full frontend unit suite: 1.184/1.184 PASS**, 295/295 files.
- [x] **Production build + TypeScript PASS**; Vite có warning non-blocking về kích thước bundle và dynamic/static import MLS sẵn có.
- [x] **Lint PASS** (0 React findings); **i18n PASS** (1.871 keys x 5 locale, 0 missing/invalid).
- [x] **Architecture PASS** (1.014 files, 0 baseline/legacy), **Feed API Contract PASS**, **Tailwind Policy 7/7 PASS**.
- [x] `git diff --check` PASS (đối với tracked patch của worktree).
- [ ] E2E offline/Slow 3G/reload/crash/multi-tab thật trên staging: **chưa thực hiện**.
- [ ] E2E Flutter: **ngoài phạm vi web frontend chặng này**.

**Kết luận giới hạn:** Chặng 5 xử lý thêm concurrency cùng trang và UX kiểm tra Pending, nhưng không thể tuyên bố toàn ứng dụng Offline-first production-ready hoặc exactly-once đa tab trên mọi trình duyệt nếu chưa xác minh backend và E2E.