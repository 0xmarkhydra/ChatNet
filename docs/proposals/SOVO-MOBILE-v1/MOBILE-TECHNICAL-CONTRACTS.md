# Hợp đồng kỹ thuật mobile

Trạng thái DRAFT, AGENT-50 / S09. Bản tài liệu 0.1 đối chiếu [OpenAPI](../../03-interfaces/openapi.json) 0.5.0. Số bản tài liệu của từng module không thay phiên bản HTTP. Các đường `/api` hiện hữu giữ nguyên. Đường `/api/v1` chỉ áp dụng nơi đã có trong OpenAPI. Chưa có phê duyệt S09 hoặc thay đổi API trong tài liệu này.

## Quy tắc chung

- Server xác thực, phân quyền và kiểm tra dữ liệu cho từng request. Không dùng quyền hiển thị trên client làm quyền truy cập. Giữ mã lỗi và cấu trúc cũ. Trường mới phải tùy chọn với client cũ.
- Route mới tuân theo [chuẩn dữ liệu](../../03-interfaces/DATA_CONTRACT_STANDARD.md), [ADR-0007](../../09-decisions/0007-normalized-entity-contract.md), [ADR-0008](../../09-decisions/0008-realtime-resume-and-outbox.md) và [ADR-0009](../../09-decisions/0009-cursor-pagination-standard.md). Route cũ không tự chuyển sang envelope mới.
- Client tách cache và thao tác chờ theo phiên. Khi đổi phiên, bỏ kết quả trả về của phiên cũ. Khi chưa có ACK, giữ trạng thái chờ và đối soát trước khi thử lại. Không phát lại thao tác sang tài khoản khác.
- Thay đổi schema dùng migration mở rộng trước. Chỉ gỡ cấu trúc cũ sau khi xác nhận client còn dùng, dữ liệu và khả năng quay lui theo [chính sách tương thích](MOBILE-RELEASE-COMPATIBILITY.md). Không tự bật capability mới khi chưa được duyệt.
- Ranh giới tin cậy nằm giữa thiết bị, API, kho dữ liệu và nhà cung cấp bên ngoài. Kiểm tra truy cập chéo tài khoản, mất kết nối, replay và dữ liệu nhạy cảm theo [mô hình đe dọa](../../06-security/THREAT_MODEL.md). Schema request và response hiện hữu nằm trong OpenAPI, không thay đổi trong bản tài liệu này.

## Hợp đồng theo module

### Auth và phiên, bản 0.1

`POST /api/auth/login`, `POST /api/auth/refresh`, `POST /api/auth/logout` và các route quản lý phiên trong OpenAPI giữ hợp đồng hiện tại. Token không vào log. Refresh thất bại do thu hồi phiên phải dừng thao tác và yêu cầu đăng nhập. Thay đổi phiên phải hủy kết quả cũ. Không cần migration mới cho phạm vi này. Đề xuất tắt riêng luồng đăng ký mới nếu có lỗi, giữ đăng nhập và khôi phục hiện hữu. Chưa có công tắc server được xác nhận cho đề xuất này.

Kiểm thử gồm `session_credentials_test.dart`, `session_revocation_api_test.dart`, `chat_session_expiry_test.dart` trong `mobile/test`. Kiểm thêm refresh lỗi, đổi tài khoản khi request đang chạy và token hết hạn.

### Chat và đồng bộ, bản 0.1

`GET/POST /api/conversations/{id}/messages` dùng quyền thành viên. Giữ `clientId` khi gửi lại. Không báo thành công khi ACK thiếu hoặc sai hội thoại. SSE `/api/events` có thể đến trước HTTP. Giữ dữ liệu chờ khi mất mạng. Migration 108 và 109 bổ sung version và outbox hiện hữu. Không thay hợp đồng SSE cũ. Đề xuất tắt khả năng mới và giữ luồng cũ khi đối soát an toàn.

Xem [hợp đồng chat offline](OFFLINE-CHAT-CONTRACT.md). Kiểm thử gồm `chat_inbox_realtime_characterization_test.dart`, `realtime_resume_api_test.dart`, `chat_read_receipt_race_test.dart`. Kiểm thêm ACK thất lạc, 409, mất quyền và sự kiện đảo thứ tự.

### Danh bạ, bản 0.1

`GET /api/v1/entities/friends` và `GET /api/v1/entities/friends/requests` là route thử nghiệm. Giữ route `/api/friends` cho client cũ. Migration 110 bổ sung version và chỉ mục phân trang. Migration 111 thêm journal đồng bộ danh bạ. Chỉ trả thay đổi của người xem đã xác thực. Đối soát snapshot khi cursor không còn hợp lệ. Đề xuất quay về đọc legacy khi capability mới chưa sẵn sàng.

Kiểm thử gồm `live_contacts_repository_test.dart`, `entity_store_test.dart`, `contacts_block_ends_friendship_test.dart`. Kiểm thêm thu hồi quan hệ và đổi phiên giữa hai trang.

### Feed và sự kiện, bản 0.1

