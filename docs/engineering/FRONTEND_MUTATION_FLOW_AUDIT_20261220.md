# SOCCO-239 — Kiểm kê luồng ghi trong shared/lib

SHA nguồn `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`.
Chạy `node frontend/scripts/audit-frontend-mutations.mjs` và đối chiếu các lời gọi qua callback bằng tìm kiếm source.
Kiểm kê tự động ghi nhận 217 lời gọi transport, 113 write và 23 method động trên toàn Web.
Các số này không bao gồm đầy đủ callback truyền vào `request`.

| Luồng | Đường đi | Kết quả |
| --- | --- | --- |
| Feed tạo bài, Story, bình luận | `mutationEngine.runFeedCreate` dùng `feedCreateReplay` hoặc `feedCreateJournal` | Qua engine khi tạo mới. Replay có cờ bật riêng và giới hạn số lần. |
| Feed phục hồi thủ công | `FeedRecoveryPanel.recover` gọi `feedCreateJournal.submit` trực tiếp với `apiFetch` | Bỏ qua facade của engine. Journal vẫn kiểm tra phiên, khóa và trạng thái trước khi gửi. |
| Đặt hàng Marketplace | `mutationEngine.submitCheckoutExplicitly` gọi `persistentMutationQueue.submitExplicitly` | Qua engine. Queue chỉ cho phép request đã được xác minh. |
| Transport chung | `apiTransport` gọi `client.request` | Tầng HTTP dùng chung. Không thể xác định luồng nghiệp vụ chỉ từ lời gọi này. |

Việc cần theo dõi là đưa thao tác phục hồi Feed qua facade nếu phù hợp.
Giữ hành động xác nhận thủ công, khóa liên tab, cùng khóa idempotency và thứ tự lưu ACK.
Chưa tạo ticket con hoặc thay đổi hành vi. Cần xác nhận phạm vi trước khi tách công việc.
