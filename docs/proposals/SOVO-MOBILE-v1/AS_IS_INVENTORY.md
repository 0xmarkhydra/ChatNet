# S02: Kiểm kê màn hình và API mobile

Nguồn: `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`. Đây là kiểm kê source. Ảnh thiết bị, quyền hệ điều hành và luồng chạy trên thiết bị chưa được kiểm tra, ghi `NOT RUN`. Không dùng thay đổi chưa commit ở worktree khác.

## Màn hình

Đường dẫn vào là điều hướng Flutter. API trong bảng là các endpoint tiêu biểu đã thấy trong source, gồm cả các phần tách của màn hình. Quyền đối tượng phía server và từng trạng thái còn cần đối chiếu riêng.

| Màn và source | Lối vào | API hoặc phụ thuộc | Trạng thái và quyền |
| --- | --- | --- | --- |
| Auth `mobile/lib/auth_screen.dart:16` | `app.dart:303`, khi chưa có phiên | `POST /api/auth/login`; luồng đăng ký và OTP dùng API phiên | Đăng nhập, lỗi nhập liệu, OTP; chưa kiểm tra thiết bị |
| Chat `mobile/lib/chat_screen.dart:79` | `home_shell.dart:490` | `/api/conversations`, `/api/conversations/{id}/messages`, `/api/preferences`; SSE | Hộp thư, phòng, phân trang, gửi chờ; phiên và quyền thành viên |
| Thư mục chat `mobile/lib/features/chat/presentation/inbox_folders_screen.dart:10` | Chưa xác nhận lối vào màn riêng | `/api/conversation-categories` | Tải, lỗi, tạo/sửa; phiên |
| Chi tiết hội thoại `mobile/lib/features/chat/presentation/conversation_details_screen.dart:21` | `presentation/chat_information_sheet.dart:354` | Dữ liệu hội thoại và callback từ Chat | Chi tiết và thao tác theo vai trò; quyền từng thao tác cần rà |
| Danh bạ `mobile/lib/contacts_screen.dart:28` | `home_shell.dart:554` | `/api/contacts`, `/api/friends/requests`, `/api/friends/{id}` | Tải, lỗi, yêu cầu kết bạn; phiên |
| Khám phá `mobile/lib/explore_screen.dart:24` | `home_shell.dart:641` | `/api/users/suggestions`, `/api/feed/topics`, `/api/groups/public` | Gợi ý, rỗng, lỗi/thử lại; phiên. Test phân biệt `mutualGroups` và `mutualFriends` |
| Gần đây `mobile/lib/discover_screen.dart:16` | `explore_screen.dart:964` | `/api/users/nearby`, `/api/friends` | Vị trí cần quyền hệ điều hành; lỗi tạm thời và từ chối cần test trên thiết bị |
| Bảng tin `mobile/lib/feed_screen.dart:44` | `home_shell.dart:582` | `/api/posts`, `/api/stories`, `/api/feed/reports`; SSE | Tải, rỗng, lỗi, đăng bài; phiên. Vị trí bài đăng hỏi quyền khi dùng |
| Chợ `mobile/lib/features/market/presentation/market_screen.dart:46` | `home_shell.dart:598` | `/api/marketplace/products`, `/cart`, `/orders` dưới cùng tiền tố marketplace | Danh sách, giỏ hàng, lỗi đặt hàng; phiên và quyền đơn hàng |
| Chi tiết sản phẩm `mobile/lib/features/market/presentation/market_product_detail_screen.dart:12` | `market_screen.dart:574` | Nhận sản phẩm từ Chợ; mở cửa hàng | Ảnh thiếu/lỗi; quyền thao tác cần rà |
| Cửa hàng `mobile/lib/features/market/presentation/market_shop_screen.dart:13` | `market_product_detail_screen.dart:222` | Nhận dữ liệu cửa hàng từ chi tiết | Danh sách sản phẩm; quyền cần rà |
| Theo dõi đơn `mobile/lib/features/market/presentation/market_order_tracking_screen.dart:12` | `market_screen.dart:1078,1148` | Nhận đơn từ Chợ | Trạng thái theo đơn; dữ liệu người giao cần xác minh |
| Cá nhân `mobile/lib/profile_screen.dart:29` | `home_shell.dart:610` | `/api/profile`, `/api/profile/media`, `/api/privacy`, `/api/preferences` | Chỉnh hồ sơ, quyền riêng tư, tùy chọn; phiên |
| Phiên và bảo mật `mobile/lib/features/settings/presentation/security_sessions_screen.dart:9` | `profile_screen.dart:1180` | `/api/auth/sessions/list`, `/api/auth/sessions/revoke`, `/api/privacy` | Tải, lỗi, thu hồi phiên; phiên đã xác thực |
| Du lịch `mobile/lib/features/profile/presentation/travel_screen.dart:30` | `profile_screen.dart:1217` | `/api/feed/travel`, `/api/feed/places` | Chuyến đi, địa điểm, nhật ký; quyền từng chuyến cần rà |
| Tìm kiếm `mobile/lib/features/search/presentation/global_search_screen.dart:17` | `home_shell.dart:144` | `/api/chat/search`, `/api/users/search`, `/api/posts` | Tải, rỗng, lỗi; phiên |
| Lịch sử gọi `mobile/lib/call_history_screen.dart:13` | `contacts_screen.dart:997` | `/api/conversations?limit=100`; `loading` và `error` trong màn | Tải, rỗng, lỗi/thử lại; phiên |
| Tùy chọn dịch cuộc gọi `mobile/lib/call_translation_settings_screen.dart:12` | `contacts_screen.dart:1004` | `/api/calls/translation/languages` | Tải ngôn ngữ; phiên |
| Phiên dịch `mobile/lib/features/interpretation/presentation/interpretation_screen.dart:24` | `live_interpretation.dart:12` | `/api/translate`; phụ thuộc phiên gọi | Trạng thái dịch và quyền micro/camera cần kiểm trên thiết bị |

