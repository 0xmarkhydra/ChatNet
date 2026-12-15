# Chặng 3 — Shared Mutation Engine & Persistent Queue

**Cập nhật:** 2026-12-04
**Worktree:** `refactor/frontend-mutation-foundation` trên `origin/main` đã merge PR #409.
**Đối tượng:** Frontend React/PWA (không bao gồm ứng dụng Flutter). Không thay đổi API contract, Chat MLS/E2EE outbox, signaling hay backend.

## 1. Quyết định an toàn

**Không biến mọi POST/PATCH/DELETE thành hàng đợi có thể phát lại.** Chặng 2 xác minh chỉ có checkout của Marketplace có hợp đồng idempotency đủ rõ (`buyer_id + idempotency_key` enforced ở backend). Do đó engine dùng chung có ba luồng tách biệt:

1. **Optimistic UI:** `createMutationEngine().runOptimistic()` kế thừa lock/request/commit/rollback có scope từ `mutationCoordinator`; preview đồng bộ, rollback khi request thất bại trong cùng phiên.
2. **Server Reconciliation:** `createMutationEngine().reconcile()` sử dụng chính sách `reconcile-only` đã xác minh ở `mutationPolicy.ts`. Chỉ đọc authoritative GET từ callback, không lặp lại mutation toggle, không commit khi phiên cũ.
3. **Durable queue:** `createPersistentMutationQueue()` và facade `queueCheckout / submitCheckoutExplicitly`. Chỉ nhận `POST /api/marketplace/orders`, cùng account, seller, cart fingerprint và key hợp lệ. **Không tự POST khi browser mở lại hoặc mạng trở lại**; thao tác retry yêu cầu người dùng chủ động.

## 2. Hàng đợi persistent

Mỗi account có journal riêng `chatnet:mutation-queue:v1:<accountId>`. Bản ghi gồm `accountId`, `sellerId`, `idempotencyKey`, fingerprint định lượng của giỏ hàng, thời điểm, trạng thái (`queued` / `unconfirmed`), số lần gửi, path/method đã allowlist. **Không lưu token, thông tin thanh toán, media, nội dung chat hay HTTP body tùy ý.**

- Browser ưu tiên `localStorage` (khôi phục sau reload/restart khi storage còn); fallback `sessionStorage` nếu localStorage bị chặn. Nếu cả hai bị chặn, **không gửi Checkout** vì không thể đảm bảo ghi nhật ký trước network.
- Quota: tối đa **30 intents/account** và **32 KB**; schema kiểm tra account ID, seller ID, fingerprint, key, đường dẫn và trạng thái. Journal hỏng / vượt quota thì **fail closed**, không xóa mù dữ liệu có thể chưa nhận ACK.
- `enqueueCheckout()`: không gửi mạng; không cho một người bán có request thứ hai đang unconfirmed với key khác, kể cả giỏ thay đổi.
- `submitExplicitly()`: kiểm tra mạng/session, ghi durable `unconfirmed` **trước** khi gửi, lock trong instance, gọi API đúng seller/key. Nếu mất ACK/network, giữ bản ghi; lần kế tiếp người dùng chủ động bấm sẽ gửi cùng key.
- **Chỉ khi server trả order ID hợp lệ** mới xóa journal. Nếu đổi tài khoản giữa chừng, bản ghi vẫn unconfirmed và không cập nhật UI phiên mới.
- Cập nhật `onChange` để UI cho biết yêu cầu đang Pending, không tuyên bố thành công trước ACK.

## 3. Marketplace integration

`frontend/src/features/discover/components/Marketplace.tsx` sử dụng `createMutationEngine` thay vì tự gửi Checkout:

- Tái sử dụng `checkoutIntentFor()` (chặng 2). Journal localStorage là nguồn hồi phục key khi sessionStorage của tab đã mất.
- Với seller đang pending, fingerprint khác bị chặn; fingerprint giống tái sử dụng **chính xác key ban đầu**.
- Dùng Web Locks API để tuần tự hóa theo buyer+seller giữa các tab **nếu trình duyệt hỗ trợ**. Fallback không có Web Locks vẫn có lock trong component và server key idempotency, nhưng **chưa thể chứng minh atomicity xuyên nhiều tab cùng mở đồng thời**.
- Chỉ hành động click checkout mới gọi `submitCheckoutExplicitly()`; hydrate chỉ đọc số pending; không auto replay khi online/reconnect.
- Hiển thị số yêu cầu Pending có bản dịch đủ 5 locale (vi/en/zh/ja/ko); khi Offline, báo đã giữ yêu cầu và hướng dẫn thử lại.
- Khi cả localStorage và sessionStorage không thể ghi, checkout bị chặn trước khi gửi; tránh mất tracking request có khả năng đã commit.

