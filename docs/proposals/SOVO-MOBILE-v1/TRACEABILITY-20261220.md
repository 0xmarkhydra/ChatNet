# Sovo Mobile v1 — đối chiếu yêu cầu với code (20/12/2026)

Phạm vi: 140 mã trong [MASTER.md](MASTER.md) (SOCCO-280 đến SOCCO-289), đối chiếu với nhánh `task/sovo-mobile-figcraft-20261219` từ mốc `7159b5e9`. Đường dẫn tính từ `mobile/lib/` trừ khi ghi khác.

Trạng thái: **XONG** (có trong code), **MỘT PHẦN**, **CHƯA CÓ**, **TÀI LIỆU** (việc quy trình/thiết kế, không làm bằng code). Cột "Đợt này" ghi commit đã làm trong đợt 20/12. Đây là đối chiếu đọc code, chưa phải nghiệm thu: các dòng XONG chưa chạy trên máy thật.

Lưu ý gate: MASTER.md ghi "chưa phê duyệt triển khai" và bản review Claude chặn S06+ và code S10 cho tới khi xử lý P0 (CLAUDE-REVIEW-SUMMARY.md). Đợt này chỉ làm lỗ hổng nhỏ, giữ nguyên nghiệp vụ, không thêm package, không đổi API backend. Các tính năng mới lớn (Travel, E2EE, Saved Messages, gọi thật...) chưa làm.

## Tóm tắt

| Mảng | Mã | XONG | MỘT PHẦN | CHƯA CÓ | TÀI LIỆU |
|---|---|---|---|---|---|
| SOCCO-280 Product Vision | PD-001–004 | 0 | 0 | 0 | 4 |
| SOCCO-281 User Experience | UX-001–007 | 1 | 5 | 1 | 0 |
| SOCCO-282 Navigation | IA-001–010 | 4 | 6 | 0 | 0 |
| SOCCO-283 Design System | DS-001–012 | 3 | 7 | 1 | 1 |
| SOCCO-284 Messaging & Calling | MSG-001–014 | 2 | 9 | 3 | 0 |
| SOCCO-285 Social & Community | SOC-001–016 | 0 | 13 | 3 | 0 |
| SOCCO-286 AI & Interpretation | AI-001–016 | 1 | 9 | 6 | 0 |
| SOCCO-287 Travel Ecosystem | TRV-001–018 | 0 | 5 | 13 | 0 |
| SOCCO-288 Mobile Architecture | ARC-001–022 | 0 | 19 | 3 | 0 |
| SOCCO-289 Release & Acceptance | REL-001–021 | 0 | 12 | 3 | 6 |

Số liệu tính sau các commit đợt này.

## SOCCO-280 Product Vision

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| PD-001 | TÀI LIỆU | MASTER.md §1 | Chưa có tài liệu tầm nhìn riêng | |
| PD-002 | TÀI LIỆU | MASTER.md §1 | Chưa có persona/phân khúc | |
| PD-003 | TÀI LIỆU | MASTER.md "Kế hoạch vận hành" (chưa duyệt) | Chưa có inventory parity đã xác minh | |
| PD-004 | TÀI LIỆU | MASTER.md §1; `mobile/test/*_figcraft_test.dart` | figCraft capability còn mở; SRS và docs Penpot cũ chưa cập nhật | |

## SOCCO-281 User Experience

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| UX-001 | CHƯA CÓ | không có code Travel Mode | Toggle, consent, gợi ý | |
| UX-002 | XONG | `auth_screen.dart` (tên, username, email, mật khẩu, chọn ngôn ngữ); `app.dart` cổng đăng nhập | Ngôn ngữ chọn chỉ cho UI, không gửi khi đăng ký | |
| UX-003 | MỘT PHẦN | `contacts_screen.dart` kết bạn, chặn, báo cáo | Theo dõi, hộp yêu cầu nhắn tin riêng | |
| UX-004 | MỘT PHẦN | `models/profile_models.dart` 5 tuỳ chọn riêng tư | Ẩn/hiện từng thành phần hồ sơ | |
| UX-005 | MỘT PHẦN | `profile_screen.dart` tự dịch toàn cục; `chat_screen.dart` xem bản gốc từng tin | Cấu hình theo module và theo hội thoại (backend cũng chỉ có cấu hình chung) | |
| UX-006 | MỘT PHẦN | sáng/tối; hình nền hội thoại | Lối tắt, màn cá nhân hoá | |
| UX-007 | MỘT PHẦN | `data/chat_local_state.dart` tin chờ gửi + nháp bền; `data/feed_create_queue.dart`; `api.dart` SSE tự nối lại | Danh sách hội thoại/feed chưa cache ra đĩa; offline cho AI/Travel | ARC-008 backoff |

