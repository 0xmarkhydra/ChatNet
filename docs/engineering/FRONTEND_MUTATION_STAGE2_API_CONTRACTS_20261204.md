# Chặng 2 — API contracts, idempotency và reconciliation

Ngày kiểm tra: **2026-12-04**. Worktree: `refactor/frontend-mutation-foundation`, bắt đầu từ `origin/main` chứa PR #404. Phạm vi: FE Web/PWA và **đọc** mã BE để xác minh hợp đồng; không đổi API, backend, auth, Chat/MLS hoặc WebRTC.

## I. Quy tắc an toàn

- Timeout, lỗi mạng, HTTP 502/503/5xx không chứng minh write thất bại: backend có thể đã COMMIT rồi mất ACK. **Không tự gửi lại POST/toggle**.
- `safe-read-retry`: GET/HEAD trong cùng phiên, kiểm soát cache và request cũ.
- `idempotent-replay`: chỉ với backend **có enforcement** của idempotency key, **cùng account, key và payload**; không tự replay khi mount hoặc khởi động lại.
- `reconcile-only`: GET authoritative state; giữ cache patch theo trường, session boundary, không giả định kết quả từ response cũ.
- `manual-review-required`: endpoint chưa xác minh/idempotency chưa có/không thể phân biệt trạng thái đã COMMIT; fail-closed. Chat outbox (clientId/MLS) là hợp đồng riêng, không áp policy này.
- `shared/lib/mutationPolicy.ts` cung cấp allowlist phương thức/path; unknown trả manual-review. Chính sách theo path là **điều kiện cần**, không phải quyền tự phát lại request; quote repost có cùng URL với quick repost nhưng **không có** bảo đảm cùng request identity.

## II. Backend evidence và contract matrix

| FE operation | BE source / behavior | Policy | Reconciliation |
|---|---|---|---|
| POST `/api/posts` | `backend/cmd/feed/main.go:create`: INSERT, không nhận client idempotency key | manual-review | GET `/api/posts?scope=mine` chỉ để hỗ trợ người dùng, **không** xác nhận bằng content giống nhau |
| PATCH/DELETE `/api/posts/:id` | `manage.go:editPost/deletePost`: update không có revision compare-and-swap; delete trả 404 nếu không còn | reconcile-only | GET post; không auto-replay side effect mentions |
| POST `/api/posts/:id/save` | `manage.go:toggleSave`: DELETE saved row, không có thì INSERT | reconcile-only, **toggle không idempotent** | GET post, so sánh `saved` |
| POST `/api/posts/:id/like`, `/reactions` | `reactions.go:changePostReaction`: POST emoji trùng ⇒ DELETE | reconcile-only, **toggle không idempotent** | GET post; chỉ patch `liked,likes,myReaction,reactions` |
| POST `/api/posts/:id/repost` | `reposts.go:createRepost`: quick có unique `repost_of,user_id`, quote có thể sinh nhiều | reconcile-only **không auto-replay** | GET post và `myRepostId`, quote phải manual |
| DELETE `/api/posts/:id/repost` | `reposts.go:removeRepost`: DELETE quick | reconcile-only | GET post |
| POST `/api/posts/:id/comments` | `main.go:addComment`: INSERT không có idempotency key | manual-review | GET comments pages không bảo đảm phân biệt trùng |
| PATCH/DELETE `/api/posts/:id/comments/:cid` | `manage.go`: update/delete theo IDs và auth | reconcile-only | GET comments / focused page; có thể không đủ data |
| PUT/DELETE `/api/posts/:id/comments/:cid/like` | `manage.go:changeCommentLike`: đặt desired like state | reconcile-only | GET comment page |
| POST `/api/stories` | `main.go:createStory`: INSERT không có client ID | manual-review | GET stories nhưng không phân biệt bản sao |
| DELETE `/api/stories/:id` | `main.go:deleteStory`: 404 sau lần xóa đầu | reconcile-only | GET stories, kiểm tra user+ID |
| PUT/DELETE `/api/stories/:id/like` | `story_likes.go`: đặt hoặc xóa reaction | reconcile-only | GET story reaction |
| PUT/DELETE `/api/stories/:id/highlight` | `story_highlights.go`: update highlight theo auth | reconcile-only | GET own highlights theo username |
| POST `/api/marketplace/orders` | `marketplace.go:marketCheckout`: validate `^[A-Za-z0-9_-]{8,100}$`, unique `buyer_id,idempotency_key`; duplicate trả existing order ID | **idempotent-replay có điều kiện** | giữ **cùng buyer + seller + cart fingerprint + key**, chỉ thử lại khi người dùng chủ động |
| Marketplace cart/draft/publish | `marketplace.go`: GET cart/products hiện có nhưng các write không có replay key chung | manual/reconcile | refresh hiện trạng, không tự khẳng định thành công |
| Chat outbox / MLS / Calls | `backend/cmd/chat/idempotency_test.go`, `frontend/src/features/chat/lib/chatOutbox.ts` có clientId/receipt/crypto; WebRTC signaling có side effect | **ngoài generic engine** | giữ outbox/MLS fail-closed và policies riêng |

