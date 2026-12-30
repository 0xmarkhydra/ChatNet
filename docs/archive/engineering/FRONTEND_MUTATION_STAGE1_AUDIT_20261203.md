# ChatNet frontend refactor — Chặng 1: Kiểm kê và đánh giá mã nguồn

**Trạng thái: HOÀN THÀNH KIỂM KÊ (không đồng nghĩa đã sửa xong tất cả vấn đề).**
Ngày khảo sát: **2026-12-03**. Phạm vi: **Web/PWA React 19 + TypeScript** tại `frontend/` trong worktree riêng `refactor/frontend-mutation-foundation`. Không chỉnh backend, Flutter, cấu hình production, auth hay E2EE.

## 1. Cơ sở và phương pháp kiểm kê

- Đọc `AGENTS.md`, `CLAUDE.md`, `docs/engineering/FRONTEND_STANDARDS.md`, `FRONTEND_STRUCTURE.md` và `AGENT_FILE_OWNERSHIP.md`.
- Lần theo entrypoint/router, session transport/cache, SSE, dữ liệu Feed, Chat/Outbox, Contacts, Profile, Marketplace, Calls, Notifications, Search, Settings và i18n. Đọc các adapter API, hook mutation và representative tests tại những nơi có rủi ro cao.
- Tạo công cụ lặp lại được: `node frontend/scripts/audit-frontend-mutations.mjs`, xem danh sách file/dòng dưới dạng JSON với `--json`. Unit test: `node --test frontend/scripts/audit-frontend-mutations.nodecheck.mjs`.
- **Quy tắc thống kê:** script quét các tệp `.ts/.tsx` không phải test trong `src/app`, `src/features`, `src/shared`, `src/platform`. Nó nhận ra **lời gọi transport trực tiếp**, HTTP method literal và các method bất định; không được suy từ số lời gọi này ra tổng số nghiệp vụ, độ bao phủ hoàn toàn, hoặc backend bảo đảm idempotency.
- Snapshot Git tại khảo sát: HEAD `26fe54194a10ffc3aa3954afcaaca30bb4f35f7a`, `origin/main` ở `d04911f13f727c8d803fb076e1c18eadde1d0fa6` (**chậm 8 commit**). Mã mới trên `origin/main` thay đổi `FeedPostCard.tsx` và `FeedRepostAction.tsx`; phải tích hợp và chạy lại test trước PR. Root checkout `feat/mobile-ui` không bị sửa.

### Thống kê tự động

**640 file được quét; 199 lời gọi transport trực tiếp; 108 lời gọi write có method xác định; 21 lời gọi method động/không xác định.**

| Nhóm ownership | Direct calls | Known writes | Dynamic/unknown |
|---|---:|---:|---:|
| app | 6 | 3 | 2 |
| auth | 13 | 12 | 0 |
| calls | 17 | 9 | 0 |
| chat | 87 | 46 | 11 |
| contacts | 12 | 5 | 0 |
| discover | 11 | 9 | 0 |
| feed | 31 | 14 | 6 |
| i18n | 3 | 2 | 0 |
| notifications | 4 | 1 | 1 |
| profile | 7 | 5 | 1 |
| search | 6 | 1 | 0 |
| settings | 2 | 1 | 0 |
| **Tổng** | **199** | **108** | **21** |

**Giới hạn:** Truyền method qua biến, helper lồng nhiều lớp, optimistic updates không gọi transport tại chỗ và callback external SDK cần review bằng tay. Không dùng thống kê trên để tự động thay hàng loạt hook/API.

## 2. Bản đồ luồng dữ liệu và chủ sở hữu