## Luồng con

Đường dẫn source trong bảng tính từ `mobile/lib/`. Trạng thái lấy từ source. Ảnh và quyền trên thiết bị của mọi dòng đều `NOT RUN`. Quyền phía server cần xác minh theo tài khoản và đối tượng.

| Luồng và source | Lối vào | API hoặc phụ thuộc | Trạng thái và quyền |
| --- | --- | --- | --- |
| Thư mục `features/chat/presentation/screens/chat_screen_folders.dart:8,35,173` | Chat, chọn thư mục | `GET /api/conversation-categories`, `/api/conversations?category=…` | Tải theo trang, đổi thư mục; phiên và hội thoại |
| Tìm tin `features/chat/presentation/screens/chat_screen_message_search.dart:109,152` | Chat, tìm trong hội thoại | `/api/conversations/{id}/messages` | Tìm kiếm, phân trang; quyền thành viên cần xác minh |
| Ghim tin `features/chat/presentation/screens/chat_screen_pins.dart:46,115` | Chat, danh sách ghim | `/api/conversations/{id}/pins`, `/api/messages/{id}/pin` | Tải và cập nhật ghim; quyền theo hội thoại |
| Thông báo `features/chat/presentation/screens/chat_screen_conversation_settings.dart:44,55` | Chat, cài đặt hội thoại | `GET/PUT /api/conversations/{id}/notification-settings` | Tải và đổi tùy chọn; phiên người dùng |
| Thành viên và ảnh `features/chat/presentation/screens/chat_screen_conversation_settings.dart:307,324` | Chat, thông tin hội thoại | `/api/conversations/{id}/members`, `/avatar` | Đọc `canUpdateAvatar`; quyền server chưa xác minh |
| Nội dung chung `features/chat/presentation/widgets/shared_content_sheet.dart:74` | Thông tin hội thoại | `/api/conversations/{id}/shared` | Tải theo loại và kênh; quyền thành viên cần xác minh |
| Chia sẻ bài `feed_post_share_sheet.dart:81,90,145,167` | Bảng tin, chia sẻ bài | `/api/posts/{id}/repost`, `/api/conversations`, `/api/conversations/{id}/messages` | Chia sẻ lại hoặc gửi vào chat; quyền đích cần xác minh |
| Đăng bài và Story `features/feed/presentation/screens/feed_screen_publishing.dart:90,133,149` | Bảng tin, tạo nội dung | `POST /api/posts`, `POST /api/stories` | Đăng, lỗi; bài công khai có thể hỏi vị trí qua `public_post_location.dart:19` |
| Xem Story `feed_story_viewer.dart:321,403,672,821` | Bảng tin, mở Story | `/api/stories/{id}/like`, `/view`, `/api/feed/reports` | Xem, cảm xúc, báo cáo; quyền xem theo Story cần xác minh |
| Phục hồi bài `features/feed/presentation/widgets/feed_recovery_sheet.dart:105,247` | Bảng tin, mở mục phục hồi | `FeedCreateIntent` với `/api/posts` hoặc `/api/stories` | Chọn nội dung chờ; xác nhận phiên và trạng thái khi gửi |
| Địa điểm `features/discover/presentation/place_page.dart:116,149,175` | Khám phá, chọn địa điểm | `/api/feed/places`, `/api/feed/places/{id}/save`, Geolocator | Tìm, lưu, từ chối vị trí; quyền vị trí hệ điều hành |
| Bài tại địa điểm `features/discover/presentation/place_posts.dart:33,98` | Chi tiết địa điểm | `/api/feed/places/{id}`, `POST /api/feed/reports` | Tải và báo cáo; quyền đối tượng cần xác minh |
| Bản đồ `features/map/presentation/soco_map_view.dart:99` | Mở bản đồ trong luồng địa điểm | Geolocator | Kiểm tra quyền trước khi lấy vị trí; chưa bật GPS |
| Bài đã lưu `presentation/profile_timeline.dart:105` | Hồ sơ, danh sách đã lưu | `/api/posts?scope=saved` | Tải theo trang; phiên người dùng |
| Ghi chú và Story nổi bật `profile_extras.dart:81,102,149,191` | Hồ sơ, mục phụ | `/api/profile/note`, `/api/stories/highlights` | Đọc và cập nhật; quyền sở hữu cần xác minh |
| Thông báo kết bạn `notification_sheet.dart:114,115` | Mở bảng thông báo | `/api/friends/{id}`, `/api/friends/{id}/accept` | Đọc hoặc chấp nhận lời mời; phiên người nhận |
## Màn và sheet bổ sung

