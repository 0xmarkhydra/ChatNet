# Threat model đề xuất — E2EE mobile

Trạng thái: DRAFT. SOCCO-250. Phạm vi tiếp nối [threat model ChatNet](../../06-security/THREAT_MODEL.md) và [ADR mobile](E2EE-MOBILE-DECISION.md). Baseline `8fd4c409`. Mọi ca nghiệm thu dưới đây đều NOT RUN.

## Tài sản và ranh giới tin cậy

Tài sản gồm khóa định danh thiết bị, KeyPackage, trạng thái epoch, nội dung và media, index tìm kiếm, outbox, dữ liệu khôi phục và metadata. Thiết bị hợp lệ giữ khóa và giải mã nội dung. API, relay, kho media, push provider và AI provider thuộc ranh giới bên ngoài thiết bị. Kẻ tấn công gồm tài khoản bị xâm nhập, thành viên đã bị loại, máy chủ hoặc provider bị xâm nhập, thiết bị mất hoặc app/dependency bị xâm nhập. Thiết bị bị chiếm quyền hoàn toàn vẫn có thể làm lộ nội dung đã giải mã.

## Rủi ro và tiêu chí kiểm tra

| Rủi ro | Kiểm soát đề xuất | Ca nghiệm thu cần có |
| --- | --- | --- |
| Giả mạo hoặc thay khóa thiết bị | Xác minh thiết bị và khóa, kiểm tra chữ ký, có cảnh báo thay đổi | Thiết bị giả, KeyPackage hết hạn và chữ ký không hợp lệ đều bị từ chối |
| Thành viên hoặc thiết bị đã thu hồi đọc nội dung mới | Epoch và rekey theo thay đổi thành viên, kiểm tra trạng thái thu hồi | Sau rekey, thiết bị đã loại không giải mã được tin mới |
| Relay bỏ, đảo hoặc phát lại bản ghi | Kiểm tra epoch, xác thực bản ghi, xử lý lệch thứ tự có giới hạn | Replay, bản ghi lỗi và đảo thứ tự không tạo tin trùng hoặc chuyển epoch sai |
| Downgrade hoặc gửi nhầm plaintext | Kiểm tra chế độ và khả năng client trước gửi, kể cả retry | Trạng thái không rõ, đổi phiên hoặc client thiếu khả năng không phát request plaintext |
| AI/search/push làm lộ nội dung | Chặn gửi plaintext, index cục bộ, push generic | Fixture kiểm network payload, log, notification, search index và provider stub |
| Mất thiết bị, khóa local hoặc backup bị đọc | Kho khóa được OS bảo vệ, khóa riêng từng tài khoản, thiết kế recovery độc lập | Đổi tài khoản, khóa UI, thu hồi thiết bị, thử restore backup không gây lộ dữ liệu |
| Media bị truy cập bên ngoài hội thoại | Mã hóa trước upload, quản lý key, quyền tải và thu hồi theo epoch | File và thumbnail ở server là ciphertext; thiết bị không có key không xem được |
| Cache/outbox ghi nhầm phiên hoặc gửi lại sau thu hồi | Ràng buộc tài khoản, thiết bị, hội thoại, epoch; tách ciphertext đã xác nhận | Đổi phiên và reconnect khi pending không gửi nhầm hoặc làm lộ plaintext |
| Tự hủy hoặc xóa tạo kỳ vọng quá mức | Xóa cache và index theo chính sách, hiển thị giới hạn bản sao | Thiết bị offline đồng bộ trạng thái xóa; tài liệu nêu giới hạn screenshot và bản sao |
| Consent bị rút hoặc export ngoài phạm vi | Xử lý chia sẻ theo hành động rõ ràng, riêng cuộc gọi/dịch thoại | Rút consent và đổi đích trong khi pending không tiếp tục chuyển dữ liệu ra provider |

## Điều kiện trước khi mở pilot mobile

Product duyệt ma trận tính năng. Security duyệt protocol/library, thiết kế lưu key, rekey và recovery theo ADR riêng. Kiểm thử client tương thích Web/native, thiết bị thật, offline/reconnect và negative authorization bằng fixture cô lập. Review mật mã độc lập và bằng chứng không rò plaintext qua API, storage, push, analytics hoặc provider. Ghi SHA và PASS/FAIL/BLOCKED/NOT RUN cho từng ca. Chưa có bằng chứng thực thi hoặc phê duyệt trong đợt tài liệu này.
