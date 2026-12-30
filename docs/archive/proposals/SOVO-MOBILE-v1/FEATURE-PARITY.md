# SOVO Mobile: đối chiếu feature parity S03

## Phạm vi

Đối chiếu tĩnh spec v1 với source tại `15121b2b2d45625a83233acca9989cba03384e2d`, baseline của S02. Spec và source nằm trên hai nhánh khác nhau. Tham chiếu bên dưới trỏ đến source tại SHA này. Không suy diễn kết quả chạy app, API hoặc nghiệm thu thiết bị. S02 chưa hoàn tất; đối chiếu lại khi S02 có inventory đầy đủ.

Mỗi dòng ghi hướng thiết kế đề xuất. KEEP giữ hành vi đã có; IMPROVE cải thiện; REFACTOR tách trách nhiệm và giữ hợp đồng; EXTEND bổ sung vào chức năng hiện có; NEW thiết kế khả năng chưa thấy trong phần đọc. NEW chưa chứng minh chức năng vắng mặt trong toàn repo.

Ưu tiên P1 là luồng cốt lõi, P2 là mở rộng, P3 là phần có thể làm sau. Đợt W1 là shell và foundations, W2 là Chat và Danh bạ, W3 là Bảng tin và Community, W4 là AI và Travel. Đây là thứ tự thiết kế đề xuất. Chưa chốt lịch phát hành.

## Feature theo spec