Ảnh thiết bị và quyền hệ điều hành đều `NOT RUN`. Lối vào và trạng thái dưới đây đối chiếu từ source.

| Màn và source | Lối vào | API hoặc phụ thuộc | Trạng thái và quyền |
| --- | --- | --- | --- |
| Chi tiết bài `feed_post_detail.dart:30,93,175,1248` | Bảng tin, `feed_screen_interactions.dart:142` | `/api/posts/{id}/comments`, `/like`, `/save` | Đọc, phản ứng, lưu; quyền đối tượng cần xác minh |
| Người phản ứng `reaction_participants_sheet.dart:46,113` | Chat hoặc chi tiết bài | `/api/{path}/{id}/reactions` | Tải theo loại; quyền đối tượng cần xác minh |
| Soạn Story `feed_story_create_sheet.dart:32` | Bảng tin hoặc hồ sơ | Callback tạo media và chữ | Soạn, chọn ảnh, đăng; quyền media chưa kiểm tra |
| Khám phá chủ đề `features/feed/presentation/widgets/topic_links.dart:34` | Liên kết chủ đề hoặc route trong `app.dart:292` | Dữ liệu chủ đề từ Bảng tin | Danh sách theo chủ đề; phiên |
| Tạo và sửa nhóm `group_tools.dart:16,203,243,267` | Chat, tạo nhóm hoặc cài đặt nhóm | `/api/conversations/groups`, `/api/conversations/{id}/members` | Chọn thành viên, sửa nhóm; quyền quản trị cần xác minh |
| Chọn và đổi nền chat `features/chat/presentation/widgets/chat_choice_sheet.dart:60`, `chat_wallpaper_sheet.dart:9` cùng thư mục | Cài đặt chat | Callback lựa chọn; `/api/conversations/{id}/wallpaper` | Chọn, hủy; phiên |
| Thao tác tin `features/chat/presentation/widgets/message_actions_sheet.dart:11` | Chat, chọn tin | Trả hành động cho Chat | Sửa, ghim và xóa theo khả năng của tin; quyền server cần xác minh |
| Hồ sơ liên hệ `presentation/contact_friend_profile_sheet.dart:10,207` | Danh bạ, mở hồ sơ | `/api/conversations/direct` | Xem hồ sơ, mở chat hoặc gọi; quyền liên hệ cần xác minh |
| Cuộc gọi `call_surface.dart:9,29` | Chat hoặc lịch sử gọi | Thông tin hội thoại, tham số video | Giao diện thoại và video; thiết bị và quyền micro/camera chưa kiểm tra |
| Hành trình `features/profile/presentation/journey_page.dart:23,68,114` | Du lịch, `travel_screen.dart:43` | Dữ liệu chuyến và callback từ màn Du lịch | Tải, đổi hiển thị; quyền chuyến cần xác minh |
| Phiên dịch trực tiếp `features/interpretation/presentation/interpretation_screen.dart:24,139,421` | Luồng dịch trực tiếp | `POST /api/translate`, dịch vụ giọng nói | Bắt đầu, dừng, lỗi dịch; quyền micro và camera chưa kiểm tra |
| Xem media `media_viewer.dart:1` | Ảnh hoặc video trong Chat và Bảng tin | Media từ màn gọi | Xem và đóng; quyền nội dung theo màn gọi |
## Bằng chứng và giới hạn

`node scripts/api-contract-check.mjs` PASS tại SHA trên. Script nhận diện 271 route backend và 111 đường dẫn Flutter, không có đường dẫn Flutter chưa khớp. Kiểm tra này chỉ đối chiếu đường dẫn, chưa chứng minh quyền hoặc payload.

`backend/cmd/chat/user_search.go` trả `mutualGroups`. `mobile/lib/features/discover/presentation/widgets/explore_person_row.dart:58` hiển thị nhãn nhóm chung và bạn chung riêng. Test fixture `mobile/test/explore_suggestions_retry_integration_test.dart` kiểm hai nhãn và thử lại trên màn hẹp/rộng.

Ảnh chụp thiết bị, kiểm tra quyền hệ điều hành và các sheet còn lại: `NOT RUN`. Bảng luồng con chưa xác nhận mọi sheet hoặc quyền trên thiết bị. Cần kiểm tra các mục này trước khi đóng S02.

Flutter Web debug build với `qa_preview_main.dart`, DemoApi và tài nguyên cục bộ: `PASS`. Chrome: `BLOCKED`, `browserType.connectOverCDP: Timeout 30000ms exceeded.` Endpoint `/json/version` trả HTTP 404. Không chụp ảnh; không dùng trình duyệt khác. Build có cảnh báo tương thích Wasm của `flutter_tts`.