| Phần hệ thống | Nguồn sự thật, mutation, recovery | Ràng buộc trước khi refactor |
|---|---|---|
| App + Auth | `app/hooks/useApiRequest.ts`, `useAppSession.ts`, `shared/lib/sessionCache.ts`, `features/auth/` | `apiFetch` cache GET theo session, invalidate khi write, dedupe write đang bay theo tuple session/path/method/body, timeout 30 giây; trả 503 khi kết quả write không được xác nhận. Không hiểu dedupe trong một lượt là idempotency sau crash/restart |
| SSE + Realtime | `app/hooks/useAppRealtime.ts`, `parseRealtimeEvent.ts` | SSE reconnect, message ID replay window, invalidation/refresh theo sự kiện. Không được cắt nhầm chat/push hoặc coi một feed notification là xác nhận mutation của post |
| Feed + Comments | `features/feed/api/{posts,comments}.ts`, `hooks/{usePostComposer,usePostComments,usePostReactions,usePostSync}.ts` | POST bài/bình luận, PATCH/DELETE, like/reaction, cache Feed/Profile/Saved/Following/Search/route, bản nháp, rollback, lock và session |
| Feed + Story | `features/feed/api/stories.ts`, `hooks/useStoryActions.ts` | Publish/upload, delete, reaction/view, reply-to-story đi qua Chat outbox; giữ contract story khác post |
| Repost + Save | `components/{FeedRepostAction,FeedPostActions}.tsx`, `api/posts.ts` | Repost quick/quote, undo, save toggle, share và report; một số call vẫn ở UI, chưa qua adapter API thống nhất |
| Chat + MLS/E2EE | `features/chat/api/messages.ts`, `hooks/{useOutboxDelivery,useChatOutboxReceiptReconciliation}.ts`, `lib/{chatOutbox,mlsStateVault}.ts` | Outbox **đã bền vững** với clientId, lưu per-user/session, xác minh ACK/reconcile bằng clientId; kiểm tra chế độ MLS, không gửi plaintext trong MLS. Không thay bằng queue chung làm mất giới hạn bảo mật |
| Contacts | `features/contacts/{api/contacts.ts,hooks/useFriendActions.ts,hooks/contactMetadataActions.ts}` | Friend request/block/unfriend/metadata có khóa theo user và refresh khi lỗi; yêu cầu phân biệt lỗi quyền và xác nhận server |
| Profile | `features/profile/{api/profile.ts,hooks/useProfileIdentityActions.ts}` | Profile identity PUT trả token phiên mới; avatar/cover có upload; không coi optimistic UI là đã cập nhật token hay quyền truy cập |
| Discover/Marketplace | `features/discover/components/Marketplace.tsx` | Cart PUT/DELETE, draft POST, publish POST, checkout POST gửi `idempotencyKey` mới theo mỗi lần bấm; đối chiếu trạng thái server trước khi replay |
| Calls | `features/calls/` | Phòng gọi, media, quyền thiết bị, signaling: tác dụng phụ external/WebRTC, không cho qua generic offline replay |
| Notifications/PWA | `features/notifications/{hooks/usePushSettings.ts,api/push.ts}`, `features/pwa/` | OneSignal/permission/subscription có trạng thái browser và backend riêng; cần rollback/refresh nếu sync thất bại |
| Search/I18n/Settings | `features/{search,i18n,settings}`, `shared/i18n` | Giữ read cancellation, locale vi/en/zh/ja/ko, user preference tách khỏi dữ liệu domain |

## 3. Phát hiện cần xử lý, ưu tiên theo rủi ro

### Must fix trước khi chuyển sang persistent mutation replay

**F01 · P1 · Write chưa xác nhận không thể retry mù.**
`features/feed/api/posts.ts` (`submitPost`, `reactToPost`, `publishRepost`) và `api/comments.ts`, `api/stories.ts` không thể hiện idempotency key ở payload. Khi server commit nhưng ACK mất, người dùng bấm lại có thể tạo trùng hoặc đảo ngược toggle. **Hành động:** chặng 2 đối chiếu backend từng endpoint; trước đó không đưa các write này vào persistent auto-replay.

**F02 · P1 · Toggle Save và Like có trạng thái mơ hồ.**
`features/feed/components/FeedPostActions.tsx` dùng POST `/save`; `features/feed/api/posts.ts` dùng POST `/like`. Khi timeout sau khi backend đã xử lý, rollback UI rồi bấm lại có thể thực hiện thao tác ngược ý muốn. **Hành động:** cung cấp read/reconcile xác nhận trạng thái hiện tại trước khi cho retry mù; giữ phản hồi backend làm nguồn sự thật.

