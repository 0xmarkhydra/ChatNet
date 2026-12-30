# SOVO Mobile: đối chiếu design system

Đối chiếu DS-001–012 trong [MASTER](../../archive/proposals/SOVO-MOBILE-v1/MASTER.md#4-design-system) với [chuẩn SocCO](../../engineering/DESIGN_SYSTEM.md) và Flutter tại `8fd4c409`. Các liên kết FigCraft trỏ tới bản đang mở ngày 2026-12-20. Bản này có thay đổi chưa lưu. Các giá trị dưới đây cần đối chiếu lại sau khi lưu và duyệt thiết kế.

| Mã | FigCraft và SocCO | Flutter và việc cần kiểm |
| --- | --- | --- |
| DS-001 | [Foundations](figcraft://node/7) dùng nền và màu theo vai trò. Travel dùng cùng hệ token. | Dùng `SocoTokens` và theme hiện có. Kiểm biến thể nội dung Travel trên nền sáng/tối. |
| DS-002 | `accent` sáng `#2563eb`, `bg` `#f4f6fc`, `line` `#e2e8f5`. | `socoBlue` khớp màu nhấn. `socoCanvas` là `#f5f7fd`, `socoLine` là `#e8ecf7`. Cần chốt các màu nền và viền. |
| DS-003 | [Typography](figcraft://node/209) đặt Be Vietnam Pro cho chữ. | `theme.dart` khai báo Be Vietnam Pro. `pubspec.yaml` chưa đóng gói font. Kiểm fallback vi/en/zh/ja/ko và chữ có dấu. |
| DS-004 | [Icon](figcraft://node/267) dùng Lucide, kích thước 16/20/24. | Dùng `AppIcon` và `SocoTokens.iconSm`, `iconMd`, `iconLg`. Kiểm trạng thái chọn và nhãn truy cập. |
| DS-005 | [Scale](figcraft://node/267) có radius 8/12/16/22 và khoảng cách 4/8/12/16/20/24/32. | Khớp `SocoTokens`. Chip dùng 8, input và button dùng 12, card dùng 16, brand card dùng 22 theo đề xuất DS-005. |
| DS-006 | [Elevation](figcraft://node/588) phân lớp bề mặt và overlay. | Dùng shadow SocCO khi có. Kiểm bề mặt thường, sheet và dialog trước khi chốt giá trị Flutter. |
| DS-007 | [Color tokens](figcraft://node/7) có Light và Dark. | `dark_mode.dart` dùng bộ lọc màu toàn app. Cần kiểm token tối và chế độ System trên từng màn. |
| DS-008 | [Accent](figcraft://node/143) có năm bảng màu. | Theme Flutter có màu thương hiệu. Cần đối chiếu từng bảng với trạng thái chọn và độ tương phản. |
| DS-009 | [Wallpaper](figcraft://node/143) có hình nền và ảnh cá nhân. | Dùng `chat_wallpaper_sheet.dart`. Kiểm chữ và nút trên ảnh, phạm vi theo hội thoại. |
| DS-010 | [System states](figcraft://node/458) có trạng thái tải, rỗng và lỗi. | Thiết kế skeleton cho nội dung chưa có dữ liệu. Giữ nội dung đã tải khi làm mới và có nút thử lại khi lỗi. |
| DS-011 | [Motion](figcraft://node/267) có phương án giảm chuyển động. | Một số màn dùng `MediaQuery.disableAnimationsOf`. Kiểm thứ tự đọc, độ tương phản, vùng chạm ít nhất 44 và Reduce Motion trên từng màn. |
| DS-012 | [Scale](figcraft://node/267) có `touchMin` 44 và các token kích thước. | `SocoTokens.touch` là 44. Bàn giao tên token, trạng thái chọn, lỗi, tải và vô hiệu hóa cùng màn thiết kế. |

Chưa có phê duyệt đầy đủ cho các biến thể trên. Cần lưu bản thiết kế, chốt màu lệch và kiểm token tối trước khi xác nhận khớp Flutter. Kiểm tra thiết bị và WCAG còn chưa chạy.

## Đối chiếu bản tích hợp ngày 2026-12-30

Các dòng trên ghi nhận baseline `8fd4c409`. Bản hiện tại dùng
`SovoColors` và palette sinh từ `design/tokens/sovo.tokens.json`.
Giá trị Flutter được ghi trong [quy chuẩn UI](../../engineering/FLUTTER_UI_STANDARDS.md).
Đối chiếu Light/Dark của F01 với các vai trò `bg`, `surface`,
`surfaceMuted`, `line`, `text`, `text2`, `surface2` và `bubbleIn`.
Màu nhấn tối và chuyển màu bong bóng theo quyết định trong quy chuẩn UI.
Không đổi thiết kế nguồn. Kiểm tra token sinh tự động và test theme trong
Flutter. Kiểm tra thiết bị và nghiệm thu từng màn thuộc các phiếu riêng.