| ID | Hướng | Ưu tiên | Đợt | Source | Nhận xét |
| --- | --- | --- | --- | --- | --- |
| MSG-001 | IMPROVE | P1 | W2 | C:3303 | Đã có thư mục và bộ lọc; đối chiếu trạng thái chọn khi đổi tab. |
| MSG-002 | IMPROVE | P1 | W2 | C:903 | Giữ tải lịch sử và thứ tự; kiểm tra quy tắc gom khi thiết kế. |
| MSG-003 | IMPROVE | P1 | W2 | C:7291,C:7347 | Composer có tệp và hành động; bổ sung điểm vào AI theo ngữ cảnh. |
| MSG-004 | EXTEND | P2 | W2 | C:1691,A:380 | Có ghim, chuyển tiếp và hoạt động nhóm; cần xác minh lưu cá nhân xuyên hội thoại. |
| MSG-005 | IMPROVE | P1 | W2 | C:2471,C:2565 | Có dịch và cài đặt; rà hiển thị nguyên văn theo ngữ cảnh. |
| MSG-006 | EXTEND | P2 | W2 | V:518 | Có ghi âm; bổ sung hoặc xác minh waveform và phiên âm khi nghe. |
| MSG-007 | EXTEND | P2 | W2 | A:380,C:3956 | Có chủ đề và hoạt động nhóm; tiện ích chuyến đi cần thiết kế riêng. |
| MSG-008 | EXTEND | P2 | W2 | C:4334,C:2364 | Có chi tiết và tệp đính kèm; rà phân loại, tìm kiếm và dung lượng. |
| MSG-009 | NEW | P2 | W2 | C:196 | Có lưu bản nháp; chưa thấy kho Saved Messages cá nhân trong phần đọc. |
| MSG-010 | EXTEND | P1 | W2 | K:9 | Màn gọi chỉ chạy demo; cần luồng gọi thật, thu nhỏ và PiP. |
| MSG-011 | EXTEND | P2 | W2 | B:108,I:486 | Có consent và dịch trong cuộc gọi; cần xác minh phụ đề và luồng giọng hai chiều trên mobile. |
| MSG-012 | IMPROVE | P1 | W2 | H:13 | Có lịch sử gọi trong Danh bạ; thêm lối vào từ Chat. |
| MSG-013 | EXTEND | P2 | W2 | C:1767,C:1932 | Có thao tác hội thoại; khóa và tự hủy cần kiểm chứng quyền và thông báo. |
| MSG-014 | EXTEND | P2 | W2 | C:2364 | Có đính kèm; vị trí có thời hạn trong hội thoại cần hợp đồng riêng. |
| SOC-001 | IMPROVE | P1 | W3 | F:438,F:478 | Có chế độ theo dõi; cần đối chiếu các bộ lọc và Du lịch. |
| SOC-002 | IMPROVE | P1 | W3 | F:478 | Có chuyển chế độ; kiểm tra thứ tự và nhãn. |
| SOC-003 | IMPROVE | P1 | W3 | F:744,F:1854 | Có soạn bài và check-in; rà poll, link và nhật ký theo ngữ cảnh. |
| SOC-004 | IMPROVE | P2 | W3 | D:1102 | Có bố cục chi tiết bài; áp dụng biến thể theo nội dung. |
| SOC-005 | IMPROVE | P1 | W3 | S:240,W:1157,Q:25 | Có tạo, xem và lưu Highlights phía server; rà hạn 24h. |
| SOC-006 | EXTEND | P2 | W3 | D:1102 | Có bố cục bài viết; cần xác minh luồng video ngắn chuyên biệt. |
| SOC-007 | IMPROVE | P1 | W3 | D:180,D:233,F:961 | Có reaction, bình luận và chia sẻ; rà mention và collections. |
| SOC-008 | EXTEND | P2 | W3 | D:645 | Có thao tác bình luận; dịch theo ngữ cảnh cần đối chiếu dịch vụ. |
| SOC-009 | IMPROVE | P1 | W3 | E:219 | Có danh sách Community và tham gia; rà quyền công khai, riêng tư. |
| SOC-010 | EXTEND | P2 | W3 | F:257,A:380 | Có feed Community và hoạt động nhóm; bổ sung liên kết sự kiện, chat. |
| SOC-011 | EXTEND | P1 | W3 | F:744 | Có composer; cần rà danh sách tùy chỉnh và quyền từng bài. |
| SOC-012 | EXTEND | P2 | W3 | F:1922 | Có composer và check-in; AI viết, dịch, hashtag cần thiết kế consent. |
| SOC-013 | IMPROVE | P2 | W3 | F:488,D:1269 | Có lưu bài; liên kết Saved Messages chưa có bằng chứng. |
| SOC-014 | NEW | P2 | W3 | E:219 | Có Community; chưa thấy luồng đăng ký sự kiện hoàn chỉnh trong phần đọc. |
| SOC-015 | IMPROVE | P2 | W3 | R:46 | Có hàng đợi và review báo cáo; rà khiếu nại của người dùng. |
| SOC-016 | EXTEND | P3 | W3 | D:180 | Có tương tác bài; chưa xác minh màn thống kê tổng hợp. |
| AI-001 | NEW | P2 | W4 | I:68 | Có màn phiên dịch; chưa thấy trợ lý AI tập trung trong phần đọc. |
| AI-002 | IMPROVE | P1 | W4 | I:190,I:223 | Có chế độ nói và tự động; rà luồng đối diện. |
| AI-003 | IMPROVE | P1 | W4 | I:762 | Có chọn ngôn ngữ; rà tự nhận diện và nhớ theo ngữ cảnh. |
| AI-004 | EXTEND | P2 | W4 | I:1932 | Có vùng transcript; rà text, voice, captions và cỡ chữ. |
| AI-005 | NEW | P2 | W4 | I:472 | Có dịch văn bản; chưa thấy luồng dịch ảnh hoặc camera trong phần đọc. |
| AI-006 | EXTEND | P2 | W4 | I:486,C:2471 | Có dịch; viết lại, tone và gợi ý trả lời cần thiết kế. |
| AI-007 | NEW | P2 | W4 | F:999,C:903 | Có dữ liệu bài và chat; chưa thấy tóm tắt theo ngữ cảnh. |
| AI-008 | NEW | P3 | W4 | T:118 | Có chuyến đi; chưa thấy trợ lý theo itinerary trong phần đọc. |
| AI-009 | IMPROVE | P2 | W4 | I:609,I:635 | Có lưu và mở lịch sử; rà tìm kiếm, yêu thích và đồng bộ tùy chọn. |
| AI-010 | NEW | P3 | W4 | I:635 | Có lịch sử dịch; chưa thấy phrasebook tải offline. |
| AI-011 | IMPROVE | P2 | W4 | I:553 | Có đọc bản dịch; rà lựa chọn giọng và tốc độ. |
| AI-012 | NEW | P3 | W4 | I:223 | Có chế độ tự động; chưa thấy override chất lượng theo mạng. |
| AI-013 | EXTEND | P1 | W4 | L:58,B:108 | Có cài đặt và consent cuộc gọi; mở rộng kiểm soát dữ liệu theo ngữ cảnh. |
| AI-014 | EXTEND | P2 | W4 | I:635 | Có lịch sử; cần phrasebook offline và thông báo giới hạn. |
| AI-015 | NEW | P1 | W4 | I:486 | Có yêu cầu dịch; chưa thấy luồng xác nhận hành động AI dùng chung. |
| AI-016 | NEW | P3 | W4 | I:68 | Chưa thấy giao diện quota, usage và chi phí trong phần đọc. |
| TRV-001 | EXTEND | P2 | W4 | T:23,E:795 | Có chuyến đi và lối tắt khám phá; Travel Mode cần consent và giữ năm tab. |
| TRV-002 | IMPROVE | P2 | W4 | P:104,P:58 | Có tổng hợp Passport và huy hiệu; rà bản đồ và privacy. |
| TRV-003 | IMPROVE | P1 | W4 | P:98,T:213 | Có check-in và chỉnh chuyến đi; xác nhận gợi ý trước khi ghi. |
| TRV-004 | IMPROVE | P1 | W4 | Z:73 | Có API địa điểm; rà map, list, filter và cá nhân hóa. |
| TRV-005 | IMPROVE | P2 | W4 | Z:73,E:787 | Có điểm vào địa điểm; rà danh mục dịch vụ thiết yếu. |
| TRV-006 | EXTEND | P2 | W4 | Z:180 | Có bài theo địa điểm; rà review, ảnh và dịch. |
| TRV-007 | EXTEND | P3 | W4 | P:36,T:819 | Có cờ tìm bạn đồng hành; rà matching theo ngày, ngôn ngữ và sở thích. |
| TRV-008 | IMPROVE | P1 | W4 | P:290,T:819 | Có quyền hiển thị và cờ đồng ý; rà giới hạn vị trí và yêu cầu kết nối. |
| TRV-009 | IMPROVE | P1 | W4 | T:213,P:326,J:313 | Có chuyến đi và thành viên; rà itinerary, tài liệu và quyền. |
| TRV-010 | EXTEND | P2 | W4 | J:460,T:798 | Có chặng dùng chung; chưa xác minh gợi ý itinerary bằng AI. |
| TRV-011 | IMPROVE | P2 | W4 | G:74,G:244 | Có collection và mục; rà Saved Places trong map và chuyến đi. |
| TRV-012 | IMPROVE | P2 | W4 | J:36,J:229 | Có ghi chú và recap; rà ảnh, timeline và chia sẻ Feed. |
| TRV-013 | NEW | P3 | W4 | T:213 | Có chuyến đi; chưa thấy ngân sách và chia chi phí trong phần đọc. |
| TRV-014 | NEW | P3 | W4 | Z:73 | Có địa điểm; chưa thấy đủ thông tin địa phương và tỷ giá. |
| TRV-015 | EXTEND | P1 | W4 | J:313,Z:73 | Có quyền thành viên và địa điểm; vị trí hết hạn và trusted contacts cần kiểm chứng. |
| TRV-016 | IMPROVE | P2 | W4 | M:101,M:281 | Có danh mục và checkout; giữ nghiệp vụ giao dịch. |
| TRV-017 | NEW | P2 | W4 | G:74,T:118 | Có collection và màn chuyến đi; chưa thấy gói offline cho itinerary và phrasebook. |
| TRV-018 | IMPROVE | P3 | W4 | P:58 | Có huy hiệu theo số lượt; rà hiển thị thành tựu cá nhân. |