**F03 · P1 · Cache full-snapshot có thể ghi đè mutation mới hơn.**
`features/feed/hooks/usePostSync.ts` dùng `syncFeedPost(updated)` thay toàn bộ `Post` tại các cache, trong khi `usePostReactions.ts` mới chỉ patch trường reaction. Kịch bản: edit trả snapshot cũ sau một reaction mới hơn thì likes/comments có thể lùi. **Hành động:** chuẩn hóa field-scoped merge/reconcile hoặc version ordering theo domain, test race reaction-vs-edit và comment-vs-refresh.

**F04 · P1 · Ranh giới session không đồng nhất.**
`app/hooks/useApiRequest.ts` dùng visit identity; một số hook (ví dụ `usePostComposer.ts`, `useFriendActions.ts`) kiểm tra `sessionId` thay vì cùng visit identity. Nếu A→B→A tái dùng phiên hoặc request cũ resolve trễ, callback có nguy cơ áp dụng lên lượt mở mới. **Hành động:** kiểm chứng scope visit/token và lock lifetime cho từng mutation; thêm test account switch tại boundary.

**F05 · P1 · Outbox chuyên biệt của Chat phải giữ nguyên.**
`features/chat/lib/chatOutbox.ts` lưu thông điệp theo user/session + clientId, `useOutboxDelivery.ts` reconcile receipt và fail-closed khi MLS. Đây là cơ chế khác hẳn feed POST thông thường. **Hành động:** không gộp chat plaintext/MLS vào coordinator chung cho đến khi chứng minh parity và tính đúng đắn của E2EE.

**F06 · P1 · Offline persistence mới chỉ có ở Chat, coordinator mới chỉ nằm trong RAM.**
`shared/lib/mutationCoordinator.ts` xử lý pending/commit/rollback nhưng không có persistent queue hay per-endpoint replay policy. Đóng tab khi feed request pending không thể dựa vào bộ điều phối để phục hồi. **Hành động:** định nghĩa pending/unconfirmed/failed cùng chính sách dữ liệu lưu tối thiểu ở chặng kế tiếp; không tuyên bố offline-first production-ready.

### Should fix trong các đợt refactor tiếp theo

**F07 · P2 · Phản ứng trên Feed và Visitor Profile chưa thống nhất nguồn write.**
`features/feed/api/posts.ts` và `features/profile/api/profile.ts` đều dựng request `/like` / `/reactions`. Cần dùng chung adapter do owner Feed công bố, tránh drift method/payload. Không thay API khi chưa review caller.

**F08 · P2 · Component chứa domain transport.**
`FeedPostActions.tsx` gọi `request('/api/posts/.../save')`, DELETE post và report trực tiếp; `Marketplace.tsx` cũng thực hiện request trong component. Chuẩn `FRONTEND_STANDARDS.md` yêu cầu domain calls nằm ở `features/*/api/`. Di chuyển một lần theo owner, không tạo wrapper vô ích.

**F09 · P2 · SSE chưa phải reconciliation toàn diện cho Feed.**
`useAppRealtime.ts` làm mới dữ liệu cho một số event, riêng `feed.notification.updated` chỉ phát event thông báo; không tự đối chiếu mọi reaction/comment local đang pending. Cần xác định chính xác event support/refresh cadence và cách tránh server event cũ ghi đè optimistic UI.

**F10 · P2 · Marketplace có idempotency key nhưng lifetime chưa được chứng minh.**
`Marketplace.tsx` tạo `crypto.randomUUID()` tại mỗi click checkout. Nếu timeout rồi retry thủ công, key mới có thể tạo order mới, bất kể backend hỗ trợ key của lần đầu. Cần chứng minh retry giữ nguyên key và GET order phục hồi; backend scope thuộc chặng 2.

**F11 · P2 · Các regression gates được sửa và đã PASS toàn bộ trên worktree (2026-12-03).**
Bản sửa xử lý 3 test lỗi (Feed Following refresh giữ cache khi revalidate nhưng thay dữ liệu khi server xác nhận, sidebar mobile không hiển thị ô tìm kiếm trùng, test localStorage có Storage riêng) và 2 cảnh báo React Hooks ở App/Chat. Cũng đưa các copy mới của Chat/Sticker/Shared vào catalog vi/en/zh/ja/ko, không tăng baseline hay ignore. **Kết quả sau sửa:** 1.096/1.096 frontend unit tests PASS (283/283 file), lint PASS (0 React findings), i18n PASS (1.789 key mỗi locale, 0 missing), production build PASS, architecture PASS (987 file), feed API contract PASS, Tailwind-policy 7/7 test PASS. Còn warning không chặn build về chunk size và act() trong một số test, cần xử lý kỹ thuật riêng nếu muốn log hoàn toàn sạch.

