# Sovo Flutter UI Standards

**Status:** Quy chuẩn bắt buộc đối với UI Flutter mới hoặc được sửa. Áp dụng từng feature; không cho phép tự ý viết lại toàn bộ ứng dụng, cài dependency hoặc thay đổi API. Web/PWA và Flutter là hai implementation của cùng Sovo Design System.

## 1. Nguồn chuẩn và phạm vi

- Đọc [DESIGN_SYSTEM.md](DESIGN_SYSTEM.md) (ngôn ngữ thiết kế chung; giá trị token của Flutter theo mục 3), [FLUTTER_STRUCTURE.md](FLUTTER_STRUCTURE.md), [AGENT_FILE_OWNERSHIP.md](AGENT_FILE_OWNERSHIP.md) và [PROMPT_JS_TO_DART.md](../../mobile/PROMPT_JS_TO_DART.md) trước khi chuyển đổi giao diện.
- Tài liệu này quy định cách triển khai Design System trên Flutter; PROMPT_JS_TO_DART quy định quy trình chuyển đổi và chứng minh parity. Không thay thế hợp đồng backend, quy tắc kiến trúc hay quy tắc bảo mật.
- Chuẩn đối chiếu cho Flutter là `docs/design/ChatNet-Mobile.figcraft`, bản sửa gần nhất, do chủ dự án thiết kế; nếu khác token chung, ghi rõ variant đã duyệt. Không lấy ảnh làm lý do suy đoán khi có source/computed style.
- Không tự chỉnh sửa file `.figcraft`, thêm tab hoặc suy ra bố cục mới từ roadmap cũ. Chỉ thay đổi thiết kế khi chủ dự án chỉ đạo rõ phạm vi; hồ sơ đồng bộ và roadmap cũ trong `docs/archive/design/` chỉ dùng để tra cứu lịch sử.
- Web dùng React, Tailwind v4, shadcn/ui source-owned và lucide-react. Flutter dùng widget native; không nhúng WebView hoặc sao chép JSX/CSS để giả lập native UI.

## 2. Stack UI và icon đích

| Hạng mục | Web/PWA | Flutter |
| --- | --- | --- |
| UI primitives | shadcn/ui + Radix | shadcn_ui 0.59.0 (đã chọn cho Flutter 3.44.9) |
| Icon | lucide-react | lucide_icons_flutter 3.1.0 (tương thích shadcn_ui 0.59.0) |
| Design tokens | soco-theme.css, tailwind.css | ThemeData, TextTheme và semantic tokens ở core/theme |
| Shared controls | frontend/src/shared/ui | mobile/lib/core/widgets |
| Feature widgets | features/<feature>/components | features/<feature>/presentation/widgets |

- Chỉ một bộ icon chính: Lucide. Dùng cùng tên/hình dạng ngữ nghĩa trên hai nền tảng (Heart, MessageCircle, Ellipsis, Bookmark, Repeat2, Send, v.v.). Icon mới dùng primitive chung AppIcon khi đã được triển khai; không phát sinh painter, SVG/path hay icon pack riêng theo feature.
- Trong giai đoạn chuyển tiếp, tái sử dụng widget/icon hiện có; Material/Cupertino/icon tự vẽ cũ là legacy, không phải mẫu cho code mới. Ngoại lệ icon hệ thống, thương hiệu hoặc chưa có trong Lucide phải có lý do và owner duyệt.
- Size icon compact/default/prominent = 16/20/24 logical px; stroke Lucide tương ứng Web (thường 2 trên viewBox 24). Icon-only phải có tooltip/semantics. Nút có icon 16px không đồng nghĩa hit target 16px: đảm bảo vùng chạm chính ít nhất 44×44 logical px, không chồng hit target.
- Chỉ tích hợp package sau khi được chủ repo duyệt riêng, kiểm tra phiên bản Dart/Flutter tương thích, license, khả năng Android/iOS/Web, kích thước build, accessibility và motion. Khóa phiên bản được kiểm chứng; không thêm UI kit thứ hai. Không đổi root app/theme hoặc router chỉ vì chọn shadcn_ui.
- Primitive chung có variant và state nhất quán với Web: primary/secondary/outline/ghost/destructive; Button, IconButton, Input, Dialog, Sheet, Menu/Dropdown, Tabs, Toast, Avatar, Badge, Skeleton. Giữ focus, keyboard, Back/Escape, disabled/loading, semantics, safe area; state nghiệp vụ vẫn do feature sở hữu.

## 3. Token và typography

