# Sovo Mobile — Đồng bộ thiết kế FigCraft (20/12/2026)

Nguồn thiết kế chính: `docs/design/ChatNet-Mobile.figcraft` (14 trang, đối chiếu nhánh `task/sovo-mobile-figcraft-20261219`).
Các trang đã cập nhật/thêm mới:

- **Page 03b (`03b — Gửi Danh thiếp (Contact Card)`)**: Chốt mẫu **`Gửi Danh thiếp 3` — Thẻ Doanh nhân (Executive Pass)** làm mẫu chính thức (giữ V1/V2 làm tham chiếu), bổ sung 3 màn Dark Mode đầy đủ trực quan: `CC-D1` (hội thoại 2 trạng thái chưa kết bạn / bạn bè), `CC-D2` (bottom sheet chọn bạn gửi danh thiếp có ảnh thật, tìm kiếm, lọc), `CC-D3` (modal xem trước live Thẻ Doanh nhân, công tắc SĐT/QR, ô lời nhắn, nút gửi).
- **Page 09 (`09 — Cập nhật Android & Bổ sung Thiết kế`)**: 13 khung điện thoại (390×844 và 320×844) xử lý các mục 1–10 và 18.
- **Page 10 (`10 — Hệ thống Thiết kế & Khắc phục Nợ`)**: 4 bảng kiểm toán/đặc tả, 1 khung Dark Mode xem trước, 1 thư viện Skeleton và 3 màn hình còn thiếu (`DS-008`, `DS-009`, `IA-003`) xử lý các mục 11–17.
- **Page 11 (`11 — Đầy đủ 5 Tab Theme Tối (Full Dark Mode)`)**: Đầy đủ 5 tab chính + Chợ Sovo trong OLED Dark Mode thật (ảnh/avatar thật, Liquid Glass Dark bottom nav, biến `ChatNet Tokens` mode `Dark`): `DM-01` (Tab 1 Tin nhắn), `DM-02` (Tab 2 Danh bạ), `DM-03` (Tab 3 Khám phá), `DM-04` (Tab 4 Bảng tin), `DM-05` (Tab 5 Cá nhân), `DM-06` (Chợ Sovo AI mở từ Khám phá).

Biến token mới đã bổ sung (không đổi tên/xóa 23 biến cũ):

- **`ChatNet Tokens` (Light / Dark):** `accentText` (`#2563EB` / `#60A5FA`), `reactionLike` (`#EE416A` / `#FB7185`), `greenText` (`#0F766E` / `#2DD4BF`), `emeraldText` (`#15803D` / `#4ADE80`), `orangeText` (`#B45309` / `#FBBF24`), `skeletonBase` (`#E2E8F5` / `#192644`), `skeletonHighlight` (`#EEF3FF` / `#23314E`).
- **`Accent Palettes`:** `paletteAccentTextAA` (`#2563EB`, `#0369A1`, `#047857`, `#C2410C`, `#7C3AED`).
- **`Sovo Scale Tokens`:** `radiusSm=8`, `radiusMd=12`, `radiusLg=16`, `radiusXl=22`, `radiusFull=999`, `space1..8` (`4/8/12/16/20/24/32`), `iconSm=16`, `iconMd=20`, `iconLg=24`, `touchMin=44`.

## 1. Giao diện vừa làm, đã bổ sung thiết kế FigCraft (Mục 1–7)

