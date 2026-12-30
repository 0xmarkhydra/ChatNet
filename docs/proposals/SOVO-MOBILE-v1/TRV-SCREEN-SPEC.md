# SOVO Mobile: đặc tả thiết kế Travel

Phạm vi TRV-001–018 theo [MASTER lịch sử](https://github.com/0xmarkhydra/ChatNet/blob/b3f36621d3e61509926ffc5fd4eb6ad85cfad46d/docs/proposals/SOVO-MOBILE-v1/MASTER.md), mục 8 Travel Ecosystem. Hiện trạng và phần thiếu có trong [ma trận](https://github.com/0xmarkhydra/ChatNet/blob/cbd4729481b10998f07e5738e324bd86978a30fb/docs/proposals/SOVO-MOBILE-v1/TRACEABILITY-20261220.md). Các màn dưới đây là đề xuất thiết kế. Giữ năm tab theo [đặc tả điều hướng](IA-ROUTES-FLOWS.md).

Liên kết FigCraft chỉ trỏ đến khung liên quan, chưa xác nhận đủ trạng thái. NOT RUN nghĩa là chưa xác minh khung trực tiếp.

| Mã | Thiết kế màn hình | Kiểm tra thiết kế | FigCraft |
| --- | --- | --- | --- |
| TRV-001 | Travel Mode có công tắc, thao tác nhanh và gợi ý theo ngữ cảnh. | Kiểm bật, tắt và bỏ qua gợi ý. | [69092](figcraft://node/69092) |
| TRV-002 | Passport có bản đồ, quốc gia, thành phố, dấu mốc, nhật ký, thống kê và cài đặt riêng tư. | Kiểm hồ sơ rỗng và phạm vi hiển thị. | [69300](figcraft://node/69300), [69550](figcraft://node/69550) |
| TRV-003 | Màn check-in cho chọn địa điểm hoặc xem gợi ý vị trí. Xác nhận trước khi ghi nhận. | Kiểm từ chối quyền và hủy xác nhận. | [66382](figcraft://node/66382) |
| TRV-004 | Khám phá có bản đồ, danh sách, bộ lọc và lựa chọn gợi ý cá nhân. | Kiểm chuyển bản đồ/danh sách và bộ lọc rỗng. | [66206](figcraft://node/66206) |
| TRV-005 | Bộ lọc địa điểm gồm du lịch, ăn uống, lưu trú, giao thông và dịch vụ thiết yếu. | Kiểm danh mục thiếu dữ liệu và mở chi tiết. | [66382](figcraft://node/66382) |
| TRV-006 | [place_posts.dart](../../../mobile/lib/features/discover/presentation/place_posts.dart) | NOT RUN |
| TRV-007 | Màn tìm bạn đồng hành có điểm đến, thời gian, ngôn ngữ, sở thích và phong cách. | Kiểm chưa đồng ý tham gia và không có kết quả. Chờ quyết định an toàn và tuổi. | [65796](figcraft://node/65796) |
| TRV-008 | Màn tham gia hiển thị thông tin sẽ chia sẻ và nút dừng. Yêu cầu kết nối có chấp nhận hoặc từ chối. | Kiểm thu hồi đồng ý và quyền xem thông tin. | [65796](figcraft://node/65796) |
| TRV-009 | Danh sách chuyến mở chi tiết cá nhân hoặc nhóm, địa điểm, ghi chú và tài liệu. | Kiểm tạo, mở chuyến rỗng và quyền thành viên. | [74356](figcraft://node/74356), [74720](figcraft://node/74720) |
| TRV-010 | Lịch trình theo ngày có chỉnh sửa thủ công và xem trước gợi ý AI. | Kiểm sửa đồng thời và hủy gợi ý. | [96978](figcraft://node/96978) |
| TRV-011 | Saved Places có danh sách cá nhân, nhóm và bản đồ. Cho thêm vào lịch trình. | Kiểm bỏ lưu và địa điểm không còn truy cập được. | [66530](figcraft://node/66530), [66206](figcraft://node/66206) |
| TRV-012 | Nhật ký có dòng thời gian, ảnh, địa điểm và lựa chọn chia sẻ lên bảng tin. | Kiểm lưu riêng và hủy chia sẻ. | [74914](figcraft://node/74914) |
| TRV-013 | Màn chi phí ghi số tiền, tiền tệ, ngân sách và chia nhóm. | Kiểm số tiền sai và tổng theo tiền tệ. Không có thanh toán. | [75036](figcraft://node/75036) |
| TRV-014 | Tiện ích có tiền tệ, múi giờ, thời tiết, đơn vị và thông tin địa phương khi có dữ liệu. | Kiểm dữ liệu hết hạn hoặc chưa có. Provider chờ quyết định. | [75164](figcraft://node/75164) |
| TRV-015 | Màn liên hệ tin cậy có thời hạn chia sẻ, nút dừng và thông tin khẩn cấp theo quốc gia. | Kiểm từ chối vị trí, hết hạn và thu hồi. Không hiển thị tọa độ chính xác công khai. | [75336](figcraft://node/75336), [65972](figcraft://node/65972) |
| TRV-016 | Khám phá dịch vụ mở chi tiết marketplace và giữ lối vào giao dịch hiện có. | Kiểm quay lại và dịch vụ không còn khả dụng. | [66910](figcraft://node/66910), [91306](figcraft://node/91306) |
| TRV-017 | Màn tải xuống liệt kê lịch trình, địa điểm, ghi chú, phrasebook và thông tin thiết yếu. | Kiểm tải lỗi, mở ngoại tuyến và xóa bản tải. | NOT RUN |
| TRV-018 | Passport hiển thị huy hiệu, dấu mốc và thành tựu cá nhân. | Kiểm chưa có huy hiệu và phạm vi riêng tư. | [69692](figcraft://node/69692), [96863](figcraft://node/96863) |

Hợp đồng API, quyền vị trí, thời hạn lưu giữ và quy tắc an toàn cần quyết định riêng. Chưa xác minh quyền ở backend hoặc chạy kiểm thử ứng dụng.

<a name="agent-64--socco-256--đề-xuất-chính-sách-chờ-duyệt-2026-12-30"></a>
## AGENT-64 / SOCCO-256 — chính sách phạm vi bản đầu (2026-12-30)

Đối chiếu nguồn tại D `996f32af`; các file backend dưới đây không khác `sub-main` `3029eb87`. Product đã duyệt nguyên tắc phạm vi bản đầu ngày 2026-12-30; ma trận lưu/xóa, Security, pháp chế và store review còn chờ. Đây không phải phê duyệt phát hành hoặc xác nhận tuân thủ luật/store.

| Phạm vi | Hiện trạng có bằng chứng | Đề xuất cho đợt đầu |
|---|---|---|
| TRV-007/008 companion | [travel_social.go](../../../backend/cmd/feed/travel_social.go#L61) và [hợp đồng social](../../04-backend/TRAVEL_PRIVATE_API.md) có chuyến mở tìm bạn đồng hành và yêu cầu tham gia; không chứng minh có xác minh độ tuổi hoặc matching hoàn chỉnh. | Chưa mở tìm người lạ. Nếu mở pilot: chỉ người từ 18 tuổi đã xác minh trong phạm vi được duyệt, tham gia tự nguyện, mặc định tắt, chấp nhận hai phía; không công khai tọa độ chính xác hoặc dữ liệu định danh. Có báo cáo, chặn, rút đồng ý và điều phối xử lý sự cố trước khi mở rộng. |
| TRV-015 liên hệ tin cậy | [trusted_contacts.go](../../../backend/cmd/chat/trusted_contacts.go#L64) yêu cầu quan hệ bạn bè đã chấp nhận; [trusted_locations.go](../../../backend/cmd/chat/trusted_locations.go#L61) giới hạn phiên chia sẻ 1–120 phút. | Giữ giới hạn tối đa hai giờ, chỉ chia sẻ theo hành động rõ ràng và quyền của từng người nhận. Hiển thị thời điểm hết hạn, nút dừng ngay; không dùng dữ liệu này cho matching, quảng cáo hoặc mục đích khác. |
| Thu hồi và lưu vị trí | [trusted_locations.go](../../../backend/cmd/chat/trusted_locations.go#L229) có thao tác dừng; cleanup [theo chu kỳ](../../../backend/cmd/chat/trusted_locations.go#L272) và [migration 073](../../../backend/internal/database/migrations/073_trusted_live_locations.sql) có xóa snapshot khi điều kiện chia sẻ không còn. | Snapshot vị trí trực tiếp không lưu lịch sử; hết hạn/thu hồi phải ngừng hiển thị ngay. Xóa vật lý theo worker, đo độ trễ và cảnh báo khi lỗi. Vị trí check-in do người dùng chủ động chia sẻ là dữ liệu khác, có chính sách hiển thị/xóa riêng. Thời hạn lưu backup, nhật ký và dữ liệu đã tải xuống cần pháp chế duyệt; không cam kết rằng bản sao ở người nhận đã biến mất. |
| TRV-016 marketplace | [Marketplace](../../04-backend/MARKETPLACE.md) có luồng sản phẩm và đơn hàng; không phải bằng chứng triển khai thanh toán hay tuân thủ định danh. | Giữ nghiệp vụ hiện tại, không thêm thanh toán, lưu giấy tờ hay xác minh sinh trắc học trước AGENT-76. Chặn/báo cáo và xử lý khiếu nại theo phạm vi được duyệt; pháp chế xem xét người bán, giao dịch và vận chuyển thực tế. |
| Xuất dữ liệu | [data_exports.go](../../../backend/cmd/auth/data_exports.go#L98) giới hạn một yêu cầu/24 giờ; [gói hoàn thành](../../../backend/cmd/auth/data_exports.go#L557) hết hạn sau 7 ngày; có [test fixture](../../../backend/cmd/auth/data_exports_test.go). Định nghĩa handler không chứng minh route đang bật trên runtime. | Đề nghị giữ thời hạn tải 7 ngày, xác minh lại chủ tài khoản, tải riêng tư, rà inventory dữ liệu và ngoại lệ trước phát hành. Thông báo trạng thái chờ/thất bại trung thực. |
| Xóa tài khoản | [account_deletion.go](../../../backend/cmd/auth/account_deletion.go#L19) ghi rõ draft chưa được bật và chưa có worker xóa cuối; [migration 080](../../../backend/internal/database/migrations/080_account_deletion.sql) định nghĩa mốc 30 ngày. | Mốc 30 ngày là đề xuất theo DDL hiện hữu, chưa được pháp chế phê duyệt. Chốt ngay cách thu hồi truy cập, hủy yêu cầu an toàn, xóa/ẩn nội dung, dữ liệu giao dịch phải giữ, backup và thời hạn xóa cuối. Không bật route/hẹn xóa, không thực hiện xóa thật cho tới khi có ma trận từng loại dữ liệu, review và kiểm thử. |

### Điều kiện nghiệm thu và duyệt

- Kiểm opt-in/opt-out, tuổi đủ/chưa đủ/chưa biết, chấp nhận/từ chối kết nối, chặn và báo cáo; không mở tính năng mới khi chưa có chính sách kiểm duyệt và người chịu trách nhiệm.
- Dùng tài khoản và tọa độ giả để kiểm hết hạn/dừng/thu hồi đồng ý trên nhiều thiết bị; đo thời gian cleanup, không dùng vị trí thật và không gọi production.
- Kiểm quy trình xuất: yêu cầu, trạng thái, hết hạn, dọn dữ liệu xuất. Kiểm quy trình xóa và khôi phục backup trên fixture sau khi chính sách được duyệt; kiểm các dịch vụ, thiết bị, lưu trữ và bản tải offline. Không gọi luồng xóa thật.
- Pháp chế xác nhận bằng văn bản phạm vi tuổi, điều kiện xử lý dữ liệu cá nhân/vị trí, giữ/xóa theo từng loại dữ liệu và quốc gia phát hành. Release owner xác nhận privacy policy, Data Safety, age rating, luồng báo cáo/chặn và xóa tài khoản trong app; kiểm đường dẫn yêu cầu xóa ngoài app trên Google Play.

Nguồn chính thức đã tra cứu 2026-12-30: [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/) (UGC, quyền riêng tư và đăng nhập); [Apple account deletion](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion/); [Google Play User Data](https://support.google.com/googleplay/android-developer/answer/10144311) và [account deletion requirements](https://support.google.com/googleplay/android-developer/answer/13327111); [Luật Bảo vệ dữ liệu cá nhân 91/2025/QH15](https://vanban.chinhphu.vn/?classid=1&docid=214590&pageid=27160), hiệu lực 01-01-2026. Đây là các nguồn để rà soát, không thay cho tư vấn pháp lý hoặc kết luận đủ điều kiện store.

**Bằng chứng fixture:** Go `TestTrustedContactsIntegration`, `TestTrustedLocationIntegration`, `TestTravelSocialIntegration`, `TestExpandedDataExportPrivacyIntegration`, `TestAccountDataExportIntegration`, `TestAccountDeletionDraftIntegration`: 6 test cha, 15 PASS tính cả subtest, 0 FAIL/SKIP trên PostgreSQL/Redis cô lập, dữ liệu giả, database test đã được dọn. Đây không chứng minh các route draft được bật hoặc xóa cuối hoạt động; thiết bị thật, store, production và sign-off: NOT RUN / PENDING.

**Quyết định Product, 2026-12-30 21:01 ICT:** chủ dự án duyệt nguyên tắc an toàn bản đầu: hoãn tìm người lạ; pilot companion 18+ chỉ sau xác minh và duyệt riêng; giữ chia sẻ vị trí tin cậy tối đa hai giờ, snapshot không lưu lịch sử; chưa bật xóa tài khoản đến khi ma trận lưu/xóa, pháp chế và store review có xác nhận bằng văn bản.

**Còn chờ:** ma trận lưu/xóa chi tiết, mốc xóa cuối (30 ngày mới là giá trị draft trong DDL), ngoại lệ giao dịch/backup, xác nhận Security/pháp chế/store bằng văn bản. Không ghi đã đạt compliance hoặc bật xóa thật. AGENT-64 tiếp tục In Progress cho đến khi đủ bằng chứng theo phiếu gốc.

### Ma trận lưu và xóa đề xuất

Bản thiết kế cho AGENT-64 dùng để rà soát. Các mốc chưa có quyết định pháp chế vẫn để chờ. Không chạy worker xóa cuối hoặc bật tìm người lạ từ bảng này.

| Loại dữ liệu | Khi thu hồi hoặc yêu cầu xóa | Thời hạn và người xác nhận |
| --- | --- | --- | --- |
| Vị trí tin cậy trực tiếp | Dừng cấp quyền đọc ngay, xóa snapshot bằng cleanup và theo dõi lỗi | Phiên tối đa 120 phút. Không lưu lịch sử. Security kiểm thử thời gian cleanup. |
| Check-in và bài chia sẻ | Ngừng hiển thị theo quyền hiện tại. Tách nội dung cá nhân khỏi bản sao người nhận đã lưu | Product và pháp chế chốt phạm vi xóa, quyền người nhận và thời gian lưu. |
| Kết nối và sở thích đồng hành | Tắt gợi ý ngay khi rút đồng ý. Không dùng vị trí chính xác hoặc thuộc tính nhạy cảm để xếp hạng | Pilot 18+ cần xác minh và duyệt riêng. Security xác nhận thu hồi hai chiều. |
| Hồ sơ, tin và tệp | Xác minh chủ tài khoản, thu hồi phiên khi yêu cầu xóa. Lập danh sách dữ liệu theo chủ sở hữu và tham chiếu của người khác | Mốc 30 ngày chỉ là đề xuất. Pháp chế chốt dữ liệu được giữ, ẩn hoặc xóa trước khi bật worker. |
| Đơn hàng và giao dịch | Giữ tính toàn vẹn đơn, tách thông tin nhận dạng khi chính sách cho phép | Pháp chế xác nhận nghĩa vụ lưu và ngoại lệ. Không xóa theo khóa ngoại hàng loạt. |
| Gói xuất dữ liệu | Chỉ chủ tài khoản tải sau xác minh. Không chứa bí mật hoặc dữ liệu riêng của người khác | Đề xuất hết hạn sau 7 ngày theo mã hiện có. Security kiểm quyền tải và cleanup. |
| Nhật ký và backup | Giới hạn quyền truy cập, ghi nhận yêu cầu xóa để áp dụng lại sau khôi phục | Pháp chế và vận hành chốt thời hạn, chu kỳ backup và ngoại lệ. Không hứa xóa bản sao ngoài quyền kiểm soát. |

Trước khi kích hoạt, kiểm thử rút đồng ý, người chưa xác minh tuổi, chặn hai chiều, hủy yêu cầu, người bán có đơn, chủ nhóm và khôi phục backup trên dữ liệu giả. Security, pháp chế và chủ phát hành xác nhận bằng văn bản cho từng phạm vi.

## Mã nguồn và kiểm thử tham chiếu

Liên kết trỏ đến một phần hiện hữu. Chưa xác nhận toàn bộ tiêu chí qua các test này. Xem [hợp đồng kỹ thuật](MOBILE-TECHNICAL-CONTRACTS.md).

| Mã | Mã nguồn | Kiểm thử |
| --- | --- | --- |
| TRV-001 | [travel_hub_screen.dart](../../../mobile/lib/features/travel/presentation/travel_hub_screen.dart) | [travel_trip_screens_test.dart](../../../mobile/test/travel_trip_screens_test.dart) |
| TRV-002 | [travel_passport_book_screen.dart](../../../mobile/lib/features/profile/presentation/screens/travel_passport_book_screen.dart) | [travel_passport_book_test.dart](../../../mobile/test/travel_passport_book_test.dart) |
| TRV-003 | [place_page.dart](../../../mobile/lib/features/discover/presentation/place_page.dart) | NOT RUN |
| TRV-004 | [nearby_places.dart](../../../mobile/lib/nearby_places.dart) | NOT RUN |
| TRV-005 | [place_page.dart](../../../mobile/lib/features/discover/presentation/place_page.dart) | NOT RUN |
| TRV-006 | [place_page.dart](../../../mobile/lib/features/discover/presentation/place_page.dart) | [explore_friend_feedback_integration_test.dart](../../../mobile/test/explore_friend_feedback_integration_test.dart) |
| TRV-007 | [travel_community_screen.dart](../../../mobile/lib/features/discover/presentation/travel_community_screen.dart) | [travel_community_test.dart](../../../mobile/test/travel_community_test.dart) |
| TRV-008 | [travel_community_detail.dart](../../../mobile/lib/features/discover/presentation/travel_community_detail.dart) | [travel_community_test.dart](../../../mobile/test/travel_community_test.dart) |
| TRV-009 | [travel_trip_detail.dart](../../../mobile/lib/features/profile/presentation/travel_trip_detail.dart) | [travel_trip_screens_test.dart](../../../mobile/test/travel_trip_screens_test.dart) |
| TRV-010 | [travel_itinerary_screen.dart](../../../mobile/lib/features/travel/presentation/travel_itinerary_screen.dart) | [travel_trip_screens_test.dart](../../../mobile/test/travel_trip_screens_test.dart) |
| TRV-011 | [saved_places_screen.dart](../../../mobile/lib/features/places/presentation/saved_places_screen.dart) | NOT RUN |
| TRV-012 | [trip_story_recap.dart](../../../mobile/lib/features/profile/presentation/trip_story_recap.dart) | [trip_story_recap_test.dart](../../../mobile/test/trip_story_recap_test.dart) |
| TRV-013 | [travel_expenses_screen.dart](../../../mobile/lib/features/travel/presentation/travel_expenses_screen.dart) | [travel_records_test.dart](../../../mobile/test/travel_records_test.dart) |
| TRV-014 | [travel_hub_screen.dart](../../../mobile/lib/features/travel/presentation/travel_hub_screen.dart) | NOT RUN |
| TRV-015 | [travel_safety_screen.dart](../../../mobile/lib/features/travel/presentation/travel_safety_screen.dart) | [travel_records_test.dart](../../../mobile/test/travel_records_test.dart) |
| TRV-016 | [market_screen.dart](../../../mobile/lib/features/market/presentation/market_screen.dart) | [market_catalog_contract_integration_test.dart](../../../mobile/test/market_catalog_contract_integration_test.dart) |
| TRV-017 | NOT RUN | NOT RUN |
| TRV-018 | [travel_badges_screen.dart](../../../mobile/lib/features/profile/presentation/screens/travel_badges_screen.dart) | [travel_badges_test.dart](../../../mobile/test/travel_badges_test.dart) |