## SOCCO-282 Navigation

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| IA-001 | XONG | `presentation/soco_bottom_navigation.dart` thứ tự Chat, Danh bạ, Khám phá, Bảng tin, Cá nhân; `explore_screen.dart` nút Chợ | Code còn nút `header-explore` trùng ở đầu Chat và nút túi mua sắm trên header Khám phá; thiết kế đã chốt ở FigCraft Page 09 `PL-03a/PL-03b` | Master chọn đổi sang Khám phá 20/12; đã đổi thanh tab và chốt vị trí Chợ (`PL-03b`) |
| IA-002 | XONG | `home_shell.dart` header theo tab; `core/widgets/soco_scroll_dock.dart` | | |
| IA-003 | MỘT PHẦN | `home_shell.dart` compact theo độ rộng | Đã có thiết kế 3 mức tại FigCraft Page 10 `DS-17c`; chưa triển khai code `soco.ui.density` | Thiết kế FigCraft `DS-17c` |
| IA-004 | XONG | `features/search/presentation/global_search_screen.dart`; tìm theo module ở header | Tìm toàn cục chưa lọc sản phẩm chợ theo từ khoá | |
| IA-005 | MỘT PHẦN | nút nổi phiên dịch trong `home_shell.dart` | Quick Actions cho AI/Travel | |
| IA-006 | MỘT PHẦN | `home_shell.dart` IndexedStack; `mobile_shell_state.dart` | Ô tìm kiếm vẫn xoá khi đổi tab; chưa có Navigator lồng theo tab | Giữ hội thoại đang mở khi đổi tab, chỉ chạm lại tab Chat mới về hộp thư (`0d2350aa`) |
| IA-007 | MỘT PHẦN | `presentation/mobile_edge_back.dart`; nhấn giữ tin/phòng | Haptic cho nhấn giữ | Back Android lần lượt đóng tìm kiếm, hội thoại, về tab Chat rồi mới thoát; rung nhẹ khi đổi tab (`0d2350aa`) |
| IA-008 | MỘT PHẦN | `core/theme/soco_shad_theme.dart` | Rất ít điều chỉnh riêng iOS/Android | |
| IA-009 | MỘT PHẦN | bottom sheet ở 16 tệp; `presentation/mobile_header_menu.dart` | Quick Actions; context menu ngoài tin/phòng | |
| IA-010 | XONG | `core/theme/soco_tokens.dart` motion; Reduce Motion kiểm tra ở 13 tệp | Chưa rà mọi animation | |

## SOCCO-283 Design System

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| DS-001 | MỘT PHẦN | `theme.dart` palette tối giản | Biến thể Travel Lifestyle | |
| DS-002 | XONG | `theme.dart` socoBlue | | |
| DS-003 | MỘT PHẦN | `theme.dart` khai báo 'Be Vietnam Pro' | Font chưa đóng gói trong `pubspec.yaml`; đặc tả đóng gói + CJK tại Page 10 `DS-12` (chờ duyệt license) | Đặc tả FigCraft `DS-12` |
| DS-004 | MỘT PHẦN | `lucide_icons_flutter`; `presentation/soco_nav_icons.dart` | Kiểm toán `cbd47294`: 509 `Icons.*` vs 168 `LucideIcons.*`; bảng map tại Page 10 `DS-14` | Icon tab đang chọn được tô (`e16d7a33`); bảng map `DS-14` |
| DS-005 | MỘT PHẦN | `core/theme/soco_tokens.dart` radius | Kiểm toán `cbd47294`: 299 `BorderRadius.circular` viết tay; bảng quy đổi tại Page 10 `DS-13` | Bảng map & variables `Sovo Scale Tokens` (`DS-13`) |
| DS-006 | XONG | bề mặt phẳng, shadow nhẹ | Chưa có shadow token | |
| DS-007 | XONG | `core/theme/dark_mode.dart` Sáng/Tối/Theo hệ thống; FigCraft Page 11 (`DM-01..DM-18`) & Page 03b (`CC-D1..CC-D3`) | Tối vẫn bằng ma trận đảo màu; đã có đủ 18 tab/màn hình theme tối + Danh thiếp Thẻ Doanh nhân bản tối đầy đủ trực quan & kiểm toán WCAG 2.2 AA (`DS-11/DS-11b`, `UP-05`) | Đủ 18 màn theme tối (Page 11) + `UP-05` |
| DS-008 | CHƯA CÓ | Chưa có code | Đã có thiết kế 5 bảng màu nhấn chuẩn AA tại Page 10 `DS-17a` (`paletteAccentTextAA`) | Thiết kế FigCraft `DS-17a` |
| DS-009 | MỘT PHẦN | `features/chat/presentation/widgets/chat_wallpaper_sheet.dart` | Đã có thiết kế ảnh cá nhân + Dim/Blur tại Page 10 `DS-17b`; chưa làm code | Thiết kế FigCraft `DS-17b` |
| DS-010 | MỘT PHẦN | gửi tin hiện ngay (pending) | Đã có thư viện Skeleton tại Page 10 `DS-15`; code vẫn dùng spinner | Thiết kế FigCraft `DS-15` |
| DS-011 | MỘT PHẦN | Semantics ở 33 tệp; touch 44 | Còn các nút 24/30/32px (chi tiết Page 10 `DS-16` & `DESIGN_SYNC_20261220.md`) | Redline 44×44 `UP-02`, `UP-03`, `DS-16` |
| DS-012 | TÀI LIỆU | `soco_tokens.dart` mirror CSS web; `docs/design/ChatNet-Mobile.figcraft` | Đã đồng bộ biến màu AA, `Sovo Scale Tokens` & `DESIGN_SYNC_20261220.md` | Cập nhật `ChatNet-Mobile.figcraft` (Page 09–10) |