| # | Mã | Khung FigCraft (Page 09) | Quyết định & quy chuẩn bàn giao cho Flutter |
|---|---|---|---|
| 1 | `MSG-006` | `UP-01` | Nghỉ: chỉ nút Phát `44×44`, waveform, thời lượng. Đang phát (hoặc tạm dừng giữa chừng): hiện hàng dưới gồm thanh tiến độ (track `4–6px`, radius `3`, vùng chạm dọc `44px`) và nút tốc độ `1× / 1.5× / 2×` (`≥ 44×44`, code hiện tại `48×48`), có nhãn đọc màn hình `chat.voicePlaybackSpeed`. |
| 2 | `MSG-005` | `UP-02` | Sửa `chat_screen.dart:6561`: nâng nút `"Xem bản gốc / Xem bản dịch"` từ `Size(44, 32)` lên `Size(44, 44)` (`SocoTokens.touch`). Giữ phần thị giác dạng pill cao `28px`, radius `8`, đệm ngang `12px` bên trong vùng chạm `44px`. |
| 3 | `SOC-008` | `UP-03` | Menu `···` của bình luận (`feed_post_detail.dart:863`) nâng từ `24×24` lên `44×44` (giữ icon `LucideIcons.ellipsis` `16px`). Mục `"Dịch bình luận"` / `"Hiện bản gốc"` dùng icon `LucideIcons.languages`. Bản dịch nằm dưới bình luận: viền trái `3px` `#2563EB` (Dark `#60A5FA`), nền `#EDF3FF` (Dark `#1E3A8A40`), radius `[0, 10, 10, 0]`. Thay vòng xoay `14px` bằng skeleton 2 dòng. |
| 4 | `AI-011` | `UP-04` | Mỗi thẻ câu (VI→JA và JA→VI) đặt pill tốc độ đọc `0.75× / 1× / 1.25×` (`44×44`) ngay cạnh nút loa `44×44` (`LucideIcons.volume2`). Hiện banner cảnh báo hết lượt (`HTTP 429`, `AI-014`) dẫn tới lịch sử cục bộ đã lưu. |
| 5 | `DS-007` | `UP-05` (320px) | Giữ 3 lựa chọn thống nhất tên `Sáng`, `Tối`, `Theo hệ thống`. Nếu `width < 360dp` **hoặc** `textScale ≥ 1.3×`, tự động chuyển từ hàng 3 cột ngang (`height: 68px`) sang danh sách radio dọc (`minHeight: 52px`) để không cắt chữ `"Theo hệ thống"`. |
| 6 | `MSG-007` | `UP-06` | Thay AppBar/ListTile Material mặc định bằng Sovo Page Header (`Back 44×44`, tiêu đề + tên nhóm + nút `+`). Tab pill `Link mời (N)` / `Yêu cầu (N)`. Thẻ link có chip hạn `1 ngày / 7 ngày` (`44px`), nút `Sao chép`, `Chia sẻ`, `Thu hồi` (xác nhận trước khi thu hồi). Thẻ yêu cầu có `Duyệt` / `Từ chối` (`44px`). Quyền `403` hiện thẻ giải thích rõ. Lối mở: nút icon `LucideIcons.link` (`44×44`) cạnh `Thêm thành viên` (`LucideIcons.userPlus`) trong Quản lý nhóm. |
| 7 | `MSG-012` | `UP-07` | Thay `AppBar` mặc định trong `chat_screen.dart:4277` bằng Sovo Page Header (nền trắng, viền đáy `#E2E8F5`, `Back 44×44`, tiêu đề `"Lịch sử cuộc gọi"` + tên hội thoại). Bộ lọc `Tất cả / Nhỡ (N)` theo `CL-07`. Có trạng thái rỗng kèm nút `"Gọi thoại ngay"`. |

## 2. Chỗ đặt còn thiếu & Story hết hạn (Mục 8–10, 18)

| # | Mã | Khung FigCraft (Page 09) | Quyết định chốt |
|---|---|---|---|
| 8 | `MSG-008` | `PL-01a`, `PL-01b` (320px) | Mặc định **thu gọn** thành nút `🔍` (`44×44`) ở góc phải header. Khi chạm, ô tìm **thay thế ngay dòng tiêu đề** bên trong header `56px` — tổng chiều cao chrome không đổi nên danh sách tệp không bị đẩy xuống ở màn `320px` chữ lớn. |
| 9 | `MSG-012` | `PL-02` | Giữ nguyên hàng 4 nút tròn của `CT-03` (`Nhắn tin`, `Gọi thoại`, `Video`, `Tắt báo`). Đặt **`Lịch sử cuộc gọi`** làm **dòng đầu tiên** trong thẻ thông tin phía dưới (`minHeight: 52px`, hiện số cuộc/nhỡ + mũi tên `›`), đồng thời có lối phụ trong menu `···`. |
| 10 | `IA-001` | `PL-03a`, `PL-03b` | **Chợ:** Bỏ nút túi mua sắm trên header Khám phá; lối vào chính thức là ô **`Chợ AI / Chợ Sovo`** trong lưới 4 tiện ích nhanh (`Bản đồ`, `Cộng đồng`, `Chợ Sovo`, `Đã lưu`) + thẻ Chợ gần bạn bên dưới (khớp `DC-01`). **Header Chat:** **XÓA** nút Khám phá (`header-explore`) vì đã có tab Khám phá ở thanh dưới; chỉ giữ `[Dịch AI] [Chuông] [Soạn mới]`. Bỏ tương tự `market-header-explore`. |
| 18 | `SOC-005` | `UP-08` | **Chặn phát media đã hết hạn.** Trong hàng đợi Stories tự động bỏ qua mục hết hạn. Khi mở từ reply chat cũ / deep link: hiện thẻ kính mờ trên nền `#0B1222` (`"Tin này đã hết hạn"`), khóa ô trả lời/thả cảm xúc, nút `Đóng` + `Xem hồ sơ`. Nếu là chủ bài, hiện thêm `"Lưu vào Tin nổi bật"`. |

