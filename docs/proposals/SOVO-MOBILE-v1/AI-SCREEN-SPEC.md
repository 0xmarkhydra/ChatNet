# SOVO Mobile: đặc tả thiết kế AI và Interpretation

Phạm vi AI-001–016 theo [MASTER](https://github.com/0xmarkhydra/ChatNet/blob/b3f36621d3e61509926ffc5fd4eb6ad85cfad46d/docs/proposals/SOVO-MOBILE-v1/MASTER.md#7-ai--interpretation). Hiện trạng và phần thiếu có trong [ma trận](https://github.com/0xmarkhydra/ChatNet/blob/cbd4729481b10998f07e5738e324bd86978a30fb/docs/proposals/SOVO-MOBILE-v1/TRACEABILITY-20261220.md). Các màn dưới đây là đề xuất thiết kế.

Liên kết FigCraft chỉ trỏ đến khung liên quan, chưa xác nhận đủ trạng thái. NOT RUN nghĩa là chưa xác minh khung trực tiếp.

| Mã | Thiết kế màn hình | Kiểm tra thiết kế | FigCraft |
| --- | --- | --- | --- |
| AI-001 | Khám phá có lối vào Assistant. Chat và bài viết có hành động AI theo ngữ cảnh. | Kiểm ngữ cảnh trống và quay về nội dung gốc. | [78396](figcraft://node/78396) |
| AI-002 | Phiên dịch có chế độ nhấn để nói, tự động và đối diện. Hiển thị bên đang nói và nút dừng. | Kiểm từ chối mic, chuyển chế độ và dừng phiên. | [78700](figcraft://node/78700), [78830](figcraft://node/78830), [79032](figcraft://node/79032) |
| AI-003 | Bộ chọn ngôn ngữ có tự nhận diện và chọn thủ công. Hiển thị cặp ngôn ngữ hiện tại. | Kiểm nhận diện sai, đổi thủ công và mở lại ngữ cảnh. | [78830](figcraft://node/78830) |
| AI-004 | Màn phiên dịch nhận văn bản hoặc giọng nói. Có phụ đề và cỡ chữ điều chỉnh. | Kiểm nhập chữ, phụ đề dài và cỡ chữ lớn. | [79086](figcraft://node/79086) |
| AI-005 | Dịch ảnh mở chọn ảnh hoặc camera khi hỗ trợ. Cho xem vùng chữ và bản dịch trước khi lưu. | Kiểm từ chối quyền, ảnh không có chữ và lỗi nhận diện. | [79156](figcraft://node/79156) |
| AI-006 | Menu nội dung có dịch, viết lại, chọn giọng văn và gợi ý trả lời. Chỉ áp dụng khi người dùng chọn. | Kiểm bỏ gợi ý và giữ nguyên bản nháp. | [89594](figcraft://node/89594) |
| AI-007 | Hành động tóm tắt mở bản xem trước theo chat, tin chưa đọc, bài hoặc cộng đồng. | Kiểm phạm vi tóm tắt và lỗi tải nội dung. | NOT RUN |
| AI-008 | Assistant trong Travel có chọn chuyến đi và địa điểm làm ngữ cảnh. | Kiểm không chọn chuyến đi và thay đổi ngữ cảnh. | [78548](figcraft://node/78548) |
| AI-009 | Lịch sử có tìm kiếm, yêu thích, xóa và lưu vào Saved Messages. Đồng bộ là lựa chọn riêng. | Kiểm xóa mục, lịch sử rỗng và tắt đồng bộ. | [79410](figcraft://node/79410) |
| AI-010 | Phrasebook có nhóm tình huống, câu cá nhân và trạng thái tải xuống. | Kiểm mở bộ đã tải khi mất mạng và tải lỗi. | [79266](figcraft://node/79266) |
| AI-011 | Nút đọc có lựa chọn giọng, tốc độ và phát âm khi hỗ trợ. | Kiểm ngôn ngữ không có giọng và đổi tốc độ. | NOT RUN |
| AI-012 | Cài đặt chất lượng hiển thị chế độ tự động và lựa chọn thủ công. | Kiểm thay đổi khi mạng yếu và khôi phục tự động. | NOT RUN |
| AI-013 | Trước phiên, hiển thị dữ liệu sẽ dùng và nút đồng ý. Cài đặt có kiểm soát lịch sử. | Kiểm từ chối, rút đồng ý và mở lại phiên. | [79616](figcraft://node/79616) |
| AI-014 | Khi hết lượt, hiển thị giới hạn và lối vào nội dung đã tải. | Kiểm hết lượt, mất mạng và mở Phrasebook offline. | NOT RUN |
| AI-015 | Hành động thay đổi nội dung hoặc gửi dữ liệu có màn xem trước và xác nhận. | Kiểm hủy xác nhận và bảo đảm nội dung chưa thay đổi. | NOT RUN |
| AI-016 | Màn sử dụng hiển thị lượt và chi phí khi có dữ liệu. Không suy đoán số liệu còn thiếu. | Kiểm hết lượt và trạng thái chưa có số liệu. | NOT RUN |

Chưa chọn provider, quota hoặc thiết kế adapter. Cần quyết định riêng về dữ liệu gửi đi và lưu giữ. Không đưa khóa hoặc nội dung nhạy cảm vào nhật ký. Kiểm thử ứng dụng và duyệt thiết kế còn chưa chạy.

## Mã nguồn và kiểm thử tham chiếu

Liên kết trỏ đến một phần hiện hữu. Chưa xác nhận toàn bộ tiêu chí qua các test này. Xem [hợp đồng kỹ thuật](MOBILE-TECHNICAL-CONTRACTS.md).

| Mã | Mã nguồn | Kiểm thử |
| --- | --- | --- |
| AI-001 | [interpretation_screen.dart](../../../mobile/lib/features/interpretation/presentation/interpretation_screen.dart) | [interpretation_layout_test.dart](../../../mobile/test/interpretation_layout_test.dart) |
| AI-002 | [live_interpretation.dart](../../../mobile/lib/features/interpretation/presentation/live_interpretation.dart) | [interpretation_layout_test.dart](../../../mobile/test/interpretation_layout_test.dart) |
| AI-003 | [interpretation_languages.dart](../../../mobile/lib/features/interpretation/presentation/interpretation_screen/interpretation_languages.dart) | [interpretation_prefs_test.dart](../../../mobile/test/interpretation_prefs_test.dart) |
| AI-004 | [interpretation_page.dart](../../../mobile/lib/features/interpretation/presentation/interpretation_screen/interpretation_page.dart) | [interpretation_layout_test.dart](../../../mobile/test/interpretation_layout_test.dart) |
| AI-005 | NOT RUN | NOT RUN |
| AI-006 | NOT RUN | NOT RUN |
| AI-007 | NOT RUN | NOT RUN |
| AI-008 | NOT RUN | NOT RUN |
| AI-009 | [interpretation_session.dart](../../../mobile/lib/features/interpretation/presentation/interpretation_screen/interpretation_session.dart) | [interpretation_layout_test.dart](../../../mobile/test/interpretation_layout_test.dart) |
| AI-010 | [phrasebook_screen.dart](../../../mobile/lib/features/interpretation/presentation/phrasebook_screen.dart) | NOT RUN |
| AI-011 | [interpretation_screen.dart](../../../mobile/lib/features/interpretation/presentation/interpretation_screen.dart) | [interpretation_prefs_test.dart](../../../mobile/test/interpretation_prefs_test.dart) |
| AI-012 | NOT RUN | NOT RUN |
| AI-013 | [interpretation_page.dart](../../../mobile/lib/features/interpretation/presentation/interpretation_screen/interpretation_page.dart) | [interpretation_layout_test.dart](../../../mobile/test/interpretation_layout_test.dart) |
| AI-014 | [phrasebook_screen.dart](../../../mobile/lib/features/interpretation/presentation/phrasebook_screen.dart) | NOT RUN |
| AI-015 | NOT RUN | NOT RUN |
| AI-016 | [interpretation_session.dart](../../../mobile/lib/features/interpretation/presentation/interpretation_screen/interpretation_session.dart) | NOT RUN |