## SOCCO-284 Messaging & Calling

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| MSG-001 | XONG | `models/navigation_models.dart` lọc; thanh thư mục trong `chat_screen.dart` | `features/chat/presentation/inbox_folders_screen.dart` không được dùng | |
| MSG-002 | XONG | `chat_screen.dart` gom tin cùng người ≤5 phút | | |
| MSG-003 | MỘT PHẦN | lưới đính kèm trong composer | AI viết, dịch trước khi gửi | |
| MSG-004 | MỘT PHẦN | ghim, chuyển tiếp, sửa, thu hồi, hẹn giờ | Nhắc lại, lưu cá nhân, xoá phía tôi | |
| MSG-005 | MỘT PHẦN | dịch theo cấu hình chung; nút Xem bản gốc/Xem bản dịch (`chat_screen.dart`) | Nút hiện cao 32px; cần nâng 44px theo Page 09 `UP-02` | Chuyển bản gốc (`df6a1f40`); thiết kế `UP-02` |
| MSG-006 | MỘT PHẦN | `presentation/chat_rich_media.dart` | Waveform thật, chép lời, dịch (chưa có API) | Tốc độ 1×/1.5×/2× (`b7f20071`); thiết kế `UP-01` |
| MSG-007 | MỘT PHẦN | `group_tools.dart`; `features/chat/presentation/group_invites_screen.dart` | UI code đang là Material mặc định; thiết kế Sovo tại Page 09 `UP-06` | Link mời & duyệt (`c7a5f338`); thiết kế `UP-06` |
| MSG-008 | MỘT PHẦN | `group_tools.dart` tab media/tệp/link | Đã chốt ô tìm thay thế dòng tiêu đề header (320px không đẩy danh sách) tại Page 09 `PL-01a/PL-01b` | Thiết kế `PL-01a/PL-01b` |
| MSG-009 | CHƯA CÓ | | Saved Messages (chưa có API) | |
| MSG-010 | CHƯA CÓ | `call_surface.dart` báo chưa hỗ trợ gọi trên mobile | LiveKit SDK, thu nhỏ, PiP | |
| MSG-011 | MỘT PHẦN | `call_translation_settings_screen.dart`; phiên dịch độc lập | Phụ đề trong cuộc gọi (phụ thuộc MSG-010) | |
| MSG-012 | MỘT PHẦN | `call_history_screen.dart` | Đã chốt header Sovo tại `UP-07` và vị trí trong hồ sơ liên hệ (dòng đầu thẻ thông tin, giữ nguyên 4 nút tròn) tại `PL-02` | Mở từ thông tin chat (`6b749b46`); thiết kế `UP-07`, `PL-02` |
| MSG-013 | MỘT PHẦN | tắt thông báo, chỉ mention | Khoá hội thoại, tự huỷ, ẩn nội dung thông báo (chưa có API) | |
| MSG-014 | CHƯA CÓ | | Vị trí có thời hạn (chưa có API) | |

