# SOVO Mobile: đặc tả thiết kế Social và Community

Phạm vi SOC-001–016 theo [MASTER](https://github.com/0xmarkhydra/ChatNet/blob/b3f36621d3e61509926ffc5fd4eb6ad85cfad46d/docs/proposals/SOVO-MOBILE-v1/MASTER.md#6-social--community). Hiện trạng và phần thiếu có trong [ma trận](https://github.com/0xmarkhydra/ChatNet/blob/cbd4729481b10998f07e5738e324bd86978a30fb/docs/proposals/SOVO-MOBILE-v1/TRACEABILITY-20261220.md). Các màn dưới đây là đề xuất thiết kế.

Liên kết FigCraft chỉ trỏ đến khung liên quan, chưa xác nhận đủ trạng thái. NOT RUN nghĩa là chưa xác minh khung trực tiếp.

| Mã | Thiết kế màn hình | Kiểm tra thiết kế | FigCraft |
| --- | --- | --- | --- |
| SOC-001 | Bảng tin có bộ chọn Bạn bè, Đang theo dõi, Dành cho bạn và Du lịch. Giữ vị trí cuộn của từng bộ lọc khi quay lại. | Kiểm từng bộ lọc, danh sách rỗng và lỗi tải. | [60320](figcraft://node/60320) |
| SOC-002 | Bộ chọn thứ tự hiển thị Theo thời gian và Đề xuất. Hiển thị lựa chọn hiện tại trong bộ lọc. | Kiểm chuyển thứ tự khi đang tải và khi làm mới. | NOT RUN |
| SOC-003 | Composer có văn bản, ảnh, video, địa điểm, bình chọn và link. Xem trước trước khi đăng. | Kiểm tệp lỗi, bình chọn thiếu lựa chọn và hủy đăng. | [67300](figcraft://node/67300) |
| SOC-004 | Bài hiển thị theo loại nội dung. Ảnh du lịch có vùng ảnh lớn và thông tin địa điểm. | Kiểm ảnh dọc, ngang, nhiều ảnh và nội dung chỉ có chữ. | [67132](figcraft://node/67132) |
| SOC-005 | Khay Story mở trình xem 24 giờ. Có trả lời, dịch, địa điểm và Highlights trên hồ sơ. | Kiểm Story hết hạn, trả lời lỗi và mở bản gốc. | [67864](figcraft://node/67864), [67968](figcraft://node/67968) |
| SOC-006 | Video ngắn mở trình xem dọc từ bài. Có phát, tạm dừng, âm thanh và nút quay lại. | Kiểm mất mạng, video lỗi và quay lại vị trí bảng tin. | [68384](figcraft://node/68384) |
| SOC-007 | Bài có reaction, bình luận theo nhánh, nhắc tên, chia sẻ và lưu vào bộ sưu tập. | Kiểm quyền chia sẻ, trả lời nhánh và lỗi lưu. | [67480](figcraft://node/67480), [93164](figcraft://node/93164) |
| SOC-008 | [feed_post_detail_data.dart](../../../mobile/lib/features/feed/presentation/feed_post_detail/feed_post_detail_data.dart) | [feed_comment_translation_test.dart](../../../mobile/test/feed_comment_translation_test.dart) |
| SOC-009 | Khám phá cộng đồng theo chủ đề, địa điểm hoặc quốc gia. Thẻ ghi rõ công khai hoặc riêng tư. | Kiểm cộng đồng riêng tư khi chưa tham gia và khi yêu cầu đang chờ. | [66640](figcraft://node/66640), [66772](figcraft://node/66772) |
| SOC-010 | Trang cộng đồng có Bài viết, Chủ đề, Sự kiện và lối vào chat nhóm liên kết. | Kiểm từng mục, quyền thành viên và chat chưa liên kết. | [66772](figcraft://node/66772) |
| SOC-011 | [feed_screen_composer.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_composer.dart) | [feed_post_compose_figcraft_test.dart](../../../mobile/test/feed_post_compose_figcraft_test.dart) |
| SOC-012 | Composer có xem trước, địa điểm, chủ đề và gợi ý viết, dịch, hashtag. Người dùng chọn áp dụng từng gợi ý. | Kiểm bỏ gợi ý, giữ bản nháp và lỗi gợi ý. | NOT RUN |
| SOC-013 | Màn Đã lưu có bài và bộ sưu tập. Có lối vào Saved Messages khi phù hợp. | Kiểm lưu, chuyển bộ sưu tập, bỏ lưu và bài không còn truy cập được. | [68708](figcraft://node/68708) |
| SOC-014 | Sự kiện có chi tiết, phạm vi, thời gian, đăng ký và lối vào chat liên kết. | Kiểm sự kiện riêng tư, hết hạn và đăng ký lỗi. | [68550](figcraft://node/68550) |
| SOC-015 | [moderation_appeal_screen.dart](../../../mobile/lib/features/feed/presentation/screens/moderation_appeal_screen.dart) | [notification_kinds_test.dart](../../../mobile/test/notification_kinds_test.dart) |
| SOC-016 | NOT RUN | NOT RUN |

Quyền xem và thao tác cần được backend kiểm tra cho từng bài. Thiết kế chưa xác nhận quyền backend hoặc các API còn thiếu. Kiểm thử ứng dụng và duyệt thiết kế còn chưa chạy.

## Mã nguồn và kiểm thử tham chiếu

Liên kết trỏ đến một phần hiện hữu. Chưa xác nhận toàn bộ tiêu chí qua các test này. Xem [hợp đồng kỹ thuật](MOBILE-TECHNICAL-CONTRACTS.md).

| Mã | Mã nguồn | Kiểm thử |
| --- | --- | --- |
| SOC-001 | [feed_screen.dart](../../../mobile/lib/feed_screen.dart) | [feed_friends_scope_test.dart](../../../mobile/test/feed_friends_scope_test.dart) |
| SOC-002 | [feed_screen_load.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_load.dart) | [feed_ranked_page_test.dart](../../../mobile/test/feed_ranked_page_test.dart) |
| SOC-003 | [feed_screen_composer.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_composer.dart) | [feed_post_compose_figcraft_test.dart](../../../mobile/test/feed_post_compose_figcraft_test.dart) |
| SOC-004 | [feed_screen_post.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_post.dart) | [feed_newsfeed_parity_test.dart](../../../mobile/test/feed_newsfeed_parity_test.dart) |
| SOC-005 | [feed_story_viewer.dart](../../../mobile/lib/feed_story_viewer.dart) | [feed_story_figcraft_test.dart](../../../mobile/test/feed_story_figcraft_test.dart), [feed_story_create_sheet_test.dart](../../../mobile/test/feed_story_create_sheet_test.dart) |
| SOC-006 | [feed_video_preview.dart](../../../mobile/lib/features/feed/presentation/widgets/feed_video_preview.dart) | NOT RUN |
| SOC-007 | [feed_screen_post.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_post.dart) | [feed_post_reaction_optimistic_test.dart](../../../mobile/test/feed_post_reaction_optimistic_test.dart), [feed_threads_test.dart](../../../mobile/test/feed_threads_test.dart) |
| SOC-008 | [feed_screen_actions.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_actions.dart) | [feed_comment_translation_test.dart](../../../mobile/test/feed_comment_translation_test.dart) |
| SOC-009 | [travel_community_screen.dart](../../../mobile/lib/features/discover/presentation/travel_community_screen.dart) | [travel_community_test.dart](../../../mobile/test/travel_community_test.dart) |
| SOC-010 | [travel_community_detail.dart](../../../mobile/lib/features/discover/presentation/travel_community_detail.dart) | [feed_community_posts_retry_test.dart](../../../mobile/test/feed_community_posts_retry_test.dart) |
| SOC-011 | [feed_screen_composer.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_composer.dart) | NOT RUN |
| SOC-012 | [feed_screen_composer.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_composer.dart) | [feed_post_compose_figcraft_test.dart](../../../mobile/test/feed_post_compose_figcraft_test.dart) |
| SOC-013 | [feed_screen_post_options.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_post_options.dart) | [profile_saved_posts_figcraft_test.dart](../../../mobile/test/profile_saved_posts_figcraft_test.dart) |
| SOC-014 | [event_detail_screen.dart](../../../mobile/lib/features/feed/presentation/screens/event_detail_screen.dart) | [event_detail_screen_test.dart](../../../mobile/test/event_detail_screen_test.dart), [events_rsvp_failure_test.dart](../../../mobile/test/events_rsvp_failure_test.dart) |
| SOC-015 | [moderation_appeal_screen.dart](../../../mobile/lib/features/feed/presentation/screens/moderation_appeal_screen.dart) | [feed_report_feedback_test.dart](../../../mobile/test/feed_report_feedback_test.dart) |
| SOC-016 | [feed_screen_post.dart](../../../mobile/lib/features/feed/presentation/feed_screen/feed_screen_post.dart) | NOT RUN |
