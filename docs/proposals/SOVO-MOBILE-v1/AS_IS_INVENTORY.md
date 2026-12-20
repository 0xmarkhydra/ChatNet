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

## Luồng con cần đối chiếu thêm

- Chat: thư mục, tìm kiếm, ghim, kênh, thành viên, tắt thông báo và lịch sử nằm trong `mobile/lib/features/chat/presentation/screens/`. Kiểm tra riêng quyền theo hội thoại và kênh.
- Feed: bài viết, bình luận, story, phản ứng và báo cáo có màn hoặc sheet trong `mobile/lib/features/feed/presentation/`. Quyền vị trí bài công khai đi qua `mobile/lib/public_post_location.dart`.
- Khám phá: `mobile/lib/features/discover/presentation/place_page.dart` mở địa điểm và xin quyền vị trí khi cần. `place_posts.dart` dùng API bài viết và phản hồi địa điểm.
- Hồ sơ: `mobile/lib/presentation/profile_timeline.dart` và `mobile/lib/profile_extras.dart` chứa bài đã lưu và các mục phụ. Kiểm tra lối vào, quyền và trạng thái từng mục.
- Bản đồ: `mobile/lib/features/map/presentation/soco_map_view.dart` kiểm tra quyền vị trí trước khi lấy vị trí. Chưa bật GPS trong lượt này.

## Bằng chứng và giới hạn

`node scripts/api-contract-check.mjs` PASS tại SHA trên. Script nhận diện 271 route backend và 111 đường dẫn Flutter, không có đường dẫn Flutter chưa khớp. Kiểm tra này chỉ đối chiếu đường dẫn, chưa chứng minh quyền hoặc payload.

`backend/cmd/chat/user_search.go` trả `mutualGroups`. `mobile/lib/features/discover/presentation/widgets/explore_person_row.dart:58` hiển thị nhãn nhóm chung và bạn chung riêng. Test fixture `mobile/test/explore_suggestions_retry_integration_test.dart` kiểm hai nhãn và thử lại trên màn hẹp/rộng.

Ảnh chụp thiết bị, kiểm tra quyền hệ điều hành và các sheet còn lại: `NOT RUN`. Cần bổ sung inventory chi tiết cho từng luồng con, kiểm tra quyền server và ảnh trước khi đóng S02.

Flutter Web debug build với `qa_preview_main.dart`, DemoApi và tài nguyên cục bộ: `PASS`. Chrome: `BLOCKED`, `browserType.connectOverCDP: Timeout 30000ms exceeded.` Endpoint `/json/version` trả HTTP 404. Không chụp ảnh; không dùng trình duyệt khác. Build có cảnh báo tương thích Wasm của `flutter_tts`.