**F12 · P2 · PR phải đồng bộ main và tránh ownership conflict.**
Chậm 8 commit; hai file Feed thay đổi trên main: `FeedPostCard.tsx`, `FeedRepostAction.tsx`. Nhiều worktree song song (App/Chat/Contacts/Shared). Tích hợp từ `origin/main` trong worktree riêng, xem PR và thỏa thuận 1 writer/file, chạy test lại **sau** tích hợp; không âm thầm sửa file đang thuộc agent khác.

## 4. Công việc đã làm trong nhánh này và giới hạn

- Mutation queue theo post cho Comments; optimistic edit/delete và khôi phục UI, patch phần trường comment trong cache.
- Field-scoped reaction patch, Saved/Following/Search preview, preview icon và count cho reaction; Save Post và Story Delete đã dùng coordinator in-memory.
- Không thay đổi endpoint, auth, idempotency, MLS, push hoặc backend.
- **Chưa làm:** Offline persistent queue dùng chung, server reconciliation mọi feature, retry write tự động, đồng bộ trên nhiều tab, live browser QA, hợp đồng backend idempotency; các mục này **không thuộc điều kiện hoàn tất chặng kiểm kê**.

## 5. Bàn giao rõ ràng cho chặng 2 và chặng kế tiếp

1. **API contract matrix (chặng 2, owner Feed + Backend):** Với mỗi POST/PUT/PATCH/DELETE xác minh: endpoint/method, idempotency key/header/payload, scope key theo account, duplicate response, cách GET authoritative, quyền truy cập, timeout và tình huống commit xong mất ACK.
2. **Policy (chặng 2, owner App/API):** `safe-read-retry`, `idempotent-replay`, `reconcile-only`, `manual-review-required`. Không dùng một policy mặc định cho mọi write.
3. **Feature integration (các chặng sau):** ưu tiên Feed/Post/Comment/Repost, rồi Contacts/Profile, Marketplace, Push; giữ Chat/E2EE/Calls ownership riêng.
4. **Kịch bản kiểm thử:** duplicate click, 503 sau server commit, mất mạng khi gửi, A→B→A, tab reload/crash, refresh/SSE đua với optimistic state, đa tab, backend trả version cũ, không thất thoát nháp/ảnh.
5. **Release gate:** test unit/domain + kiến trúc + full frontend lint/i18n + production build + browser smoke; chỉ PR khi những gate bắt buộc và conflict đã được xử lý.

## 6. Definition of Done — Chặng 1

- [x] Xác định entrypoint, owner và các luồng read/write/realtime/khôi phục chính của tất cả nhóm frontend.
- [x] Kiểm kê transport ở cấp toàn source bằng script lặp lại được; có 4 node tests cho scanner.
- [x] Rà soát sâu các luồng rủi ro cao: session/cache, Feed, Chat/MLS Outbox, Profile, Contacts, Marketplace, Push và SSE.
- [x] Liệt kê phát hiện có ví dụ/đường dẫn và ưu tiên cụ thể; tách việc cần xác minh backend sang chặng 2.
- [x] Kiểm tra worktree hiện tại và những file thay đổi từ main có rủi ro conflict.
- [x] Không sửa baseline, không đụng backend/Flutter/root checkout, không commit/push/PR trái ý.
- [x] Full unit tests, lint, i18n, build, architecture, feed API và Tailwind-policy PASS trên snapshot worktree.
- [ ] **Không thuộc DoD chặng 1:** xác minh API idempotency backend, triển khai hoàn tất Offline-first và kiểm thử tương tác trên môi trường production thực.

**Kết luận:** Chặng 1 **hoàn tất ở mức kiểm kê, đánh giá và handoff có thể tái chạy**. Không đồng nghĩa refactor toàn ứng dụng đã xong; F01–F06 là điều kiện phải giải quyết trước khi tuyên bố Mutation Engine production-ready.