## 3. Hệ thống thiết kế & Khắc phục nợ (Mục 11–17, Page 10)

### 11. Chế độ tối thật (`DS-007`, `REL-004` — `DS-11`, `DS-11b`)
Xóa ma trận đảo màu `darkModeFilter` / `DarkImageGuard`, chuyển sang `ColorScheme.dark()` sinh từ `ChatNet Tokens`:

| Token | Light | Dark | Contrast Dark | Trạng thái |
|---|---|---|---|---|
| `bg` | `#F4F6FC` | `#080D1A` | — | Canvas OLED |
| `surface` | `#FFFFFF` | `#121B30` | `15.96:1` (ink) | AA PASS |
| `surfaceSoft` | `#EEF3FF` | `#192644` | `6.94:1` (muted) | AA PASS |
| `ink` | `#111B33` | `#F4F7FC` | `18.06:1` / bg | AA PASS |
| `muted` | `#52627E` | `#A1B2CA` | `7.95:1` / surface | AA PASS |
| `accentText` | `#2563EB` | `#60A5FA` | `6.74:1` / surface | AA PASS |
| `line` | `#E2E8F5` | `#23314E` | Divider / border | OK |
| `reactionLike` | `#EE416A` | `#FB7185` | `6.37:1` / surface | AA PASS |
| `greenText` | `#0F766E` | `#2DD4BF` | `9.21:1` / surface | AA PASS |
| `emeraldText` | `#15803D` | `#4ADE80` | `9.84:1` / surface | AA PASS |
| `orangeText` | `#B45309` | `#FBBF24` | `10.27:1` / surface | AA PASS |

> **Lưu ý tương phản nút Primary ở Dark Mode:** chữ `#FFFFFF` trên nền `#3B82F6` chỉ đạt `3.68:1` (không đạt AA chữ thường). Phải dùng nền `#2563EB` + chữ `#FFFFFF` (`5.17:1 AA`), hoặc nền `#3B82F6` + chữ `#080D1A` (`5.27:1 AA`).

### 12. Đóng gói Font `Be Vietnam Pro` & CJK (`DS-003` — `DS-12`)
- `mobile/pubspec.yaml` hiện chưa khai báo font asset. Đề xuất đóng gói `Be Vietnam Pro` (SIL OFL 1.1, weights `400/500/600/700`, subset Latin + Vietnamese ~180KB) sau khi chủ repo duyệt license.
- CJK (`zh`, `ja`, `ko`): `fontFamilyFallback` ưu tiên Noto Sans SC/JP/KR (phân phối gói riêng / Play Feature Delivery vì mỗi bộ 10–15MB). Mặc định an toàn: font CJK hệ thống + `lineHeight: 1.50`, không khóa `TextScaler`.

### 13. Chuẩn hóa 299 `BorderRadius.circular()` viết tay (`DS-005` — `DS-13`)
Kiểm toán nhánh `cbd47294` (`mobile/lib/*.dart`): **299** chỗ gọi `BorderRadius.circular(...)`.