## SOCCO-285 Social & Community

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| SOC-001 | CHƯA CÓ | `feed_screen.dart` một luồng | Tab Bạn bè/Đang theo dõi/Dành cho bạn/Du lịch (backend có `scope=following|public|mine`) | |
| SOC-002 | CHƯA CÓ | | Chuyển thời gian/đề xuất | |
| SOC-003 | MỘT PHẦN | ảnh, video, địa điểm, link | Poll, nhật ký | |
| SOC-004 | MỘT PHẦN | `features/feed/presentation/widgets/feed_post_media.dart` | Ưu tiên ảnh du lịch | |
| SOC-005 | MỘT PHẦN | story 24h, trả lời, highlights | Đã chốt xử lý Story hết hạn tại Page 09 `UP-08` (chặn phát media, bỏ qua trong hàng đợi, thẻ thông báo khi mở từ link/reply); chưa làm code | Thiết kế `UP-08` |
| SOC-006 | MỘT PHẦN | video trong feed | Trình xem video dọc | |
| SOC-007 | MỘT PHẦN | reaction, bình luận phân cấp, chia sẻ | Mention tự do, collections | |
| SOC-008 | MỘT PHẦN | dịch bài kèm xem bản gốc | Nút menu `···` bình luận đang 24px → nâng 44px & skeleton 2 dòng theo Page 09 `UP-03` | Dịch bình luận (`a22d157a`); thiết kế `UP-03` |
| SOC-009 | MỘT PHẦN | `presentation/explore_topic_communities.dart` | Duyệt theo địa điểm/quốc gia | |
| SOC-010 | MỘT PHẦN | bài trong community | Topics, events | |
| SOC-011 | MỘT PHẦN | công khai/bạn bè/chỉ mình tôi | Danh sách tuỳ chỉnh | |
| SOC-012 | MỘT PHẦN | composer media, địa điểm, chủ đề | AI viết/dịch/hashtag | |
| SOC-013 | MỘT PHẦN | `scope=saved` | Collections | |
| SOC-014 | CHƯA CÓ | | Events (chưa có API) | |
| SOC-015 | MỘT PHẦN | báo cáo bài/bình luận | Khiếu nại | |
| SOC-016 | MỘT PHẦN | số đếm | Màn thống kê cơ bản | |

## SOCCO-286 AI & Interpretation

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| AI-001 | MỘT PHẦN | tab Phiên dịch trong Khám phá; dịch trong chat | Màn Assistant tập trung | |
| AI-002 | XONG | `features/interpretation/presentation/interpretation_screen.dart` 3 chế độ + đối diện | Thủ công là chạm, chưa giữ để nói | |
| AI-003 | MỘT PHẦN | chọn thủ công | Tự nhận diện ngôn ngữ (backend chỉ nhận text+target) | Nhớ chế độ và cặp ngôn ngữ giữa các lần mở (`e68b4978`) |
| AI-004 | MỘT PHẦN | phụ đề, chữ lớn | Nhập văn bản, chỉnh cỡ chữ | |
| AI-005 | CHƯA CÓ | | Dịch ảnh/camera (chưa có OCR) | |
| AI-006 | MỘT PHẦN | dịch từng tin | Viết lại, giọng, gợi ý trả lời | |
| AI-007 | CHƯA CÓ | | Tóm tắt | |
| AI-008 | CHƯA CÓ | | Travel Assistant | |
| AI-009 | MỘT PHẦN | lịch sử cục bộ tối đa 10, xoá từng mục | Tìm, yêu thích, đồng bộ tuỳ chọn | |
| AI-010 | CHƯA CÓ | | Phrasebook | |
| AI-011 | MỘT PHẦN | đọc bằng flutter_tts; nút tốc độ 0.75×/1×/1.25× cạnh nút đọc, lưu cùng cặp ngôn ngữ | Chọn giọng | Tốc độ đọc (`8ddf8200`); thiết kế `UP-04` |
| AI-012 | CHƯA CÓ | | Chất lượng/override | |
| AI-013 | MỘT PHẦN | đồng ý trước khi bắt đầu; hộp minh bạch dữ liệu | Màn kiểm soát dữ liệu | |
| AI-014 | MỘT PHẦN | đọc lịch sử đã lưu; báo rõ khi hết lượt (HTTP 429) | Phrasebook offline | Thông báo hết lượt (`4296c811`) |
| AI-015 | MỘT PHẦN | đồng ý trước phiên | AI chưa có hành động tác động nào khác cần xác nhận | |
| AI-016 | CHƯA CÓ | backend có lỗi quota | Hiện quota/usage/chi phí | |

## SOCCO-287 Travel Ecosystem

Mobile và web đều chưa có màn Travel. Backend đã có passport, trips, badges (`backend/.../travel_passport.go`, `travel_routes.go`) nhưng chưa client nào gọi.

