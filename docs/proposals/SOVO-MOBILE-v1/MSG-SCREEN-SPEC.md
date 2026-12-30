# SOVO Mobile: đặc tả thiết kế Messaging và Calling

Phạm vi MSG-001–014 theo [MASTER](https://github.com/0xmarkhydra/ChatNet/blob/b3f36621d3e61509926ffc5fd4eb6ad85cfad46d/docs/proposals/SOVO-MOBILE-v1/MASTER.md#5-messaging--calling). Hiện trạng lấy từ [ma trận](https://github.com/0xmarkhydra/ChatNet/blob/cbd4729481b10998f07e5738e324bd86978a30fb/docs/proposals/SOVO-MOBILE-v1/TRACEABILITY-20261220.md). Lối vào và Back theo [đặc tả điều hướng](IA-ROUTES-FLOWS.md). Các màn dưới đây là đề xuất thiết kế.

Liên kết FigCraft chỉ trỏ đến khung liên quan, chưa xác nhận đủ trạng thái. NOT RUN nghĩa là chưa xác minh khung trực tiếp.

| Mã | Thiết kế màn hình | Kiểm tra thiết kế | FigCraft |
| --- | --- | --- | --- |
| MSG-001 | Hộp thư có bộ lọc mặc định và thư mục. Màn chỉnh thư mục cho phép đổi tên, chọn hội thoại và lưu. | Kiểm thư mục rỗng, đổi tên, hủy chỉnh sửa và quay lại hộp thư. | [85200](figcraft://node/85200) |
| MSG-002 | Gom tin cùng người gửi thành cụm. Hiển thị tên và ảnh ở đầu cụm, thời gian ở cuối cụm. | Kiểm cụm qua mốc thời gian, đổi người gửi và ngày mới. Giữ thứ tự tin. | [61982](figcraft://node/61982) |
| MSG-003 | Composer có nút đính kèm, dịch và gợi ý viết. Hiển thị bản xem trước và nút bỏ từng tệp. | Kiểm nháp, lỗi tệp, hủy gợi ý và xác nhận trước khi gửi nội dung đã sửa. | [62858](figcraft://node/62858), [89594](figcraft://node/89594) |
| MSG-004 | Menu tin có ghim, chuyển tiếp, sửa, thu hồi, hẹn giờ, nhắc lại, lưu và xóa phía tôi theo quyền. | Kiểm menu theo người gửi và trạng thái tin. Xác nhận thao tác xóa hoặc thu hồi. | [86974](figcraft://node/86974), [87280](figcraft://node/87280) |
| MSG-005 | Dưới bản dịch có nút xem nguyên văn. Cài đặt hội thoại hiển thị lựa chọn dịch hiện tại. | Kiểm bật/tắt dịch, lỗi dịch và chuyển qua lại giữa hai bản. | [76468](figcraft://node/76468) |
| MSG-006 | Tin thoại có dạng sóng, thời lượng, tốc độ và nút mở bản chép lời hoặc bản dịch khi có. | Kiểm đang tải, phát, tạm dừng, đổi tốc độ và lỗi chép lời. | [90032](figcraft://node/90032) |
| MSG-007 | Thông tin nhóm có thành viên, quyền, link mời, yêu cầu vào nhóm, chủ đề và bình chọn. | Kiểm vai trò thành viên và quản trị viên, link hết hạn, duyệt và từ chối. | [79778](figcraft://node/79778), [80818](figcraft://node/80818), [81292](figcraft://node/81292) |
| MSG-008 | Thư viện có tab ảnh/video, tệp và link. Ô tìm kiếm và mục dung lượng nằm trong màn thư viện. | Kiểm màn hẹp, không có kết quả, tải thêm và mở tin gốc. | [88636](figcraft://node/88636), [63410](figcraft://node/63410) |
| MSG-009 | Saved Messages là hội thoại cá nhân cho ghi chú, tệp, địa điểm và bản dịch. | Kiểm lưu từ menu tin, tìm lại, xóa và lỗi lưu. | [64592](figcraft://node/64592) |
| MSG-010 | Màn gọi có điều khiển mic, camera, kết thúc và thu nhỏ. PiP chỉ hiện khi thiết bị hỗ trợ. | Kiểm từ chối quyền, mất kết nối, thu nhỏ và trở lại cuộc gọi. | [76956](figcraft://node/76956), [77668](figcraft://node/77668) |
| MSG-011 | Bảng cài đặt cuộc gọi có ngôn ngữ phụ đề và tùy chọn phiên dịch hai chiều. Hiển thị trạng thái bật và tắt. | Kiểm đổi ngôn ngữ, tắt phiên dịch và lỗi phụ đề trong cuộc gọi. | [78218](figcraft://node/78218), [77164](figcraft://node/77164) |
| MSG-012 | Lịch sử gọi mở từ Chat và hồ sơ liên hệ. Từ hội thoại, mở danh sách lọc theo liên hệ. | Kiểm cuộc gọi nhỡ, danh sách rỗng và quay lại đúng nguồn. | [78038](figcraft://node/78038), [91086](figcraft://node/91086) |
| MSG-013 | Thông tin hội thoại có khóa, thời hạn tự hủy và tùy chọn ẩn nội dung thông báo. Hiển thị phạm vi áp dụng trước khi xác nhận. | Kiểm hủy xác nhận và trạng thái khi thiết bị mất mạng. Hành vi khóa và tự hủy chờ ma trận E2EE. | [64158](figcraft://node/64158), [90272](figcraft://node/90272) |
| MSG-014 | Composer mở chọn địa điểm và thời hạn chia sẻ. Hiển thị người nhận, thời điểm hết hạn và nút dừng chia sẻ. | Kiểm từ chối quyền vị trí, hết hạn và thu hồi. Quy tắc lưu vị trí còn chờ quyết định. | NOT RUN |

Tin đang chờ máy chủ xác nhận hiển thị trạng thái chờ. Khi mất mạng, giữ nháp và cho phép thử lại khi phù hợp. Chỉ hiển thị đã gửi sau khi nhận ACK. Kiểm mất mạng trước ACK, kết nối lại và tránh hiển thị trùng.

Ma trận E2EE, quyền gọi và thời hạn vị trí còn cần quyết định. Chưa duyệt thiết kế trên thiết bị hoặc chạy kiểm thử ứng dụng.

## Mã nguồn và kiểm thử tham chiếu

Liên kết trỏ đến một phần hiện hữu. Chưa xác nhận toàn bộ tiêu chí qua các test này. Xem [hợp đồng kỹ thuật](MOBILE-TECHNICAL-CONTRACTS.md) và [chat offline](OFFLINE-CHAT-CONTRACT.md).

| Mã | Mã nguồn | Kiểm thử |
| --- | --- | --- |
| MSG-001 | [inbox_folders_screen.dart](../../../mobile/lib/features/chat/presentation/inbox_folders_screen.dart) | [soco_dark_inbox_folders_test.dart](../../../mobile/test/soco_dark_inbox_folders_test.dart) |
| MSG-002 | [chat_screen_bubble.dart](../../../mobile/lib/features/chat/presentation/chat_screen/chat_screen_bubble.dart) | [chat_cluster_figcraft_test.dart](../../../mobile/test/chat_cluster_figcraft_test.dart) |
| MSG-003 | [chat_screen_composer.dart](../../../mobile/lib/features/chat/presentation/chat_screen/chat_screen_composer.dart) | [composer_translate_test.dart](../../../mobile/test/composer_translate_test.dart), [composer_pending_attachment_integration_test.dart](../../../mobile/test/composer_pending_attachment_integration_test.dart) |
| MSG-004 | [chat_screen_message_edits.dart](../../../mobile/lib/features/chat/presentation/chat_screen/chat_screen_message_edits.dart) | [message_actions_figcraft_test.dart](../../../mobile/test/message_actions_figcraft_test.dart), [message_resend_test.dart](../../../mobile/test/message_resend_test.dart) |
| MSG-005 | [conversation_translation_section.dart](../../../mobile/lib/features/chat/presentation/widgets/conversation_translation_section.dart) | [chat_translation_settings_figcraft_test.dart](../../../mobile/test/chat_translation_settings_figcraft_test.dart) |
| MSG-006 | [soco_voice_recorder_controls.dart](../../../mobile/lib/features/chat/presentation/widgets/soco_voice_recorder_controls.dart) | [chat_voice_playback_speed_test.dart](../../../mobile/test/chat_voice_playback_speed_test.dart), [voice_recorder_controls_test.dart](../../../mobile/test/voice_recorder_controls_test.dart) |
| MSG-007 | [group_admin_screens.dart](../../../mobile/lib/features/chat/presentation/group_admin_screens.dart) | [group_admin_screens_test.dart](../../../mobile/test/group_admin_screens_test.dart), [group_poll_figcraft_test.dart](../../../mobile/test/group_poll_figcraft_test.dart) |
| MSG-008 | [conversation_details_screen.dart](../../../mobile/lib/features/chat/presentation/conversation_details_screen.dart) | [chat_shared_content_figcraft_test.dart](../../../mobile/test/chat_shared_content_figcraft_test.dart), [chat_shared_tab_loading_test.dart](../../../mobile/test/chat_shared_tab_loading_test.dart) |
| MSG-009 | [saved_messages_screen.dart](../../../mobile/lib/features/chat/presentation/saved_messages_screen.dart) | [chat_records_test.dart](../../../mobile/test/chat_records_test.dart) |
| MSG-010 | [call_surface.dart](../../../mobile/lib/call_surface.dart) | [widget_test.dart](../../../mobile/test/widget_test.dart) |
| MSG-011 | [call_translation_settings_screen.dart](../../../mobile/lib/call_translation_settings_screen.dart) | [call_translation_settings_figcraft_test.dart](../../../mobile/test/call_translation_settings_figcraft_test.dart) |
| MSG-012 | [call_history_screen.dart](../../../mobile/lib/call_history_screen.dart) | [chat_call_history_scope_test.dart](../../../mobile/test/chat_call_history_scope_test.dart), [contact_call_history_entry_test.dart](../../../mobile/test/contact_call_history_entry_test.dart) |
| MSG-013 | [chat_lock_screens.dart](../../../mobile/lib/features/chat/presentation/chat_lock_screens.dart) | [chat_lock_test.dart](../../../mobile/test/chat_lock_test.dart) |
| MSG-014 | [live_location_sender.dart](../../../mobile/lib/features/chat/data/live_location_sender.dart) | [chat_records_test.dart](../../../mobile/test/chat_records_test.dart) |
