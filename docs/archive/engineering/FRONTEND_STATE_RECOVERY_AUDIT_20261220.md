# SOCCO-385 — Kiểm tra state, cache và phục hồi mutation Web

Baseline `93a5d605` gồm `origin/refactor/solid` tại `8fd4c409` và thay đổi đã nghiệm thu ở SOCCO-393. Phạm vi là các runtime quản lý state theo phiên, cache, rollback, retry, outbox và SSE. Sử dụng fixture cục bộ; chưa gọi dịch vụ thật.

| Luồng | Source và kiểm tra |
| --- | --- |
| Optimistic mutation | `shared/lib/mutationCoordinator.ts` giữ khóa theo key, kiểm phiên trước commit/rollback và không tự gửi lại. Test coordinator và engine kiểm trùng request, lỗi mạng, rollback, stale session và GET reconciliation. |
| Cache response | `shared/lib/apiTransport.ts`, `sessionCache.ts` phân vùng theo account/session, vô hiệu hóa tag khi ghi và loại phản hồi từ phiên cũ. Test cache kiểm pending GET bị invalidate, đổi phiên, giới hạn dung lượng và TTL. |
| Cache revalidation | `shared/lib/cacheSynchronization.ts` dùng revision, abort, single flight và hold khi mutation. Test kiểm lỗi mạng, online/visibility, đọc cũ đến muộn, nhiều mutation, dispose và retry. Phát hiện và sửa lỗi synchronous read ở mục dưới. |
| Feed | `features/feed/utils/postCacheMutation.ts`, `postMutationReconciliation.ts`, `commentMutationQueue.ts`, `storyMutation.ts` cập nhật từng cache, giữ lỗi không xác định ở trạng thái cần reconciliation, tuần tự bình luận theo bài và khôi phục Story đã xóa lỗi. Test giữ dữ liệu mới, thứ tự, GET khi mất ACK và không tự replay. |
| Marketplace | `features/discover/components/Marketplace.tsx` giữ revision khi reload, khóa mutation và gọi queue đặt hàng từ thao tác xác nhận. `persistentMutationQueue.ts` giữ key, trạng thái unconfirmed và đối soát ACK. Test lỗi lưu, offline, retry cùng key, đổi account và khóa theo seller. |
| Chat outbox | `features/chat/hooks/useChatMutationRuntime.ts`, `useChatOutboxState.ts`, `useOutboxDelivery.ts`, `useChatOutboxReconnect.ts` giữ ref đồng bộ, lưu bền trước publish, khóa delivery, giới hạn retry và xác minh client ID/conversation/sender. Test reconnect, session change, storage failure, lỗi gửi, receipt và cleanup. |
| SSE | `app/hooks/useAppRealtime.ts` kiểm session/token, giữ cửa sổ ID replay theo phiên, cập nhật unread và refresh khi reconnect. Test message trùng, offscreen replay, thứ tự ID, delayed preview, active channel, self receipt và cleanup. Cửa sổ replay có giới hạn 4096 ID, test không chứng minh trùng lặp sau khi ID bị evict. |

## Gap xác nhận

Khi `read()` ném lỗi đồng bộ, `finally` trong Promise chạy trước khi `flight` được gán. Lần đồng bộ kế tiếp nhận Promise thất bại cũ và không bắt đầu GET mới. Đã tái hiện bằng test `retries after a synchronous failure in the read adapter` (12 test cũ đạt, test mới thất bại trước sửa). Sau sửa, giải phóng flight bằng callback gắn sau đăng ký Promise và chỉ xóa nếu còn đúng Promise hiện tại, giữ nguyên xử lý dữ liệu cũ và khóa mutation. Test mới kiểm lần đọc thất bại giữ nguyên cache, retry đọc mới và chỉ apply kết quả hợp lệ.

## Bằng chứng

Lượt kiểm tra chuyên biệt gồm 19 suite, 128/128 test PASS, bao gồm cache, mutation engine, journal, queue, Feed, Chat outbox, Marketplace và realtime. Kiểm tra toàn bộ frontend với `npm --prefix frontend run test:unit -- --maxWorkers=2` đạt 429 suite và 1753/1753 test. `check:architecture`, `lint` (gồm i18n), `build` (gồm TypeScript) đều PASS. Không phát hiện thêm gap đã tái hiện trong phạm vi các fixture này. Chưa đo hành vi mạng thật, multi-device hoặc SSE replay vượt cửa sổ giới hạn. Không suy diễn kết quả fixture thành chứng nhận toàn hệ thống.
