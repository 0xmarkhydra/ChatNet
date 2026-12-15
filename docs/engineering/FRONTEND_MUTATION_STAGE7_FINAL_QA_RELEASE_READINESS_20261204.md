# Chặng 7 — Production-readiness review & final QA (Web/PWA)

**Ngày:** 2026-12-04
**Branch/worktree:** `refactor/frontend-mutation-foundation`, dự kiến gom một PR duy nhất cho Chặng 4–7.
**Trạng thái:** Hoàn thành rà soát mã nguồn / mock-browser QA; **chưa nghiệm thu production**.

## 1. Review kiến trúc / phạm vi thay đổi

- Shared `createCacheSynchronizer` phối hợp GET revalidation với mutation; loại bỏ stale response, abort phiên cũ, coalesce burst sự kiện `online` / `visible`, cleanup listener.
- `MarketplaceCatalogCache`: cache **chỉ public published product** với allowlist, giới hạn TTL/kích thước; không lưu cart, đơn riêng tư, token hoặc message. Khi offline hiển thị rõ stale; khi online, GET authoritative cập nhật và xóa stale banner.
- `checkoutExecutionLock`: serialized Checkout theo buyer+seller ở cùng JS realm; Web Locks cho browser có hỗ trợ. `persistentMutationQueue` có seller lock qua mọi instance cùng trang.
- Checkout UX: hiển thị Pending, `Kiểm tra đơn hàng` chỉ GET, lỗi ACK hiển thị **chưa xác nhận**, không false success. Không có auto POST khi hydrate / reconnect.
- `vi/en/zh/ja/ko` đồng bộ keys. Không thêm CSS, không thay API/backend, E2EE/Chat hoặc Flutter.

## 2. Browser QA bằng API mô phỏng (Chromium)

**Môi trường:** CodeLocal isolated Chromium, Vite 127.0.0.1:5197, trang QA tạm render component Marketplace thật nhưng `request` được mock tại harness. Không gọi API production, không tạo đơn thật. Trang QA chỉ dùng tạm để kiểm thử, sẽ xóa trước PR.

| Tình huống | Kết quả quan sát |
|---|---|
| Mở Marketplace mock online | PASS — public catalog, cart mock, không POST |
| Tắt mạng mô phỏng, click Checkout | PASS — Pending / offline error, 0 POST |
| Reload trang khi offline | PASS — public catalog từ cache kèm cảnh báo, cart private không tự khôi phục, Pending còn |
| Chuyển account A → B → A khi offline | PASS — B không thấy Pending A, A giữ Pending |
| Bật online sau reload | PASS — GET revalidation, xóa banner stale, Pending vẫn còn, 0 POST |
| Explicit Checkout cùng cart | PASS — 1 POST, confirm order ID mock, xóa Pending |
| Mock lost ACK sau server commit | PASS — Pending + unconfirmed message, không xác nhận giả |
| Click `Kiểm tra đơn hàng` | PASS — không tăng POST count |
| Explicit retry sau lost ACK | PASS — POST với cùng key, nhận ACK và xóa Pending |
| Console | Có 404 favicon dev harness, không phải lỗi ứng dụng; không quan sát runtime exception trong luồng trên |

**Chưa thực hiện:** mạng thật/Slow 3G qua browser DevTools, tải/chạy dưới browser đã đăng nhập production, hai tab thật cạnh tranh, nhiều máy/thiết bị, Flutter E2E, backend response idempotency dưới lỗi DB.

## 3. Unit/stress regressions

- Vitest cho 100 sự kiện visibility và 100 sự kiện online khi GET đang pending: coalesce 1 GET.
- 100 lần gắn/gỡ listener: sau dispose không còn callback.
- Hai mutation đồng thời: chỉ revalidate sau khi cả hai release.
- Đường fault injection: offline → pending, lost ACK → unconfirmed, durable-remove failure, storage quota, account switch, duplicate request cùng buyer/seller, response GET đảo thứ tự.
- Browser QA không được coi là thay thế integration backend.

## 4. Known limitations / blockers before production-ready

1. **Không có guaranteed cross-tab exactly-once** khi thiếu Web Locks; server idempotency bảo vệ Checkout cùng key, nhưng cross-tab cùng lúc tạo hai key vẫn có race trên browser không hỗ trợ lock.
2. Không có endpoint backend `GET order by idempotency key`; review Orders GET không thể khẳng định một request Pending đã commit khi không có ACK.
3. Offline durable queue chỉ Checkout. Các nghiệp vụ Post/Comment/Story/Feed/Flutter chưa có idempotency contract phù hợp để auto replay.
4. Catalog public snapshot TTL 24h có thể hiển thị giá/tồn kho đã cũ; có warning, không thể giao dịch offline.
5. Không có kiểm chứng đầy đủ network throttling/mobile native, CI GitHub Actions có thể bị chặn do billing bên ngoài code.
6. Kết quả build có thể chứa Vite warning kích thước chunk và MLS import hiện hữu; phân biệt warning với lỗi biên dịch.

## 5. Gate matrix

| Gate | Kết quả |
|---|---|
| Full frontend Vitest | **PASS — 1.191/1.191 tests, 295/295 files** |
| Targeted fault/stress | **PASS** (test log) |
| TypeScript + Vite build | **PASS** (còn warning chunk-size và MLS dynamic/static import) |
| Lint (React) + i18n 5 ngôn ngữ | **PASS** — 0 React findings; 1.872 keys/locale; 0 missing |
| Architecture / Feed API / Tailwind policy | **PASS** — 1.014 files, Feed API PASS, Tailwind 7/7 PASS |
| Browser mocked scenario | **PASS** — offline/reload, account isolation, reconnect, lost ACK, GET-only review, explicit retry |
| Real network throttling / live backend / two-tab / Flutter E2E | **NOT RUN** (không khẳng định production-ready) |
| Extra checks | **PASS** — check:optimistic, check:cache, check:session, check:pwa, git diff --check |
| Commit / push / PR / merge | **NOT DONE** (gom Chặng 4–7 thành một PR theo yêu cầu) |

## Release assessment

**Sẵn sàng chuyển sang bước review PR khi các quality gate cuối PASS**; **không** gọi toàn bộ ChatNet Offline-first production-ready. Nên nghiệm thu staging với throttling / browser 2 tab và bổ sung backend order-status/idempotency contracts trước khi mở rộng auto-replay.