## Chức năng hiện có ngoài nhóm feature

| Chức năng | Hướng | Ưu tiên | Đợt | Source | Phạm vi |
| --- | --- | --- | --- | --- | --- |
| Đăng nhập, đăng ký, xác minh | IMPROVE | P1 | W1 | `mobile/lib/auth_screen.dart:15` | Giữ các bước xác thực và trạng thái lỗi. |
| Shell và tab | REFACTOR | P1 | W1 | `mobile/lib/presentation/mobile_shell_state.dart:38` | Tách stack theo tab theo ARC-005, giữ trạng thái và thứ tự IA-001 đã duyệt. |
| Danh bạ, lời mời, chặn | IMPROVE | P1 | W2 | `mobile/lib/contacts_screen.dart:236`, `mobile/lib/contacts_screen.dart:492` | Giữ quyền và luồng lời mời. |
| Tìm kiếm toàn cục | IMPROVE | P1 | W1 | `mobile/lib/features/search/presentation/global_search_screen.dart:14` | Giữ phạm vi tìm kiếm và đường về. |
| Thông báo | IMPROVE | P1 | W1 | `mobile/lib/notification_sheet.dart:151` | Giữ đích mở và trạng thái quyền. |
| Hồ sơ và quyền riêng tư | IMPROVE | P1 | W1 | `mobile/lib/profile_screen.dart:128`, `mobile/lib/profile_screen.dart:272` | Giữ chỉnh sửa và quyền hiện có. |
| Phiên đăng nhập | KEEP | P1 | W1 | `mobile/lib/features/settings/presentation/security_sessions_screen.dart:84` | Giữ thu hồi phiên. |
| E2EE | EXTEND | P1 | W2 | `backend/cmd/chat/e2ee_mls.go:122` | Có chặn plaintext cho nhóm MLS; xác minh hỗ trợ trên mobile và quản lý khóa trước khi bật. |
| Cài đặt ngôn ngữ, phiên dịch | IMPROVE | P1 | W1 | `mobile/lib/call_translation_settings_screen.dart:58` | Giữ cài đặt và phạm vi ngôn ngữ. |
| Gọi và lịch sử gọi | EXTEND | P1 | W2 | K:9, H:13 | Giữ lịch sử; màn gọi hiện chỉ mở ở chế độ demo. |
| Tìm địa điểm và xem bài theo địa điểm | IMPROVE | P1 | W4 | Z:73, Z:180 | Giữ quyền xem địa điểm. |
| Đơn hàng và cửa hàng | KEEP | P1 | W4 | M:101, M:281 | Giữ luồng giao dịch khi chuyển Chợ vào Khám phá. |
| Thư mục, ghim và nội dung chung | IMPROVE | P1 | W2 | C:3303, C:2127, C:4334 | Giữ quyền và thao tác hội thoại. |
| Hoạt động nhóm | IMPROVE | P2 | W2 | A:380 | Giữ bình chọn và nhắc nhở. |
| Bài viết và Stories | IMPROVE | P1 | W3 | F:744, S:240, W:1157 | Giữ thao tác, bản nháp và đường về. |
| Bản nháp và hàng đợi | KEEP | P1 | W2 | `mobile/lib/data/chat_local_state.dart:178`, C:196 | Giữ đồng bộ và cách xử lý pending. |
| Vị trí bài viết | IMPROVE | P1 | W3 | `mobile/lib/public_post_location.dart:10` | Rà từ chối quyền và độ chính xác hiển thị. |

