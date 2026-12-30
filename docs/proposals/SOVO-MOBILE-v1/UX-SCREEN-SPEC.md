# SOVO Mobile: đặc tả màn hình UX

Phạm vi thiết kế UX-001–007 theo [MASTER](../../archive/proposals/SOVO-MOBILE-v1/MASTER.md#2-user-experience). Đối chiếu hiện trạng tại [ma trận](https://github.com/0xmarkhydra/ChatNet/blob/cbd4729481b10998f07e5738e324bd86978a30fb/docs/proposals/SOVO-MOBILE-v1/TRACEABILITY-20261220.md). Lối vào và Back theo [đặc tả điều hướng](IA-ROUTES-FLOWS.md). Các màn dưới đây là đề xuất. Chưa chạy kiểm thử hoặc duyệt triển khai.

| Mã | Hiện trạng và phần thiếu | Màn hình đề xuất | Kiểm tra thiết kế |
| --- | --- | --- | --- |
| UX-001 | Chưa có Travel Mode trong code được đối chiếu. | Cài đặt Travel Mode có công tắc thủ công. Gợi ý hiển thị lời giải thích và nút đồng ý hoặc bỏ qua. Không bật khi chỉ mở gợi ý. | Mở gợi ý rồi bỏ qua. Kiểm chế độ vẫn tắt. Bật thủ công rồi tắt lại. |
| UX-002 | Đăng ký và đăng nhập đã có. Ngôn ngữ chọn mới áp dụng cho UI. | Màn đăng ký gồm thông tin cơ bản, ngôn ngữ và nút tiếp tục. Hiển thị lỗi từng trường. Chỉ vào shell sau khi đăng nhập. | Kiểm trường thiếu, lỗi máy chủ, đổi ngôn ngữ và đăng nhập thành công. Xác nhận bản thiết kế chỉ rõ nơi lưu lựa chọn ngôn ngữ. |
| UX-003 | Danh bạ có kết bạn, chặn và báo cáo. Theo dõi và yêu cầu nhắn tin riêng còn thiếu. | Hồ sơ liên hệ có các hành động theo trạng thái quan hệ. Hộp yêu cầu nhắn tin có chấp nhận và từ chối. Chặn và báo cáo mở xác nhận phù hợp. | Kiểm người chưa kết bạn, yêu cầu chờ, đã chặn và lỗi thao tác. Hành động không tự đổi quan hệ khác. |
| UX-004 | Hồ sơ có tùy chọn riêng tư. Chưa có bố cục thành phần tùy chọn. | Màn chỉnh hồ sơ có danh sách thành phần, trạng thái hiển thị và xem trước. Giữ dữ liệu chưa lưu khi quay lại. | Kiểm bật/tắt từng thành phần, xem trước, lưu lỗi và bỏ thay đổi có xác nhận. |
| UX-005 | Có dịch toàn cục và xem bản gốc trong chat. Cài đặt theo module và hội thoại còn thiếu. | Màn ngôn ngữ có mặc định toàn ứng dụng và lựa chọn theo ngữ cảnh. Nội dung có nút chuyển nguyên văn/bản dịch. Hiển thị trạng thái khi chưa có bản dịch. | Kiểm mặc định, ghi đè, quay về nguyên văn và lỗi dịch. Giữ các giới hạn riêng tư của từng ngữ cảnh. |
| UX-006 | Có giao diện sáng/tối và hình nền chat. Chưa có màn cá nhân hóa lối tắt. | Cài đặt cá nhân hóa hiển thị giao diện, hình nền và lối tắt được chọn. Có nút khôi phục lựa chọn mặc định. | Kiểm đổi giao diện, hủy chỉnh sửa và khôi phục. Nhãn và trạng thái chọn vẫn đọc được bằng trình đọc màn hình. |
| UX-007 | Chat có nháp và hàng đợi. Cache và đồng bộ chưa bao phủ mọi module. | Khi mất mạng, hiển thị dữ liệu đã lưu cùng trạng thái kết nối. Đánh dấu thao tác chờ xác nhận. Khi có mạng, thử kết nối và cập nhật trạng thái. | Kiểm mở dữ liệu đã lưu, mất mạng giữa thao tác, kết nối lại và lỗi đồng bộ. Không hiển thị đã gửi trước khi nhận xác nhận. |

Thiết kế Travel, quan hệ và dịch cần đối chiếu các quyết định về quyền riêng tư, consent và E2EE trước khi chốt. Các kiểm tra trên là kế hoạch review thiết kế. Kiểm thử ứng dụng và thiết bị vẫn chưa chạy.