Nguồn giá trị của Flutter là bản thiết kế `docs/design/ChatNet-Mobile.figcraft` (biến màu, trang 00, 10 và 11). Token Web tại frontend/src/styles chỉ là nguồn của Web/PWA. Flutter chỉ có một bộ màu semantic ở core/theme; không thêm bộ màu khác. Ngày 2026-12-23 chủ dự án chốt: màu trong code lệch bản thiết kế thì sửa theo bản thiết kế.

| Biến màu | Vai trò | Sáng | Tối |
| --- | --- | --- | --- |
| bg | Nền màn hình | #F4F6FC | #080D1A |
| surface | Thẻ, đầu màn, bảng trượt | #FFFFFF | #121B30 |
| surfaceSoft | Nền phụ, vùng chọn | #EEF3FF | #192644 |
| surfaceMuted | Nền phụ nhạt | #F7F9FE | #162139 |
| ink | Chữ chính | #111B33 | #F4F7FC |
| muted | Chữ phụ | #52627E | #A1B2CA |
| accent | Màu nhấn | #2563EB | #3B82F6 |
| accentSoft | Nền nhấn nhạt | #EDF3FF | #1E3A8A (44%) |
| violet | Màu nhấn phụ | #7C3AED | #A78BFA |
| green | Xanh ngọc, mảng màu và icon | #0D9488 | #2DD4BF |
| emerald | Xanh lá, mảng màu và icon | #16A34A | #4ADE80 |
| orange | Cam, mảng màu và icon | #D97706 | #FBBF24 |
| red | Đỏ, mảng màu và icon | #E11D48 | #FB7185 |
| line | Đường kẻ, viền | #E2E8F5 | #23314E |
| navy | Nền xanh đen | #0B1222 | #050812 |
| bubbleIn | Bong bóng tin nhận | #FFFFFF | #17233E |
| scrim | Lớp phủ sau bảng trượt, hộp thoại | #0B1222 (32%) | #020617 (66%) |
| accentText | Chữ và link nhấn | #2563EB | #60A5FA |
| reactionLike | Tim đã thích | #EE416A | #FB7185 |
| greenText | Chữ xanh ngọc | #0F766E | #2DD4BF |
| emeraldText | Chữ xanh lá | #15803D | #4ADE80 |
| orangeText | Chữ cam | #B45309 | #FBBF24 |
| skeletonBase | Nền khung chờ | #E2E8F5 | #192644 |
| skeletonHighlight | Vệt sáng khung chờ | #EEF3FF | #23314E |

- Nút chính ở cả hai chế độ: nền #2563EB, chữ trắng.
- Bong bóng tin gửi chuyển màu từ góc trên trái xuống góc dưới phải, chữ trắng: sáng #2563EB sang #6D4AEF, tối #2E5BE6 sang #5B4BE0. Đây là variant đã duyệt, khác biến `bubbleOut` xanh trơn trong bản thiết kế. Không áp dụng cho nút chính.

Bảng dưới là mapping logical px; không quy đổi sang physical px theo DPR.

| Token typography | Logical px |
| --- | ---: |
| caption | 12 |
| label | 13 |
| body | 14 |
| subtitle | 16 |
| section | 18 |
| page | 20 |
| display | 24 |

- Font app là Be Vietnam Pro theo thiết kế FigCraft DS-12 (đóng gói tại `mobile/assets/fonts/`, weight 400/500/600/700); chữ Trung/Nhật/Hàn dùng font hệ thống fallback. Không giả định SF Pro Text tồn tại trên Android/Windows. Weight body 400, label 500–600, section 600–700, page 700. Line-height tight 1.25, normal 1.5, relaxed 1.65 theo vai trò. Weight lớn nhất là 700; khung thiết kế ghi 800 thì dùng 700. Cỡ chữ nhỏ nhất là 12; chỉ chữ trang trí được nhỏ hơn.
- UI Mobile mặc định compact/balanced theo thiết kế; tiêu đề trang chi tiết Feed dùng variant section 18, nội dung bài viết/bình luận body 14, metadata 12 theo hướng điều chỉnh đã thống nhất. Các variant được duyệt không làm thay đổi scale toàn cục. Tôn trọng TextScaler và accessibility; không ép tắt text scaling. Không tạo font/size cục bộ để vá overflow.
- Spacing = 4/8/12/16/20/24/32. Gutter thường 16; Feed full-bleed và các layout đã duyệt có thể dùng variant riêng. Radius sm/md/lg/xl = 8/12/16/22. Control sm/md/touch = 36/40/44; 36 dành cho density desktop, không giảm vùng chạm mobile.
- Semantic color: primary, supporting accent, canvas, surface, text, muted, border, success, warning, danger, info và reaction. Giá trị theo bảng màu ở trên; không thay reaction bằng primary. Dark mode chỉ triển khai theo theme semantic đã duyệt, không đảo màu từng widget.
- Motion fast/normal/slow = 120/200/320ms; animation header/navigation 540ms đã duyệt là variant chuyên biệt của shell, không áp dụng mọi nơi. Hỗ trợ reduced motion, tránh layout thrash, giữ gesture, scroll owner và trạng thái. Glass dùng tiết chế cho navigation/overlay; nội dung và controls phải rõ.