| Giá trị cũ (số lần) | Token đích (`SocoTokens`) |
|---|---|
| `2` (5), `4` (3), `6` (4) | `xs` `4px` (track / progress bar) |
| `8` (7), `9` (12), `10` (19) | `radiusSm = 8px` (38 chỗ) |
| `11` (5), `12` (53), `13` (7), `14` (21) | `radiusMd = 12px` (86 chỗ) |
| `15` (10), `16` (31), `18` (20), `19` (3) | `radiusLg = 16px` (64 chỗ) |
| `20` (37), `22` (6), `24` (8) | `radiusXl = 22px` (51 chỗ) |
| `28` (3), `32` (4), `50` (3) | `StadiumBorder` / `radiusFull = 999` |

Migrate theo từng feature/PR, không sửa hàng loạt một lượt.

### 14. Đồng bộ Icon Material → Lucide (`DS-004` — `DS-14`)
Kiểm toán nhánh `cbd47294` (`mobile/lib/*.dart`): **509** `Icons.*` (75%) vs **168** `LucideIcons.*` (25%).
Ưu tiên đầu: `Icons.translate_rounded` (FAB phiên dịch) → `LucideIcons.languages`; xóa `Icons.explore_outlined` ở header Chat; các nhóm phổ biến nhất: `close_rounded (16) → x`, `arrow_back_rounded (13) → arrowLeft`, `chevron_right_rounded (13) → chevronRight`, `broken_image_outlined (13) → imageOff`, `chat_bubble_outline_rounded (12) → messageCircle`, `refresh_rounded (9) → refreshCw`, `location_on_outlined (9) → mapPin`, `search_rounded (8) → search`, `add_rounded (8) + add (6) → plus`, `cloud_off_outlined (7) → cloudOff`, `storefront_outlined (7) → store`, `edit_outlined (7) → pencil`, `person_add_alt_1_rounded (7) → userPlus`, `notifications_off_outlined (6) → bellOff`, `push_pin_outlined (6) → pin`, `delete_outline (6) → trash2`.

### 15. Skeleton Loading (`DS-010` — `DS-15`)
5 mẫu chuẩn thay thế vòng xoay: dòng hội thoại Inbox, bong bóng tin nhắn + dịch bình luận, thẻ bài viết Feed, lưới ảnh chia sẻ 3 cột.
Tokens: Light `#E2E8F5 ↔ #EEF3FF`, Dark `#192644 ↔ #23314E`, chu kỳ `1200ms` tuyến tính; bật Reduce Motion → giữ màu tĩnh.

### 16. Vùng chạm nhỏ (`DS-011` — `DS-16`)
Danh sách cần nâng lên `≥ 44×44px` trên nhánh `cbd47294` (`minimumSize: Size.square(SocoTokens.touch)`, giữ icon `16–20px` ở giữa, khoảng cách nút kế bên `≥ 4px`):
- `feed_post_detail.dart:863` — menu bình luận `···`: `24×24 → 44×44`
- `chat_screen.dart:6561` — `"Xem bản gốc / dịch"`: `44×32 → 44×44`
- `contacts_screen.dart:1516, 1631, 2296` — nút thao tác: `h30 → h44`
- `interpretation_screen.dart:1965` — nút phụ: `h30 → h44`
- `call_history_screen.dart:526` — nút gọi lại: `32×32 → 44×44`
- `contact_friend_profile_sheet.dart:70, 109` — nút đóng/tùy chọn: `32 → 44`
- `auth_screen.dart:894`, `global_search_screen.dart:358` — `h32 → h44`
- `feed_post_detail.dart:1712` — `32×36 → 44×44`
- `chat_screen.dart:5022` — `h39 → h44`

### 17. Ba màn hình mới (`DS-008`, `DS-009`, `IA-003` — `DS-17a/b/c`)
- **`DS-17a` (`DS-008` Bảng màu nhấn):** 5 lựa chọn với biến `paletteAccentTextAA` đạt WCAG 2.2 AA (`SocCO Indigo #2563EB 5.17:1`, `Ocean Blue #0369A1 5.93:1`, `Emerald #047857 5.48:1`, `Sunset Coral #C2410C 5.18:1`, `Royal Violet #7C3AED 5.70:1`) kèm xem trước trực tiếp bong bóng/nút và `"Khôi phục mặc định"`.
- **`DS-17b` (`DS-009` Hình nền ảnh cá nhân):** xem trước ảnh thật kèm scrim Dim (mặc định `35%`) + Blur (`2px`), chọn từ thư viện, áp dụng cho 1 hội thoại hoặc tất cả, khôi phục mặc định, xử lý từ chối quyền ảnh và nén ảnh `> 10MB` cục bộ.
- **`DS-17c` (`IA-003` Mật độ hiển thị):** 3 mức `Gọn gàng (56px / Av 40 / Pad 8)`, `Cân bằng — Mặc định (68px / Av 44 / Pad 12)`, `Thoải mái (80px / Av 48 / Pad 16)`, lưu cục bộ `soco.ui.density`. Giữ chữ body `≥ 14px` và vùng chạm `≥ 44×44px` ở mọi mức.

