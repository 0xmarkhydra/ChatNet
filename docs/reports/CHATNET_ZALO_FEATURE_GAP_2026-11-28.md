# Đối chiếu tính năng Zalo và ChatNet

- Ngày đối chiếu: 2026-11-28
- Phạm vi Zalo: ứng dụng Zalo dành cho người dùng cá nhân; loại trừ ZaloPay, Official Account và Mini Apps.
- Phạm vi ChatNet: Web/PWA là baseline chính. Electron và Flutter được ghi riêng vì trạng thái phát hành/hỗ trợ production chưa được xác nhận.
- Baseline source: `origin/main` tại `b55e881020f3da2e0c2695ac13d80d9e8cfcde50`.
- Cách đọc trạng thái:
  - **Thiếu theo source audit:** chưa thấy luồng tương ứng trong phạm vi source Web/PWA đã kiểm tra.
  - **Một phần:** ChatNet có tính năng nền, nhưng thiếu khả năng cụ thể được Zalo Help mô tả.
  - **Chưa xác minh:** listing Zalo nêu tính năng nhưng chưa đủ chi tiết hoặc giới hạn nền tảng để kết luận gap rộng hơn.

## Tính năng thiếu hoặc chưa tương đương

### Thiếu theo source audit Web/PWA

1. **Ẩn hội thoại bằng PIN** — **Thiếu theo source audit Web/PWA.** Zalo Help mô tả ẩn hội thoại khỏi danh sách và mở lại bằng PIN 4 số; thông báo có thể ẩn người gửi/nội dung. Bài trợ giúp gắn nhãn Android, iOS, Zalo PC/Zavi và Zalo điện thoại; Web chưa được xác nhận. ChatNet có `history_hidden`: xóa lịch sử sẽ ẩn hội thoại khỏi danh sách cho đến khi có tin mới, nhưng không khóa bằng PIN (`backend/cmd/chat/conversation_history.go`, `backend/cmd/chat/main.go`). Electron cũng không đưa nội dung tin nhắn hoặc tên vào thông báo hệ điều hành (`desktop/src/notifications.cjs`); vì vậy gap xác nhận được ở đây chỉ là khóa hội thoại bằng PIN trên Web/PWA. [Zalo Help: Ẩn trò chuyện](https://help.zalo.me/huong-dan/chuyen-muc/nhan-tin-va-goi/nhan-tin/an-tro-chuyen/) · [Zalo Help Android](https://help.zalo.me/doc-tag/android/page/8/)

2. **Sao lưu và khôi phục hội thoại do người dùng quản lý** — **Thiếu theo source audit.** Zalo cho người dùng tạo bản sao lưu tin nhắn văn bản và khôi phục trên máy mới. Sao lưu cơ bản không gồm ảnh, video và file. Dịch vụ bổ sung zCloud bảo toàn dữ liệu trò chuyện, gồm tin nhắn media và My Documents; phạm vi lưu trữ phụ thuộc gói. Zalo Help ghi tin nhắn văn bản trên PC hiện chưa được lưu lên zCloud. Trong ChatNet chưa thấy chức năng sao lưu/khôi phục hoặc xuất hội thoại trong giao diện/API đã kiểm tra. [Zalo Help: Sao lưu và khôi phục tin nhắn](https://help.zalo.me/huong-dan/chuyen-muc/quan-ly-tai-khoan-zalo/sao-luu-va-khoi-phuc/sao-luu-khoi-phuc-tin-nhan-khi-doi-may/) · [Zalo Help: zCloud](https://help.zalo.me/huong-dan/chuyen-muc/dich-vu-nang-cao/giai-dap-ve-zcloud/zcloud-luu-tru-du-lieu-zalo-nhu-the-nao/) · [My Documents và zCloud](https://help.zalo.me/huong-dan/chuyen-muc/dich-vu-nang-cao/giai-dap-ve-zcloud/phan-biet-zcloud-va-my-documents-tren-zalo/)

3. **Đồng bộ danh bạ thiết bị** — **Thiếu theo source audit Web/PWA.** Zalo tự đồng bộ danh bạ điện thoại và đồng bộ danh bạ sang Zalo PC. ChatNet có danh sách bạn bè/danh bạ trong sản phẩm, nhưng chưa thấy yêu cầu quyền truy cập danh bạ thiết bị hoặc đồng bộ số liên hệ. Flutter có source; hỗ trợ production và quyền truy cập danh bạ chưa được xác minh. [Zalo Help: Quản lý danh bạ](https://help.zalo.me/huong-dan/chuyen-muc/ban-be-va-danh-ba/quan-ly-danh-ba-tren-zalo/)

4. **Đăng nhập PC/Web bằng QR từ điện thoại** — **Thiếu theo source audit.** Zalo PC hiển thị QR để điện thoại quét và xác nhận đăng nhập. ChatNet có QR kết bạn (`frontend/src/features/contacts/components/ContactQrPanel.tsx`), nhưng đây không phải đăng nhập QR; chưa thấy luồng QR login trong `frontend/src/features/auth`, `frontend/src/app` hoặc `backend/cmd/auth`. [Zalo Help: Đăng nhập bằng QR](https://help.zalo.me/huong-dan/chuyen-muc/moi-bat-dau/cach-dang-nhap-tai-khoan-zalo-tren-may-tinh-bang/)

5. **Trò chuyện cá nhân để lưu nội dung (“My Documents”)** — **Thiếu theo source audit.** Zalo mô tả My Documents là trò chuyện riêng tư để lưu tin nhắn, ảnh, video và file. Tìm các luồng self-chat, saved messages và My Documents trong chat frontend/backend không thấy chức năng tương ứng của ChatNet. Không tính zCloud trả phí như khả năng cơ bản của My Documents. [Zalo Help: Phân biệt zCloud và My Documents](https://help.zalo.me/huong-dan/chuyen-muc/dich-vu-nang-cao/giai-dap-ve-zcloud/phan-biet-zcloud-va-my-documents-tren-zalo/)

### Có một phần, còn thiếu khả năng cụ thể

6. **Kho bộ sticker có tải và quản lý** — **Một phần.** ChatNet có sticker picker với catalog tĩnh, mục gần đây/yêu thích và GIPHY (`frontend/src/features/chat/components/ChatStickerPicker.tsx`, `frontend/src/features/chat/utils/stickerCatalog.ts`). Zalo Help mô tả kho sticker có tải, sắp xếp, xóa, chia sẻ và gợi ý bộ sticker. Chưa thấy quản lý/tải bộ sticker tương ứng trong ChatNet. Zalo Help gắn hướng dẫn kho sticker với Android và iOS; Web/PC chưa được xác nhận. [Zalo Help: Kho sticker](https://help.zalo.me/huong-dan/chuyen-muc/nhan-tin-va-goi/nhan-tin/kho-sticker-da-dang-phong-cach-cua-zalo/) · [Zalo Help Android](https://help.zalo.me/doc-tag/android/page/7/) · [Zalo Help iOS](https://help.zalo.me/doc-tag/ios/page/7/)

7. **Tùy chọn bình chọn nhóm nâng cao** — **Một phần.** ChatNet có poll nhóm; type và handler hiện nhận `optionIndex`, không có cấu hình nhiều lựa chọn, ẩn người bình chọn, ẩn kết quả trước khi vote hoặc hạn chót (`frontend/src/features/chat/types/groupActivities.ts`, `frontend/src/features/chat/hooks/useGroupActivities.ts`, `backend/cmd/chat/group_activities.go`). Zalo Help mô tả các tùy chọn này và cho biết poll khóa khi hết hạn. Trang được gắn nhãn Android/iOS/Zalo điện thoại; chưa xác nhận hỗ trợ PC/Web. [Zalo Help: Bình chọn nhóm](https://help.zalo.me/huong-dan/chuyen-muc/tro-chuyen-nhom/tham-do-y-kien/)

8. **Nhắc hẹn lặp lại và lịch nhóm có RSVP** — **Một phần.** ChatNet có hoạt động nhắc hẹn với một `scheduledAt`; chưa thấy lịch lặp lại hoặc trạng thái chấp nhận/từ chối trong model/luồng nhóm (`frontend/src/features/chat/types/groupActivities.ts`, `frontend/src/features/chat/components/GroupActivityDialog.tsx`, `backend/cmd/chat/group_activities.go`). Zalo Help mô tả kiểu lặp lại và Lịch Zalo để chấp nhận/từ chối lời nhắc. Trang gắn nhãn Android/iOS/PC/Zalo điện thoại. [Zalo Help: Nhắc hẹn trong nhóm](https://help.zalo.me/huong-dan/chuyen-muc/tro-chuyen-nhom/huong-dan-tao-lich-hen-tren-zalo/)

### Chưa xác minh, chưa tính là gap đa nền tảng đã xác nhận

9. **Tin nhắn tự xóa** — **Chưa xác minh.** Google Play listing Android của Zalo nêu disappearing messages, nhưng không nêu thời hạn, điều kiện hoặc nền tảng hỗ trợ. Trong ChatNet, `Message`/API gửi chưa có TTL; các trường `expires_at` tìm thấy gắn với session, lời mời nhóm hoặc gói khóa, không phải message. Chỉ xác nhận đây là ứng viên gap cho Web/PWA; cần xác minh hành vi Zalo và phạm vi nền tảng trước khi chốt. [Google Play: Zalo](https://play.google.com/store/apps/details?id=com.zing.zalo)

10. **Tiện ích QR, dịch vụ công và hỗ trợ cộng đồng khẩn cấp** — **Chưa xác minh.** Google Play listing Android nêu tiện ích QR, truy cập dịch vụ công và kết nối/hỗ trợ cộng đồng trong tình huống khẩn cấp. ChatNet có quét QR kết bạn, nhưng bounded search trong `frontend/src`, `backend/cmd` và tài liệu sản phẩm chưa thấy luồng dịch vụ công hoặc hỗ trợ khẩn cấp. Listing không mô tả chi tiết hay xác nhận khả dụng trên nền tảng khác, nên cần xác minh trước khi xem là gap sản phẩm. [Google Play: Zalo](https://play.google.com/store/apps/details?id=com.zing.zalo)

11. **Mức bao phủ E2EE** — **Chưa xác minh.** Google Play listing nêu E2EE nhưng không giải thích phạm vi hay mặc định. ChatNet có MLS pilot opt-in, chưa sẵn sàng production theo `docs/01-product/FEATURE_STATUS_REGISTER.md`. Không đủ bằng chứng để kết luận Zalo cung cấp E2EE rộng hơn; không tính là gap đã xác nhận. [Google Play: Zalo](https://play.google.com/store/apps/details?id=com.zing.zalo) · [ChatNet Feature Status Register](../01-product/FEATURE_STATUS_REGISTER.md)

## Tính năng đã có, không liệt kê là thiếu

- Chat cá nhân/nhóm, gửi media/file, ghi âm thoại, reaction, sticker tĩnh/GIPHY và lịch gửi tin.
- Poll/reminder cơ bản, ghi chú và quản trị nhóm.
- Gọi LiveKit và chia sẻ màn hình.
- QR kết bạn, feed và story. Feed/story có phần giao với Timeline Zalo, nhưng chưa xác nhận tương đương đầy đủ.
- ChatNet ẩn lịch sử đã xóa khỏi danh sách đến khi có tin mới; đây không phải khóa chat bằng PIN (`backend/cmd/chat/conversation_history.go`, `backend/cmd/chat/main.go`).
- Electron giữ nội dung tin nhắn và tên người gửi ngoài notification payload (`desktop/src/notifications.cjs`).
- Electron Desktop có source; chưa xác nhận bản production được ký và nghiệm thu (`docs/01-product/FEATURE_STATUS_REGISTER.md`).
- Flutter có source; chưa xác nhận phát hành store hoặc hỗ trợ production (`docs/01-product/FEATURE_STATUS_REGISTER.md`).

## Giới hạn và bằng chứng

- Zalo sources được kiểm tra ngày 2026-11-28 qua Zalo Help và Google Play. Một số trang trợ giúp không nêu rõ nền tảng; Google Play là listing Android, không chứng minh tính năng có trên mọi client.
- ChatNet đối chiếu theo `origin/main` SHA `b55e881020f3da2e0c2695ac13d80d9e8cfcde50`, cùng tài liệu `docs/01-product/FEATURE_STATUS_REGISTER.md`, `docs/01-product/PRODUCT_OVERVIEW.md`, `docs/04-backend/CHAT_AND_GROUPS.md`, `docs/04-backend/IDENTITY_AND_CONTACTS.md` và source paths nêu ở từng mục.
- Đây là source/documentation audit. Không chạy tests; không suy ra source hiện có đồng nghĩa feature đã triển khai, phát hành hoặc nghiệm thu production.
- Đã dùng hướng dẫn skill REA để chọn quy trình, nhưng **REA runtime chưa chạy**: REA tools không có trong phiên; `rea-agents doctor --client codex --json` dừng vì Node `v24.21.0`, thấp hơn mức yêu cầu `v24.22.1`. Không cài hoặc đổi Node. Không có kết luận nào trong báo cáo được mô tả là quan sát runtime.
- Các tìm kiếm absence có phạm vi giới hạn ở source Web/PWA/API và đường dẫn nêu tại từng mục; không khẳng định vắng mặt trên mọi client hoặc môi trường triển khai.