## Nguồn

Ký hiệu chỉ dùng cho bảng trên. Số sau dấu hai chấm là dòng tại SHA đã ghi.

- `C` — `mobile/lib/chat_screen.dart`
- `A` — `mobile/lib/presentation/chat_rich_actions.dart`
- `V` — `mobile/lib/presentation/chat_rich_media.dart`
- `K` — `mobile/lib/call_surface.dart`
- `H` — `mobile/lib/call_history_screen.dart`
- `F` — `mobile/lib/feed_screen.dart`
- `D` — `mobile/lib/feed_post_detail.dart`
- `S` — `mobile/lib/feed_story_create_sheet.dart`
- `W` — `mobile/lib/feed_story_viewer.dart`
- `Q` — `backend/cmd/feed/story_highlights.go`
- `E` — `mobile/lib/explore_screen.dart`
- `I` — `mobile/lib/features/interpretation/presentation/interpretation_screen.dart`
- `T` — `mobile/lib/features/profile/presentation/travel_screen.dart`
- `B` — `backend/cmd/call/translation.go`
- `L` — `mobile/lib/call_translation_settings_screen.dart`
- `R` — `backend/cmd/feed/moderation.go`
- `P` — `backend/cmd/feed/travel_passport.go`
- `J` — `backend/cmd/feed/travel_journal.go`
- `G` — `backend/cmd/feed/travel_collections.go`
- `M` — `backend/cmd/feed/marketplace.go`
- `Z` — `backend/cmd/feed/places.go`

## Giới hạn và bước đối chiếu

- Các mục cần chạy thiết bị, screenshot hoặc gọi API giữ trạng thái NOT RUN.
- Không xóa chức năng hiện có. Đối chiếu lại các mục NEW và EXTEND với inventory S02.
- Đợt và ưu tiên cần chủ sản phẩm duyệt trước khi chuyển thành kế hoạch phát hành.