## 4. Gửi Danh thiếp — Thẻ Doanh nhân (Executive Pass) & Đầy đủ 5 Tab Theme Tối

- **Mẫu danh thiếp chính thức (Page `03b`):** **`Gửi Danh thiếp 3` — Thẻ Doanh nhân (Executive Pass)** (`✓ CHỐT`). V1 (Zalo Classic) và V2 (Tối giản Sáng) chuyển thành `Tham chiếu`.
  - **`CC-D1` (Dark Chat):** Hiển thị cả 2 biến thể *chưa kết bạn* (banner gradient indigo-violet + `Kết bạn / Nhắn tin / Lưu số`) và *đã kết bạn* (nền slate `#121B30` + viền `#23314E` + `Gọi điện / Nhắn tin / Hồ sơ`), đều có avatar thật và mã QR.
  - **`CC-D2` (Dark Bottom Sheet — khớp `contact_card_picker.dart`):** Drag handle, tiêu đề `"Gửi danh thiếp"` + `"Mẫu: Thẻ Doanh nhân"`, ô tìm tên/`@username`, chip lọc (`Tất cả / Gần đây / Bạn bè`), 4 hàng bạn bè với avatar thật và trạng thái đã chọn, CTA `"Xem trước Thẻ Doanh nhân (1)"` (`48px`).
  - **`CC-D3` (Dark Preview & Confirm Modal):** Nhúng trực tiếp bản sao live của thẻ Executive Pass trên nền `#080D1A`, nhãn emerald `"✓ Mẫu đã chọn: Thẻ Doanh nhân"`, công tắc `"Hiển thị số điện thoại trên thẻ"` / `"Đính kèm mã QR kết nối nhanh"`, ô lời nhắn, nút `"Gửi Thẻ Doanh nhân"` (`48px`) và `"Đổi người nhận"` (`44px`).
- **Đầy đủ 5 Tab Theme Tối + Chợ Sovo (Page `11`, OLED Dark Mode):** toàn bộ đều dùng `Variable Mode: Dark` (`#080D1A` / `#121B30` / `#192644` / `#23314E` / `#F4F7FC` / `#A1B2CA` / `#2563EB` / `#60A5FA`), thanh `Sovo Liquid Glass Nav` bản tối (`#0F172A` opacity `0.86`, icon/chữ phụ `#94A3B8`, pill đang chọn phát sáng xanh):
  - `DM-01` — Tab 1: **Tin nhắn** (Travel Mode banner, Stories, thư mục, hội thoại có trạng thái ghim/unread/mute, không có nút Khám phá trùng trên header).
  - `DM-02` — Tab 2: **Danh bạ** (Bạn đồng hành, Liên hệ tin cậy tối xanh ngọc `#064E3B`, lời mời kết bạn, danh sách đang hoạt động với avatar thật).
  - `DM-03` — Tab 3: **Khám phá** (lưới 4 ô với `Chợ AI` là lối vào chính thức của Chợ, hero ảnh Shibuya thật, thẻ eSIM/Tour thật).
  - `DM-04` — Tab 4: **Bảng tin** (4 tab, Stories 24h, bài viết ảnh thật, tim `#FB7185`, nút `Dịch EN`).
  - `DM-05` — Tab 5: **Cá nhân** (avatar thật + vòng cầu vồng, thẻ **Sovo Travel Passport**, tab chuyến đi/bài viết/đã lưu/giới thiệu, chuyến Tokyo — Kamakura 2026).
  - `DM-06` — **Chợ Sovo AI** (mở từ Khám phá, lưới 2×2 ảnh thật, banner **AI Chat-to-List** nền tím đậm `#1E1B4B → #3B0764`).