## 4. Kiểm thử đã thêm

- Tạo intent có quota/bounds và allowlist; không lưu credentials; lỗi storage/corrupt data fail closed.
- Chống duplicate key/different payload/seller, cùng seller đang unconfirmed, lock in-flight.
- Mất ACK ⇒ journal `unconfirmed`; recreate engine ⇒ không replay; explicit retry cùng key ⇒ commit và xóa journal.
- Offline ⇒ journal `queued` nhưng không gửi network; khôi phục sau A→B→A.
- Trả ACK thiếu order ID ⇒ không xác nhận thành công; account switch khi đang pending ⇒ không commit.
- Reconcile GET read-only cho Save/Reaction; unknown endpoint và create bị chặn; response phiên cũ không ghi cache.
- Marketplace test: offline click không POST, Pending hiển thị, click lại khi online dùng đúng key; khôi phục sau khi xóa sessionStorage nhưng journal ở localStorage còn.

## 5. Bảo đảm và giới hạn

| Hạng mục | Trong Chặng 3 |
|---|---|
| Optimistic preview/commit/rollback có khóa và session guard | Có, dùng coordinator hiện hữu |
| Persistent queue account-scoped | Có, **allowlist Checkout**, browser storage |
| Explicit retry sau offline/lost ACK | Có, giữ nguyên seller/key/fingerprint |
| Read-only server reconciliation | Có, policy-gated; caller xác thực payload domain |
| Cache không bị ghi đè bởi callback phiên cũ | Có guard; không có server version/CAS |
| Tự replay mọi write sau mạng trở lại | **Không**: backend chưa hỗ trợ idempotency cho đa số endpoint |
| Cross-tab exactly once | **Chưa bảo đảm** trong trình duyệt không hỗ trợ Web Locks |
| Kéo queue giữa thiết bị, xóa storage, private browsing | **Chưa** |
| Bảo đảm không mất thao tác offline trên Flutter | **Chưa**, Flutter cần mutation engine riêng và hợp đồng BE tương ứng |
| Giao dịch được xác nhận nếu ACK mất nhưng server đã commit | Chỉ retry cùng key explicit; backend chưa có query status by key |

**Không tuyên bố Offline-first toàn ứng dụng đã Production-ready.** Các endpoint tạo post/comment/story/quote và các nghiệp vụ auth, push, contacts hoặc MLS chưa có idempotency backend tương thích. Không tự động đưa chúng vào durable replay.

## 6. Quality gates và review

- [x] Unit tests mới cho queue, engine và Marketplace integration.
- [x] Full frontend tests **1,163/1,163 PASS, 292 files** (trước assertion bổ sung trạng thái Pending; test bổ sung chạy lại riêng).
- [x] Build PASS, lint React 0 findings, 5 locale catalog PASS, architecture PASS (1,008 files), Feed API Contract PASS, Tailwind policy tests 7/7 PASS.
- [ ] Browser QA thực tế với DevTools Offline/reload/đa tab/chuyển tài khoản; không tạo đơn hàng production thật để test.
- [ ] Backend order-status-by-key, chính sách server version, cross-tab coordination fallback, offline mutation cho Flutter và các domain khác: công việc các chặng tiếp theo / hợp đồng backend mới.

## 7. Cách QA thủ công (không dùng đơn thanh toán thật)

1. Với môi trường test/staging, mở Marketplace, thêm một sản phẩm, bật DevTools Offline rồi nhấn Checkout: không có POST, UI báo Pending.
2. Reload/trở lại đúng account, bật Online: không có POST tự động; bấm Checkout một lần, kiểm tra key giống nhau và journal được xóa chỉ sau ACK.
3. Thử tab khác cùng account/seller: journal cần giữ key/fingerprint; không được đổi key khi operation cũ chưa xác nhận.
4. Đổi tài khoản A→B→A khi đang Pending; B không thấy queue của A, A vẫn có thể thử lại cùng key.
5. Mô phỏng 503 xảy ra sau backend commit trên mock/staging: explicit retry gửi cùng idempotency key, backend trả cùng order ID, không tạo thêm order.