| Mã | Trạng thái | Bằng chứng | Còn thiếu |
|---|---|---|---|
| TRV-001 | CHƯA CÓ | | Travel Mode |
| TRV-002 | CHƯA CÓ | backend `travelPassport` | UI passport |
| TRV-003 | MỘT PHẦN | `public_post_location.dart`, `post_map_picker.dart` | Check-in passport có xác nhận |
| TRV-004 | MỘT PHẦN | `discover_screen.dart` bản đồ, lọc, bán kính | Cá nhân hoá |
| TRV-005 | MỘT PHẦN | `nearby_places.dart` | Giao thông, điểm du lịch |
| TRV-006 | CHƯA CÓ | | Review địa điểm |
| TRV-007 | CHƯA CÓ | backend chỉ lưu cờ `LookingForCompanion` | Matching (cần quyết định an toàn, tuổi) |
| TRV-008 | MỘT PHẦN | opt-in hiển thị quanh đây | Giới hạn riêng cho travel |
| TRV-009 | CHƯA CÓ | backend trip cơ bản | UI trip, itinerary |
| TRV-010 | CHƯA CÓ | | Itinerary |
| TRV-011 | CHƯA CÓ | | Saved Places |
| TRV-012 | CHƯA CÓ | | Journal |
| TRV-013 | CHƯA CÓ | | Chi phí |
| TRV-014 | CHƯA CÓ | | Tiện ích tiền tệ/múi giờ/thời tiết (cần chọn provider) |
| TRV-015 | CHƯA CÓ | | Trusted contacts, vị trí có hạn |
| TRV-016 | MỘT PHẦN | `market_screen.dart` | Khám phá dịch vụ |
| TRV-017 | CHƯA CÓ | | Offline |
| TRV-018 | CHƯA CÓ | backend `travelBadges` | UI huy hiệu |

## SOCCO-288 Mobile Architecture

| Mã | Trạng thái | Bằng chứng | Còn thiếu | Đợt này |
|---|---|---|---|---|
| ARC-001 | MỘT PHẦN | `docs/proposals/CHATNET_SOLID_REFACTOR_SPEC.md` | 39 tệp còn ở gốc `lib/`; `chat_screen.dart` ~7.400 dòng trên nhánh này | |
| ARC-002 | MỘT PHẦN | `docs/engineering/FLUTTER_STRUCTURE.md`; `features/*` | Cấu trúc đích chưa đạt | |
| ARC-003 | MỘT PHẦN | `app.dart` ProviderScope; `mobile_shell_state.dart` | 11 tệp dùng `ref` | |
| ARC-004 | MỘT PHẦN | `core/theme/soco_tokens.dart` | Đồng bộ figCraft, token màu tối | |
| ARC-005 | CHƯA CÓ | Navigator.push; AndroidManifest chỉ MAIN + share | Typed routes, deep link, khôi phục | |
| ARC-006 | MỘT PHẦN | `data/chat_local_state.dart` | Lớp cache/sync chung | |
| ARC-007 | MỘT PHẦN | outbox chat (dedup clientId), hàng đợi tạo bài | Hàng đợi cho thao tác khác | |
| ARC-008 | MỘT PHẦN | `api.dart` vòng SSE | Replay cursor (server chưa có), thứ tự | Backoff luỹ thừa có jitter, trần 30 s (`d056a4a2`) |
| ARC-009 | MỘT PHẦN | backend call/LiveKit | Chưa có LiveKit SDK mobile | |
| ARC-010 | MỘT PHẦN | backend translate fallback | Adapter, quota theo người dùng | |
| ARC-011 | MỘT PHẦN | FlutterSecureStorage; màn phiên đăng nhập | Audit thống nhất | |
| ARC-012 | MỘT PHẦN | `docs/06-security/E2EE_MLS_STATUS.md` | E2EE trên client | |
| ARC-013 | MỘT PHẦN | presign upload; cacheWidth | Upload tiếp tục, thumbnail, cache đĩa | |
| ARC-014 | CHƯA CÓ | | Ngân sách hiệu năng, baseline thiết bị | |
| ARC-015 | CHƯA CÓ | | Tiết kiệm dữ liệu/pin | |
| ARC-016 | MỘT PHẦN | `localization.dart` vi/en/zh/ja/ko | Plural, RTL, định dạng theo locale | |
| ARC-017 | MỘT PHẦN | | Crash reporting, metrics, tracing | Bắt lỗi chưa xử lý, log chỉ loại lỗi, không ghi nội dung (`45939b85`) |
| ARC-018 | MỘT PHẦN | 100+ tệp test widget/unit | Golden, integration, E2E, hiệu năng | |
| ARC-019 | MỘT PHẦN | cờ `bool.fromEnvironment` | Cờ từ xa, kill switch | |
| ARC-020 | MỘT PHẦN | `docs/03-interfaces/CONTRACT_GOVERNANCE.md` | API version, min-version | |
| ARC-021 | MỘT PHẦN | backend tách service | Contract test theo mobile | |
| ARC-022 | MỘT PHẦN | `scripts/mobile-policy-check.mjs`; ADR 0001–0006 | ADR mobile; CI chưa chạy `flutter analyze/test` | |

