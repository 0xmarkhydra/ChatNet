# SOCCO-239 — Kiểm kê luồng ghi trong shared/lib

Nguồn ban đầu là báo cáo tại `5cfd9c95` trên `fc932eb0`. Đã đối chiếu lại tại `8fd4c409` bằng `node frontend/scripts/audit-frontend-mutations.mjs` và tìm kiếm các lời gọi callback trong source. Script chạy thành công, ghi nhận 865 file, 217 lời gọi transport, 113 write và 23 method động trên toàn Web. Các số này không xác nhận mỗi lời gọi đi qua Mutation Engine vì có callback và request động.

| Luồng | Đường đi | Kết quả |
| --- | --- | --- |
| Feed tạo bài, Story, bình luận và bài cộng đồng | `mutationEngine.runFeedCreate` dùng `feedCreateReplay` hoặc `feedCreateJournal` | Qua engine khi tạo mới. Replay có cờ bật riêng và giới hạn số lần. |
| Feed phục hồi thủ công | `features/feed/components/FeedRecoveryPanel.tsx:83–97` gọi `journal().submit` trực tiếp với `apiFetch` | Bỏ qua facade của engine. Journal vẫn kiểm tra phiên, khóa và trạng thái trước khi gửi. SOCCO-393 theo dõi việc chuyển luồng. |
| Đặt hàng Marketplace | `features/discover/components/Marketplace.tsx:310` gọi `submitCheckoutExplicitly` qua engine | Qua engine. Queue chỉ cho phép request đã được xác minh. |
| Transport chung | `shared/lib/apiTransport.ts` gọi HTTP client | Tầng HTTP dùng chung. Không thể xác định luồng nghiệp vụ chỉ từ lời gọi này. |

Đã kiểm tất cả call site của `createBrowserFeedJournal`, `createPersistentMutationQueue` và `createFeedCreateRequest` ngoài test. Chỉ luồng phục hồi Feed có đường gửi trực tiếp ngoài engine trong phạm vi này. Khi chuyển luồng, giữ xác nhận thủ công, khóa liên tab, khóa idempotency và thứ tự xử lý ACK. Các luồng ghi nghiệp vụ ngoài `shared/lib` chưa được xác minh theo từng đường gọi.

Kết quả là kiểm kê tĩnh, không ghi nhận thay đổi hành vi hoặc kết quả kiểm thử runtime.

Cập nhật 23/12/2026: `93a5d605` (SOCCO-393) đã đưa luồng phục hồi Feed qua `mutationEngine`, nên dòng "Bỏ qua facade của engine" ở trên chỉ đúng đến `8fd4c409`.
