# SOVO Mobile: đặc tả thiết kế Travel

Phạm vi TRV-001–018 theo [MASTER](MASTER.md#8-travel-ecosystem). Hiện trạng và phần thiếu có trong [ma trận](https://github.com/0xmarkhydra/ChatNet/blob/cbd4729481b10998f07e5738e324bd86978a30fb/docs/proposals/SOVO-MOBILE-v1/TRACEABILITY-20261220.md). Các màn dưới đây là đề xuất thiết kế. Giữ năm tab theo [đặc tả điều hướng](IA-ROUTES-FLOWS.md).

| Mã | Thiết kế màn hình | Kiểm tra thiết kế |
| --- | --- | --- |
| TRV-001 | Travel Mode có công tắc, thao tác nhanh và gợi ý theo ngữ cảnh. | Kiểm bật, tắt và bỏ qua gợi ý. |
| TRV-002 | Passport có bản đồ, quốc gia, thành phố, dấu mốc, nhật ký, thống kê và cài đặt riêng tư. | Kiểm hồ sơ rỗng và phạm vi hiển thị. |
| TRV-003 | Màn check-in cho chọn địa điểm hoặc xem gợi ý vị trí. Xác nhận trước khi ghi nhận. | Kiểm từ chối quyền và hủy xác nhận. |
| TRV-004 | Khám phá có bản đồ, danh sách, bộ lọc và lựa chọn gợi ý cá nhân. | Kiểm chuyển bản đồ/danh sách và bộ lọc rỗng. |
| TRV-005 | Bộ lọc địa điểm gồm du lịch, ăn uống, lưu trú, giao thông và dịch vụ thiết yếu. | Kiểm danh mục thiếu dữ liệu và mở chi tiết. |
| TRV-006 | Chi tiết địa điểm có ảnh, đánh giá, kinh nghiệm và nút dịch. | Kiểm ảnh lỗi, đánh giá rỗng và xem nguyên văn. |
| TRV-007 | Màn tìm bạn đồng hành có điểm đến, thời gian, ngôn ngữ, sở thích và phong cách. | Kiểm chưa đồng ý tham gia và không có kết quả. Chờ quyết định an toàn và tuổi. |
| TRV-008 | Màn tham gia hiển thị thông tin sẽ chia sẻ và nút dừng. Yêu cầu kết nối có chấp nhận hoặc từ chối. | Kiểm thu hồi đồng ý và quyền xem thông tin. |
| TRV-009 | Danh sách chuyến mở chi tiết cá nhân hoặc nhóm, địa điểm, ghi chú và tài liệu. | Kiểm tạo, mở chuyến rỗng và quyền thành viên. |
| TRV-010 | Lịch trình theo ngày có chỉnh sửa thủ công và xem trước gợi ý AI. | Kiểm sửa đồng thời và hủy gợi ý. |
| TRV-011 | Saved Places có danh sách cá nhân, nhóm và bản đồ. Cho thêm vào lịch trình. | Kiểm bỏ lưu và địa điểm không còn truy cập được. |
| TRV-012 | Nhật ký có dòng thời gian, ảnh, địa điểm và lựa chọn chia sẻ lên bảng tin. | Kiểm lưu riêng và hủy chia sẻ. |
| TRV-013 | Màn chi phí ghi số tiền, tiền tệ, ngân sách và chia nhóm. | Kiểm số tiền sai và tổng theo tiền tệ. Không có thanh toán. |
| TRV-014 | Tiện ích có tiền tệ, múi giờ, thời tiết, đơn vị và thông tin địa phương khi có dữ liệu. | Kiểm dữ liệu hết hạn hoặc chưa có. Provider chờ quyết định. |
| TRV-015 | Màn liên hệ tin cậy có thời hạn chia sẻ, nút dừng và thông tin khẩn cấp theo quốc gia. | Kiểm từ chối vị trí, hết hạn và thu hồi. Không hiển thị tọa độ chính xác công khai. |
| TRV-016 | Khám phá dịch vụ mở chi tiết marketplace và giữ lối vào giao dịch hiện có. | Kiểm quay lại và dịch vụ không còn khả dụng. |
| TRV-017 | Màn tải xuống liệt kê lịch trình, địa điểm, ghi chú, phrasebook và thông tin thiết yếu. | Kiểm tải lỗi, mở ngoại tuyến và xóa bản tải. |
| TRV-018 | Passport hiển thị huy hiệu, dấu mốc và thành tựu cá nhân. | Kiểm chưa có huy hiệu và phạm vi riêng tư. |

Hợp đồng API, quyền vị trí, thời hạn lưu giữ và quy tắc an toàn cần quyết định riêng. Chưa xác minh quyền ở backend hoặc chạy kiểm thử ứng dụng.