## SOCCO-289 Release & Acceptance

| Mã | Trạng thái | Bằng chứng | Còn thiếu |
|---|---|---|---|
| REL-001 | MỘT PHẦN | MASTER.md "Screen inventory khởi tạo"; bảng này | Inventory màn hình có route/state/API (SOCCO-216 đang ở refactor/solid) |
| REL-002 | MỘT PHẦN | test `*_figcraft_test.dart` | Tệp figCraft cho mọi màn |
| REL-003 | TÀI LIỆU | | Wireframe, prototype |
| REL-004 | MỘT PHẦN | `core/theme/dark_mode.dart`; FigCraft Page 10 `DS-11/DS-11b` & Page 11 `DM-01..DM-18` | Đã đủ 18 tab/màn hình Dark Mode trực quan & WCAG 2.2 AA; code còn dùng `darkModeFilter` |
| REL-005 | MỘT PHẦN | SafeArea, LayoutBuilder; test 320/390 | Ma trận nhỏ/lớn/ngang |
| REL-006 | TÀI LIỆU | | Prototype luồng |
| REL-007 | MỘT PHẦN | `features/feed/data/feed_recovery_policy.dart`; tin chờ gửi | Ma trận trạng thái cho mọi module |
| REL-008 | TÀI LIỆU | `docs/00-governance/APPROVAL_REGISTER.md` | Chưa có dòng SOVO-MOBILE-v1 |
| REL-009 | TÀI LIỆU | MASTER.md gate | |
| REL-010 | TÀI LIỆU | | Roadmap, rollout |
| REL-011 | MỘT PHẦN | `docs/flutter-overall-pwa-parity-audit.md` (19/11) | Parity theo mã Sovo |
| REL-012 | MỘT PHẦN | test FigCraft | Golden, so token |
| REL-013 | CHƯA CÓ | | Baseline hiệu năng |
| REL-014 | MỘT PHẦN | 5 locale; policy literal-ui-copy | RTL, text scaling, nội dung dài |
| REL-015 | CHƯA CÓ | | Beta, feedback |
| REL-016 | MỘT PHẦN | `backend/internal/database/migrate_test.go` | Test nâng cấp dữ liệu cục bộ |
| REL-017 | MỘT PHẦN | `docs/08-operations/RELEASE_MANAGEMENT.md`; `mobile/android/app/build.gradle.kts` release ký khoá debug | QA/alpha/beta/RC; ký release (đề xuất, chưa làm) |
| REL-018 | MỘT PHẦN | `docs/07-quality/TRACEABILITY_MATRIX.md` | Chưa có mã Sovo; bảng này là bước đầu |
| REL-019 | CHƯA CÓ | | Tài liệu DoD |
| REL-020 | TÀI LIỆU | `docs/00-governance/AGENT_WORKFLOW.md` | |
| REL-021 | MỘT PHẦN | `docs/design/ChatNet-Mobile.figcraft`; `docs/design/DESIGN_SYNC_20261220.md` | Đã đưa tệp nguồn FigCraft (14 trang, gồm Page 03b chốt Thẻ Doanh nhân & Page 11 đủ 5 tab theme tối) lên nhánh thiết kế mobile |

## Cần chủ sản phẩm quyết định

1. **IA-001 thanh tab:** đã chốt 20/12, Master chọn Khám phá. Đã làm.
2. **DS-007 Theo hệ thống:** đã chốt 20/12, Master chọn thêm. Đã làm.
3. **Gate triển khai:** MASTER.md chưa duyệt và review chặn S06+/S10. Các tính năng mới lớn (Travel, Saved Messages, gọi thật LiveKit, E2EE, phrasebook, companion) cần duyệt phạm vi, API và package trước khi code.
4. **Package mới** cho gọi thật (LiveKit SDK), font Be Vietnam Pro đóng gói, crash reporting: cần duyệt license.

