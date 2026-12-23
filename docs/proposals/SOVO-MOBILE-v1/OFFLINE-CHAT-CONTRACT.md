# Contract thiết kế chat offline

Phạm vi là ARC-007, ARC-008 và SOCCO-254. Đối chiếu source tại
`fc932eb0`. Các quy tắc đề xuất dưới đây cần được duyệt trước khi thay đổi API.

## Hành vi hiện có

- `GET /api/events` dùng SSE với sự kiện `update` và
  `session-revoked`. Redis Pub/Sub không lưu lịch sử để phát lại.
  Không có bảo đảm thứ tự toàn cục hoặc giao đúng một lần.
  Xem `backend/cmd/chat/main.go:1914`.
- Mobile gửi bearer qua header và phát tín hiệu `reconnect` khi kết nối
  thành công. Khi nhận 401, client thử refresh token. Vòng reconnect chờ
  cố định 5 giây. Xem `mobile/lib/api.dart:760`.
- `POST /api/conversations/{id}/messages` dùng `clientId` để nhận diện
  yêu cầu gửi lại. Cùng nội dung trả bản ghi cũ, nội dung khác trả 409.
  Xem `backend/cmd/chat/main.go:1283` và
  `backend/cmd/chat/idempotency_test.go:175`.
- Outbox mobile lưu tin trước khi gửi. Client kiểm tra phản hồi có ID tin và
  hội thoại tương ứng trước khi xóa tin khỏi outbox. Kiểm tra `clientId`
  hiện chặt hơn cho Story reply. Xem `mobile/lib/data/chat_local_state.dart:178`.

## Quy tắc thiết kế đề xuất

1. Tạo một `clientId` cho mỗi ý định gửi. Lưu nội dung và ID trước khi gửi.
   Giữ nguyên ID và nội dung khi thử lại.
2. Chỉ hiển thị đã gửi khi HTTP trả thành công với ID tin hợp lệ và
   `clientId`, hội thoại, kênh khớp yêu cầu. SSE có thể đến trước HTTP.
   Gộp bản ghi theo ID và `clientId` để tránh hiển thị trùng.
3. Khi kết nối lại, tải lại hội thoại và số chưa đọc từ server. Xử lý SSE như
   tín hiệu cập nhật. Không suy ra dữ liệu đã đầy đủ từ thứ tự SSE.
4. Khi gặp 401, thử refresh một lần rồi gửi lại nếu phiên vẫn còn hiệu lực.
   Khi refresh thất bại do phiên hết hạn hoặc bị thu hồi, dừng gửi và yêu cầu
   đăng nhập. Không ghi token vào log.
5. Khi mất mạng hoặc gặp 5xx/429, giữ tin trong outbox. Tôn trọng
   `Retry-After` nếu có. Đề xuất backoff tăng dần có jitter, giới hạn
   30 giây. Khi gặp lỗi 4xx khác, giữ trạng thái lỗi để người dùng xử lý.
   Với 409, không tự đổi ID hoặc gửi lại nội dung khác.
6. Khi chờ ACK quá hạn, hiển thị trạng thái chờ thử lại. Gửi lại với ID cũ
   để nhận kết quả đã lưu. Không báo đã gửi khi chưa có ACK hợp lệ.

## Kế hoạch kiểm thử

| Trường hợp | Kết quả cần kiểm tra |
| --- | --- |
| SSE ngắt rồi nối lại | Tải lại dữ liệu; không nhân đôi tin hoặc số chưa đọc. |
| SSE đến trước HTTP | Chỉ có một tin; trạng thái đã gửi có ACK hợp lệ. |
| Token hết hạn | Refresh một lần; phiên bị thu hồi thì dừng gửi. |
| Server lưu nhưng HTTP mất | Thử lại cùng ID; server trả cùng ID tin. |
| ID trùng, nội dung khác | HTTP 409; không tạo tin mới. |
| Mất mạng, 429, 5xx | Giữ outbox qua khởi động lại; thử lại theo backoff. |
| ACK thiếu hoặc sai ID | Không hiển thị đã gửi; giữ tin để đối chiếu. |
| Đổi tài khoản khi đang gửi | Không chuyển outbox hoặc ACK sang phiên mới. |

Các ca trên là kế hoạch kiểm thử. Chưa chạy kiểm thử tích hợp cho contract
đề xuất và chưa thay đổi hành vi server.
