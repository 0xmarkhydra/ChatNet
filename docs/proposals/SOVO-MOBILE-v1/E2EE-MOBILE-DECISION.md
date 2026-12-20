# ADR đề xuất — E2EE trên mobile

Trạng thái: DRAFT, chờ Product và Security duyệt. SOCCO-250, ARC-012, MSG-013. Baseline `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`.

## Bối cảnh

[ADR-0005](../../09-decisions/0005-mls-e2ee-opt-in-pilot.md) ghi nhận pilot MLS tự nguyện trên Web. [Trạng thái E2EE](../../06-security/E2EE_MLS_STATUS.md) nêu các khoảng trống về thiết bị, nhóm, media và recovery. Mobile hiện đọc trạng thái qua `mobile/lib/data/chat_local_state.dart:117` để chặn trả lời Story vào hội thoại chưa xác minh là legacy. `mobile/test/story_reply_reference_test.dart` có fixture liên quan. Chưa xác minh một client MLS native hoàn chỉnh.

## Quyết định đề xuất

Giữ E2EE mobile dưới feature gate và consent riêng cho hội thoại, mặc định tắt đến khi có nghiệm thu độc lập. Khi trạng thái mã hóa không xác định hoặc client thiếu khả năng, chặn gửi và báo rõ giới hạn. Máy chủ chỉ chuyển tiếp ciphertext và metadata cần thiết cho phạm vi E2EE. Tắt xử lý nội dung phía server trong hội thoại E2EE. AI chạy tại thiết bị là phương án tương lai, cần ADR riêng về model, hiệu năng, quyền riêng tư và package. Không tự downgrade.

| Tính năng | Chế độ E2EE đề xuất | Điều kiện |
| --- | --- | --- |
| Nhắn tin văn bản | Chạy được | Client đã xác minh thiết bị, epoch, consent và hỗ trợ giao thức |
| AI tóm tắt, dịch, phân tích nội dung | Tắt phía server | Không gửi plaintext từ hội thoại E2EE; AI tại thiết bị chỉ sau phê duyệt riêng |
| Khóa hội thoại, tự hủy | Giới hạn | Khóa UI và lưu trữ cục bộ riêng; tự hủy không bảo đảm xóa bản sao từ thiết bị khác |
| Tìm kiếm nội dung | Giới hạn | Index cục bộ có bảo vệ; server không nhận nội dung truy vấn hoặc index đã giải mã |
| Sync và offline | Giới hạn | Ciphertext và metadata tối thiểu; retry gắn đúng hội thoại, thiết bị và epoch |
| Story reply, forward, share | Giới hạn | Chặn nếu không xác minh đích và chế độ mã hóa; xác nhận rõ khi chia sẻ ra ngoài phạm vi |
| Media, preview, attachment | Tắt đến khi nghiệm thu | Mã hóa tại thiết bị, key gắn với hội thoại và kiểm tra quyền khi tải |
| Push và thông báo | Giới hạn | Nội dung generic, không gửi plaintext hoặc preview tự động |
| Cuộc gọi và dịch thoại | Tách riêng khỏi phạm vi | Giao thức media và consent riêng, theo tài liệu quyền riêng tư dịch |
| Thiết bị mới, nhóm, recovery | Tắt đến khi nghiệm thu | Xác minh danh tính, rekey, thu hồi và khôi phục an toàn |

Các trạng thái trên mô tả chính sách đề xuất sau khi E2EE được nghiệm thu. Runtime mobile hiện tại ở mỗi mục: NOT RUN. Không thay đổi API hoặc package trong đợt này.

## Phương án và quyết định mở

- Tắt AI server trong E2EE là lựa chọn đề xuất cho đợt đầu vì không cần chuyển khóa hoặc plaintext ra khỏi thiết bị.
- AI tại thiết bị cần đánh giá riêng khả năng chạy offline, bộ nhớ và dữ liệu local. Không có cam kết triển khai.
- Product và Security cần duyệt phạm vi pilot, các tính năng bị giới hạn, UX khi thiết bị không tương thích, quy trình recovery và chính sách thông báo.
- Tham chiếu [threat model mobile](E2EE-MOBILE-THREAT-MODEL.md), [RFC 9420](https://www.rfc-editor.org/rfc/rfc9420), [quyền riêng tư dịch](../../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md).