## Cập nhật 21/12/2026 — thiết kế FigCraft mới (trang 09, 10)

Nguồn: `docs/design/ChatNet-Mobile.figcraft` (commit thiết kế ce71b6e0, đã gộp vào nhánh này ở 6c79fd47).

| Khung | Mã liên quan | Trạng thái | Ghi chú |
|---|---|---|---|
| PL-03a | IA-001 | Xong | Bỏ `header-explore`, thay bằng nút Dịch AI; bỏ `market-header-explore`. |
| PL-03b | IA-001 | Xong | Lối vào Chợ là ô trong lưới 4 tiện ích Khám phá; ô Đã lưu mở bài đã lưu trong Bảng tin. |
| PL-02 | MSG-012 | Xong | Dòng 52px trong hồ sơ liên hệ + mục trong Tùy chọn; chưa có số đếm cuộc gọi. |
| PL-01a/b | MSG-008 | Xong | Ô tìm thay tiêu đề trong header 56px, danh sách không dịch chuyển. |
| UP-01 | MSG-006 | Xong | Thanh tiến độ tua được trong vùng chạm 44px. |
| UP-02 | MSG-005 | Xong | Pill 28px trong nút 44px. |
| UP-03 | SOC-008 | Xong | Viền trái 3px, nền xanh nhạt, khung chờ 2 dòng. |
| UP-04 | AI-011/014 | Xong | Tốc độ đọc lưu theo cặp ngôn ngữ (không phân biệt chiều). |
| UP-05 | DS-007 | Xong | 3 cột; xếp dọc khi rộng < 360 hoặc chữ ≥ 1.3×. |
| UP-06 | MSG-007 | Một phần | Vùng chạm 44px, icon Lucide, thẻ 403; chưa chia tab Link mời/Yêu cầu. |
| UP-07 | MSG-012 | Xong | Header trang Sovo, lọc Tất cả/Nhỡ, trạng thái rỗng có nút gọi. |
| UP-08 | SOC-005 | Một phần | Thẻ story hết hạn khi mở từ tin trả lời cũ; chưa có nút "Lưu vào Tin nổi bật" cho chủ bài. |
| DS-16 | — | Xong | Các vị trí trong danh sách kiểm toán đã đạt 44px. |
| DS-15 | DS-010 | Một phần | `SocoSkeleton` dùng chung; đã dùng ở link mời và dịch bình luận. |
| DS-14 | — | Một phần | Đổi icon sang Lucide ở Khám phá, Phiên dịch, hồ sơ liên hệ, nút phiên dịch nổi. |
| DS-11 | — | Chưa làm | Master đang chuyển dark mode sang theme thật (OLED preview). |
| DS-12 | — | Chờ duyệt | Gói font OFL cần chủ repo duyệt giấy phép và dung lượng. |
| DS-13 | — | Chưa làm | Đổi bán kính theo từng tính năng, các file đầu tiên đang được sửa song song. |
| DS-17a/b/c | DS-008/009, IA-003 | Chưa làm | Tính năng mới (bảng màu nhấn, hình nền ảnh, mật độ hiển thị). |

## Cập nhật 21/12/2026 (tối) — trang 06, bảng tin kiểu Threads

Master chọn làm bảng tin Threads trước huy hiệu du lịch.

| Khung | Trạng thái | Ghi chú |
|---|---|---|
| TH-01/07 | Một phần | Bảng tin đã có bố cục kiểu Threads từ trước (avatar trái, không khung, thanh tác vụ). Thêm số "1/2" trên từng ảnh trượt. Chưa đổi thanh tab Dành cho bạn/Đang theo dõi/Bạn bè/Du lịch vì Master vừa làm bộ lọc bạn bè. Không thêm dòng "N phản hồi · N lượt thích" vì số đã hiện cạnh từng nút. |
| TH-02 | Xong (bản đầu) | Chuỗi tự nối 1/2 → 2/2: phần nối tiếp hiện dưới bài gốc với đường nối và nhãn vị trí. Bình chọn (poll) và thẻ lịch trình chưa làm. |
| TH-03 | Đã có | Trích dẫn bài viết và dịch AI đã có sẵn. |
| TH-04/08 | Một phần | Màn chi tiết bài hiện cả chuỗi theo thứ tự (cùng khối với bảng tin). Chưa có thanh "Tiếp tục chuỗi" riêng cho tác giả. |
| TH-05 | Xong (bản đầu) | Màn "Chuỗi mới" mở từ nút cạnh ô soạn bài. Chỉ chữ, tối đa 10 phần; chưa có ảnh, hẹn giờ, gợi ý AI, bản nháp. |
| TH-06 | Xong | Sheet đăng lại: 6 cảm xúc, đăng lại nhanh, trích dẫn, gửi nhanh qua Chat Sovo, lưu, sao chép link, chia sẻ khác. Ô "Dịch AI" thay bằng "Chia sẻ khác" để giữ chức năng chia sẻ ra ngoài. |