## III. Thay đổi code

- `frontend/src/shared/lib/mutationPolicy.ts`: policy typed và default deny; `mayReplayMutation` yêu cầu sameAccount/sameKey/samePayload và key hợp lệ. Không tự gọi API.
- `frontend/src/features/feed/utils/postMutationReconciliation.ts`: xác định lỗi 5xx/408/429/network có outcome chưa chắc chắn; GET `/api/posts/:id?comments=none` với `no-store`, validate response và fail closed nếu sai ID/schema/permission.
- `FeedPostActions.tsx`: sau POST Save 5xx/mất ACK, GET post để xác minh `saved`; không POST lại. Response 4xx rõ ràng giữ rollback như trước.
- `usePostReactions.ts`: GET post sau lỗi reaction để reconcile các trường reaction trên toàn cache mà không ghi đè post content/comment.
- `frontend/src/features/discover/utils/checkoutIntent.ts`, `Marketplace.tsx`: sessionStorage theo buyer/seller, fingerprint cart, key được giữ xuyên reload trong cùng tab; lỗi không chắc chắn không xóa key, checkout ACK mới xóa; chặn đổi giỏ cùng seller khi ý định cũ chưa xác nhận. Không tự submit sau reload; khi sessionStorage bị từ chối chỉ có fallback RAM.

## IV. Ranh giới và việc tiếp theo

1. **BE cần hỗ trợ key** cho post/comment/story/quote nếu muốn persistent offline replay, hoặc cung cấp read-by-client-operation-id đủ tin cậy.
2. **BE cần trạng thái order theo key** để xác minh checkout pending sau lost ACK, và cách cho user hủy/thay đổi giỏ an toàn mà không dùng key mới bừa bãi. SessionStorage chưa giải quyết multi-tab, crash, storage cleared, recovery cross-device.
3. **Cần server version / CAS** để tránh edit snapshot cũ ghi đè state mới khi nhiều thiết bị cùng sửa.
4. Test trình duyệt với offline/throttle, đóng tab, A→B→A, SSE race và BE production cần gate riêng; không dùng đơn hàng thật hay thao tác nhạy cảm trong smoke test tự động.
5. Không đưa generic persistent queue vào Chat/E2EE/Calls khi chưa chứng minh security parity.

## V. Release gate (điền theo kết quả thực thi cuối)

- [x] Đối chiếu BE source với path/method/bảo đảm idempotency, lập policy và tests.
- [x] GET reconciliation Save & Reaction, tests no blind POST retry.
- [x] Checkout same-key retry và chặn cart thay đổi sau ACK không chắc chắn, tests.
- [x] Full frontend unit: **1.127/1.127 PASS, 286/286 test files**; production build PASS; lint + i18n PASS (0 React findings, 1.794 key x 5 locale); architecture PASS (993 file); Feed API contract PASS; Tailwind policy 7/7 test PASS. Vẫn có cảnh báo không chặn test/build về React act(), Node localStorage và bundle size.
- [ ] E2E offline/network thật, backend key support cho mọi create, durable queue toàn ứng dụng — **ngoài phạm vi Chặng 2 hiện tại**.

Kết luận kỹ thuật: **Hoàn tất phần nền tảng hợp đồng API và retry an toàn tại FE**, không đồng nghĩa Offline-first toàn ứng dụng đạt Production-ready.