## 4. Kiến trúc và ownership

- Đích: mobile/lib/core/theme/ chứa semantic token, theme adapters; core/widgets/ chứa primitive UI thật sự độc lập feature. Chỉ thêm abstraction khi có nhu cầu dùng chung; không tạo hệ thống theme song song hoặc wrapper không mang giá trị.
- Widget feature ở features/<feature>/presentation/widgets; gọi repository qua state theo FLUTTER_STRUCTURE, không phát sinh HTTP request trực tiếp từ UI mới. API, auth, realtime, E2EE, outbox, translation và dữ liệu giữ nguyên contract.
- Không di chuyển file legacy ngoài nhiệm vụ. Migration vị trí tách riêng theo FLUTTER_STRUCTURE. Một owner cho mỗi file; thay đổi core/theme, core/widgets, pubspec/lock hoặc app.dart cần phối hợp chủ repo và owner trước.
- Ưu tiên một vertical slice Feed/Chi tiết bài viết, kiểm tra parity và được duyệt trước khi mở rộng Chat, Profile, Contacts, Discover. Không mass replace icon/UI hoặc tạo hai implementation cùng chức năng lâu dài.

## 5. Emoji, sticker và i18n

- Tái sử dụng catalog/asset chính thức đang dùng ở Web; kiểm tra source thực tế, ID, URL, format, license, group, preview, cache và fallback. Giữ wire contract để sticker gửi Web nhận Mobile và ngược lại; không tạo catalog thứ hai hoặc hardcode URL khác. Thư viện/pack Emoji hoặc Sticker mới cần duyệt riêng. Emoji không thay thế icon điều hướng.
- UI mới/sửa không hardcode chuỗi. Dùng tr(context, key) và cơ chế i18n Flutter hiện hữu; đối chiếu key Web và mục 7.1 PROMPT_JS_TO_DART, gồm giới hạn bundle, version, fallback, định dạng locale. Hỗ trợ vi/en/zh/ja/ko theo policy chung; sự khác biệt giữa catalogue typed Web và bundle Flutter phải được báo cáo, không tự dựng hệ thống song song. Ngôn ngữ hệ thống, ngôn ngữ UI và target translation là ba cấu hình riêng.
- Giữ nguyên dữ liệu người dùng, tên, ID, file name và API values; kiểm tra đổi locale không mất draft/selection, tiếng Việt có dấu và nhãn CJK/dài. Nếu backend dịch chưa có hoặc bundle lỗi, ghi BLOCKED chứ không coi fallback tiếng Việt là PASS.

## 6. Nghiệm thu mỗi thay đổi

- Đối chiếu PWA mobile và Flutter cùng trạng thái, locale, backend/tài khoản test được phép, viewport 390 logical px, kiểm thêm 320 và màn thấp; dùng thiết bị/emulator khi có. Kiểm tra text scaling, 200% khi khả thi, keyboard, touch, safe area, scroll, loading/empty/error/retry và gesture. Không bỏ action để đẹp hơn.
- Chạy dart format, flutter analyze, test feature và test liên quan primitive dùng chung. Chạy build theo phạm vi được giao (tham chiếu PROMPT_JS_TO_DART mục 9). Báo PASS/FAIL/NOT RUN/BLOCKED; hot reload/analyzer không chứng minh hành vi runtime. Web check:design-system không tự kiểm code Dart.
- Ghi rõ source Web, widget Flutter, token/variant, before/after screenshot hoặc visual gap, dependency và ngoại lệ. Không tăng baseline, không thay test để che regression. Không commit/push/merge khi chưa được yêu cầu.
- Đợt đầu được chủ repo duyệt: dùng AppIcon, AppOutlineButton, SocoTokens và ShadTheme adapter; thí điểm tại Feed/Chi tiết bài viết. Giữ MaterialApp và Navigator. Phiên bản shadcn_ui 0.60+ yêu cầu Flutter 3.47 và migration Material/Cupertino; không nâng SDK trong đợt này. Active Heart/Bookmark giữ glyph tô đặc legacy để không mất dấu hiệu chọn, cho đến khi có asset Lucide tô đặc được duyệt. Shared sticker catalog và các feature khác chưa migration. Kiểm chứng runtime/build và tương thích nền tảng trước khi mở rộng.