### Quyết định kỹ thuật: lưu chuỗi tự nối

- Bảng mới `post_thread_parts` (migration `040_post_thread_parts.sql`): mỗi dòng là một phần chữ nối tiếp của một bài, vị trí 2–10, xóa theo bài gốc.
- Lý do: bài gốc vẫn là bài thường nên quyền xem, lượt thích, bình luận và đăng lại không đổi; phần nối tiếp chỉ được đọc cùng bài gốc nên không mở thêm đường truy cập. Không thêm cột vào `posts` để tránh sửa truy vấn bảng tin đang được sửa song song trên `main`.
- API: `POST /api/posts/{id}/thread-parts` với `{position, content}`; chỉ tác giả, không áp dụng cho bài đăng lại; gửi lại đúng phần đã lưu trả 200, sai thứ tự trả 409. Bài trả về có `threadParts`.
- Đánh số 040 để không trùng 029–039 đã có trên `main`. Khi đưa nhánh vào `main` cần gộp danh sách embed trong `internal/database/migrate.go`.
- Kiểm tra: `go test -p 1 ./...` với PostgreSQL 16 tạm thời, tất cả đạt (gồm test tích hợp mới).

## Trang 07b — Huy hiệu du lịch (22/12/2026)

Master chọn làm theo 6 mẫu thiết kế (Khởi hành, Xuyên Việt, Đông Á, 10 Quốc gia, Ẩm thực, Toàn cầu).

| Mã | Trạng thái | Ghi chú |
|---|---|---|
| BD-00 | Xong (bản đầu) | 6 huy hiệu ghép lớp đế + biểu tượng (ảnh 256px nén, tổng khoảng 180 KB), hào quang, sao, ánh holo. Huy hiệu chưa mở chuyển xám và ẩn lớp hiệu ứng. Chuyển động chỉ chạy ở thẻ ghim và màn chi tiết, tắt khi máy bật giảm chuyển động. Chưa có nghiêng máy 3D. |
| BG-01 | Xong | Màn Huy hiệu: thẻ ghim, cấp độ và thanh XP, lọc Tất cả / Đã mở / Đang cày / Hiếm, lưới 3 cột (2 cột khi máy hẹp). Mở từ màn Travel Passport. Chưa đổi thành 4 tab Việt Nam / Thế giới / Huy hiệu / Dấu mộc. |
| BG-02 | Một phần | Chi tiết: huy hiệu lớn, độ hiếm, XP, ngày mở, tiêu chí và nút ghim / bỏ ghim. Không làm bảng "5 lớp hoạt họa" (công cụ thiết kế) và nút "Chia sẻ lên Threads". |
| BG-03 | Chưa làm | Màn chúc mừng lên cấp. |
| COMP-01 | Xong | Thẻ đã mở, đang ghim, đang cày (thanh tiến độ), chưa mở, sắp ra mắt; khung xương khi tải. |
| COMP-02 | Một phần | Độ hiếm và thanh XP có trong màn Huy hiệu. Chưa gắn huy hiệu lên hồ sơ và bảng tin. |
| Backend | Xong | `badgeProgress`, `level`, `pinnedBadge` trong API hộ chiếu; `PUT /api/feed/travel/me/pinned-badge`; migration 041 thêm cột `pinned_badge`. Trường `badges` cũ giữ nguyên. Tiến độ tính từ check-in đã xác minh, không lưu trạng thái mở khóa. |

Luật đạt: Khởi hành = check-in đầu tiên; Xuyên Việt = 10 tỉnh; Đông Á = 3 trong CN, HK, JP, KP, KR, MN, MO, TW; 10 Quốc gia = 10 nước; Toàn cầu = 25 nước (theo 3 màn thiết kế; ma trận LAYERS-02 ghi "5 châu lục"); Ẩm thực = 15 bài check-in công khai có #amthuc (Master chọn 22/12/2026), đếm cả khi chưa có dữ liệu ranh giới. Cấp độ: XP theo độ hiếm (100 / 250 / 500 / 1000), mốc 500 / 1200 / 2000 / 3000 / 5000. Với 6 huy hiệu, tối đa 2.600 XP (Lv.3 Vàng); Lv.4–5 cần thêm huy hiệu trong bộ 12.