`/api/posts` và `/api/feed/events` giữ cấu trúc hiện hữu. Sự kiện riêng tư kiểm quyền theo người tạo, thành viên hoặc khách mời và quy tắc chặn. Xem [hợp đồng sự kiện](PRIVATE-EVENTS-CONTRACT.md). Migration 095, 096 và 102 mở rộng dữ liệu sự kiện. Chỉ phát lại thao tác tạo theo cùng khóa khi server hỗ trợ idempotency. Các cờ client hiện hữu gồm `FEED_CREATE_IDEMPOTENCY`, `FEED_CREATE_PERSISTENCE`, `FEED_CREATE_REPLAY` và các biến Web có tiền tố `VITE_`. Khi tắt replay, giữ bản chờ để đối soát.

Kiểm thử gồm `feed_create_idempotency_test.dart`, `events_rsvp_failure_test.dart`, `feed_recovery_ack_test.dart`. Kiểm thêm người ngoài, người bị chặn, mất ACK và rollback tương tác.

### Cuộc gọi và dịch, bản 0.1

`/api/calls`, `/api/calls/{id}/translation-consent` và `/api/translate` giữ quyền và consent riêng. Không gửi âm thanh khi thiếu consent. Khóa provider chỉ ở server. Migration 088 và 090 chứa dữ liệu dịch hiện hữu. Không mở provider mới. Đề xuất tắt khởi tạo dịch cuộc gọi khi mất consent, giữ cuộc gọi nếu quyền gọi còn hiệu lực.

Kiểm thử gồm `call_translation_settings_figcraft_test.dart`, `call_detail_localization_integration_test.dart`, `composer_translate_test.dart`. Kiểm thêm rút consent trong phiên và lỗi provider không làm lộ nội dung.

### Khám phá và du lịch, bản 0.1

Các route `/api/feed/travel` giữ quyền sở hữu, tư cách thành viên và thời hạn chia sẻ theo từng thao tác. Migration 091, 092, 093 và 101 chứa dữ liệu hiện hữu. Không tự chia sẻ vị trí khi thiếu quyền OS hoặc consent. Đề xuất tắt tạo chia sẻ mới khi không xác minh được quyền, giữ quyền đọc dữ liệu còn hợp lệ.

Kiểm thử gồm `travel_records_test.dart`, `travel_community_test.dart`, `feed_location_permission_integration_test.dart`. Kiểm thêm hết hạn lời mời, thu hồi quyền và lỗi mạng.

### Chợ, bản 0.1

`/api/marketplace/products` và `/api/marketplace/orders` giữ quyền người mua và người bán. Server xác nhận giá và trạng thái đơn. Migration 084 và 094 chứa dữ liệu hiện hữu. Khi chưa rõ kết quả checkout, đối soát đơn trước khi gửi lại. Đề xuất tắt checkout mới khi có lỗi, giữ quyền đọc đơn đã xác nhận.

Kiểm thử gồm `market_catalog_contract_integration_test.dart`, `market_seller_orders_test.dart`, `market_action_errors_integration_test.dart`. Kiểm thêm sửa giá, sai chủ đơn và mất ACK.

### Hồ sơ và thông báo, bản 0.1

`/api/profile` và `/api/feed/notifications` giữ quyền theo phiên. Migration 098, 099, 106 và 107 chứa dữ liệu hiện hữu. Không đưa dữ liệu riêng vào thông báo ngoài quyền xem. Đề xuất tắt ghi mới khi thiếu capability, giữ đọc và khôi phục tài khoản.

Kiểm thử gồm `account_security_test.dart`, `notification_parity_test.dart`, `session_revocation_frame_test.dart`. Kiểm thêm thông báo đến muộn sau đăng xuất và chỉnh hồ sơ của người khác.

### E2EE, bản 0.1

Chưa có hợp đồng HTTP được duyệt cho E2EE mobile. Giữ tắt. Không tự gửi plaintext khi trạng thái khóa chưa rõ. Không thêm migration hoặc bật pilot trước quyết định Product và Security. Mô hình đe dọa, giới hạn khôi phục và ca kiểm thử nằm trong [quyết định E2EE](E2EE-MOBILE-DECISION.md) và [mô hình đe dọa](E2EE-MOBILE-THREAT-MODEL.md).

Kiểm thử mật mã, thu hồi thiết bị, replay và không rò plaintext vẫn NOT RUN cho pilot. Cần review độc lập trước khi mở.

## Nghiệm thu

Tên kiểm thử trên là điểm bắt đầu, không chứng minh mọi ca âm đã đạt. Chạy `cd mobile; flutter test` và bộ kiểm thử backend tương ứng trên môi trường cô lập. Ghi SHA, kết quả và ca bỏ qua trong [kế hoạch kiểm thử](MOBILE_TEST_PLAN.md). Kiểm thử migration và rollback trên dữ liệu thử trước khi phát hành. Công tắc đề xuất chưa có bằng chứng triển khai phải được duyệt và kiểm thử riêng. S09 cần Product, Engineering và Security duyệt theo phạm vi trước khi mở S10.
