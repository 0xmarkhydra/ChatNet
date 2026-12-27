# Sovo (ChatNet) — Kế hoạch Thiết kế Dài hạn 50 Bước

Nhánh triển khai: **`nguyentoanA`**  
Cập nhật lần đầu: **2026-12-27**  
Nguyên tắc bắt buộc:
- `docs/design/ChatNet-Mobile.figcraft` là nguồn chân lý do chủ dự án sở hữu — **không tự ý chỉnh sửa file `.figcraft`**, không tự thêm tab mới ngoài **5 tab chuẩn** (`Chat`, `Contacts`, `Explore`, `Feed`, `Profile`).
- Mọi UI mới trên Web dùng **Tailwind v4 + Sovo tokens** (không viết thêm CSS thủ công); Mobile dùng `SocoTokens` + `context.sovo`.
- Mọi chuỗi hiển thị mới hỗ trợ đầy đủ **5 ngôn ngữ** (`vi`, `en`, `zh`, `ja`, `ko`).
- Tối ưu hiển thị song song **Light Mode** và **OLED Dark Mode (`#080D1A / #121B30`)**.

---

## Trạng thái tổng quan
- `DONE`: Đã triển khai, kiểm thử và push trên `nguyentoanA`
- `IN PROGRESS`: Đang triển khai trong đợt hiện tại
- `PLANNED`: Chưa triển khai (ưu tiên theo thứ tự từng Track)
- `OWNER-GATE`: Cần chủ dự án duyệt layout trên `ChatNet-Mobile.figcraft` hoặc chốt quyết định phát hành

---

## Track A — Hệ sinh thái Sticker & Meme (Bước 1–8)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 1 | Sửa dấu tiếng Việt cho `cat-16-glare` (`gì đó?`) và `cat-18-beg` (`năn nỉ`) bằng Stitch | `docs/design/cat-memes/`, `frontend/public/stickers/cats/meme-vi/`, `mobile/assets/stickers/cats/meme-vi/` | PLANNED |
| 2 | Chuẩn hoá khử bóng xám mảnh mép die-cut cho `cat-03`, `cat-13`, `cat-26` | `docs/design/cat-memes/meme-webp/` | PLANNED |
| 3 | Bổ sung bộ sticker **Du lịch Việt Nam (`sovi-travel-vn`)** gồm 16 mẫu check-in/chốt kèo | Stitch + migration `106_sovi_travel_pack.sql` | PLANNED |
| 4 | Bổ sung bộ meme ảnh thật không nền **Capybara Chill** (24 mẫu `clean/` + `meme-vi/`) | Stitch + migration `107_capybara_pack.sql` | PLANNED |
| 5 | Bổ sung bộ meme ảnh thật không nền **Shiba / Cún Meme** (24 mẫu) | Stitch + migration `108_shiba_pack.sql` | PLANNED |
| 6 | Phiên bản caption tiếng Anh phổ thông (`meme-en`) cho bộ `real-cats` | `stickers.meme_en_url` + UI toggle | PLANNED |
| 7 | API quản lý gói sticker (`install/uninstall/order`) theo từng người dùng | `backend/cmd/chat/stickers.go` + migration mới | PLANNED |
| 8 | Chuyển asset các gói mở rộng sang tải lười (lazy CDN download + LRU cache trên Mobile) | `mobile/lib/features/chat/data/` | PLANNED |

## Track B — Sáng tạo Sticker & UX Chat (Bước 9–15)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 9 | **Meme Studio 1 chạm** trên Web (`CreateStickerPanel`): viền die-cut trắng `6 px`, nhãn comic (`???`, `!!??`, `hmm..`, `💢`, `COOL`) và chữ `Be Vietnam Pro` | `frontend/src/features/chat/components/CreateStickerPanel.tsx`, `memeStudio.ts` | DONE |
| 10 | **Xem trước sticker phóng to** trong `ChatStickerPicker` (nút xem lớn / giữ chuột / Shift+Click) kèm nút Thả tim & Gửi | `frontend/src/features/chat/components/ChatStickerPicker.tsx` | DONE |
| 11 | Hỗ trợ **nhấn giữ xem trước sticker** trên Flutter Mobile | `mobile/lib/presentation/chat_rich_media.dart`, `sticker_suggestion_bar.dart` | PLANNED |
| 12 | Đồng bộ danh sách `Recent` theo từng phòng chat (ưu tiên sticker hợp ngữ cảnh nhóm) | `ChatStickerPicker.tsx`, `sovi_stickers.dart` | PLANNED |
| 13 | Nút **Phản hồi nhanh bằng sticker** trong menu ngữ cảnh tin nhắn | `frontend/src/features/chat/`, `mobile/lib/chat_screen.dart` | PLANNED |
| 14 | Gom cụm 2–3 sticker gửi liên tiếp (combo) không khung bong bóng, giữ viền die-cut sắc nét | Chat message renderer Web & Mobile | PLANNED |
| 15 | Gợi ý nhanh từ kho sticker cá nhân (`PersonalStickerPanel`) ngay trên `StickerSuggestionBar` | `StickerSuggestionBar.tsx`, `personalStickerStorage.ts` | PLANNED |

## Track C — Trạng thái trống (Empty States) & Khôi phục lỗi với Sovi (Bước 16–22)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 16 | Thay hình SVG rời rạc ở **ConversationRailEmpty** bằng linh vật **Sovi** theo từng ngữ cảnh (`all`, `unread`, `groups`, `folder`, `search`) | `frontend/src/features/chat/components/ConversationRailEmpty.tsx` | DONE |
| 17 | Nâng cấp **`SocoEmptyState`** hỗ trợ linh vật Sovi mặc định và thêm **Sovi `meme-brain-lag`** ở trang `NotFoundPage` | `frontend/src/shared/ui/SocoUI.tsx`, `frontend/src/app/router/NotFoundPage.tsx` | DONE |
| 18 | Bổ sung tham số tuỳ chọn **`mascotAsset`** cho **`EmptyState`** trên Mobile (tương thích ngược 100%, fallback về `Icon`) | `mobile/lib/widgets.dart` | DONE |
| 19 | Gắn Sovi vào các màn trống chính trên Mobile: `contacts_screen`, `call_history_screen`, `feed_screen` | `mobile/lib/` | PLANNED |
| 20 | Trạng thái **Không có kết quả tìm kiếm** thống nhất dùng `meme-dramatic-zoom` | Web search / Feed / Discover | PLANNED |
| 21 | Trạng thái **Mất kết nối / Lỗi mạng** dùng `meme-brain-lag` + nút thử lại rõ ràng | Web & Mobile error boundaries | PLANNED |
| 22 | Trạng thái **Chưa có chuyến đi / Tem hộ chiếu** dùng `sovi-travel` | `mobile/lib/features/travel/`, Web travel | PLANNED |

## Track D — Onboarding & Khám phá Tính năng (Bước 23–28)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 23 | Đặc tả Onboarding 3 slide: Dịch AI 5 ngôn ngữ • Passport & Tem • Sticker/Meme biểu cảm | `docs/design/` (chờ duyệt FigCraft) | OWNER-GATE |
| 24 | Giao diện Onboarding 3 slide trên Web cho tài khoản mới | `frontend/src/features/auth/` | PLANNED |
| 25 | Giao diện Onboarding 3 slide trên Mobile sau khi chốt FigCraft | `mobile/lib/` | OWNER-GATE |
| 26 | Tooltip hướng dẫn lần đầu cho thanh gợi ý sticker (`StickerSuggestionBar`) | Web & Mobile chat | PLANNED |
| 27 | Tooltip hướng dẫn dịch tự động ngay trên bong bóng tin nhắn ngoại ngữ đầu tiên | Web & Mobile chat | PLANNED |
| 28 | Thẻ gợi ý hoàn thiện hồ sơ (ảnh đại diện, ngôn ngữ chính, thành phố) dùng Sovi | Profile Web & Mobile | PLANNED |

## Track E — Passport Du lịch & Tăng trưởng Lan truyền (Bước 29–35)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 29 | **Thẻ chia sẻ Passport dạng Story 9:16** (xuất ảnh PNG: số tỉnh/nước, tem mới, QR mời bạn) trên Web | `frontend/src/features/travel/` | PLANNED |
| 30 | Thẻ chia sẻ Passport dạng Story 9:16 trên Mobile (nút Share native) | `mobile/lib/features/travel/` | PLANNED |
| 31 | Hiệu ứng đóng tem hộ chiếu (micro-motion nhẹ, tôn trọng `reduced-motion`) | `mobile/lib/features/travel/`, Web | PLANNED |
| 32 | Bộ lọc tem hộ chiếu theo vùng miền / năm / quốc gia | Passport screen Web & Mobile | PLANNED |
| 33 | Huy hiệu cột mốc du lịch nhỏ gọn cạnh tên ở Profile & Feed (không làm rối Chat) | `mobile/assets/travel/badges/`, Web | PLANNED |
| 34 | Làm mới giao diện Trip Card chia sẻ trong nhóm chat (tương thích Dark Mode) | Web & Mobile chat cards | PLANNED |
| 35 | Mốc thời gian hành trình (Itinerary timeline) rõ cấp bậc thị giác | `mobile/lib/features/travel/presentation/travel_itinerary_screen.dart` | PLANNED |

## Track F — OLED Dark Mode, Độ tương phản & Typography (Bước 36–41)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 36 | Kiểm toán tương phản WCAG AA trên nền `#080D1A / #121B30` cho toàn bộ Chat & Sticker picker | Web & Mobile | PLANNED |
| 37 | Chuẩn hoá font fallback `Be Vietnam Pro` + Noto Sans SC/JP/KR cho text pha trộn 5 ngôn ngữ | `frontend/src/styles/`, `mobile/pubspec.yaml` | PLANNED |
| 38 | Kiểm tra viền die-cut của 78 sticker/meme trên cả Light (`#FFFFFF`) và OLED Dark (`#121B30`) | `docs/design/` sheet audit | PLANNED |
| 39 | Đồng bộ `focus-visible` ring theo token `--ring` trên tất cả nút điều khiển Web | `frontend/src/` | PLANNED |
| 40 | Bật `tabular-nums` cho toàn bộ số liệu, thời gian tin nhắn, chi phí chuyến đi | Web & Mobile | PLANNED |
| 41 | Tuỳ chọn mật độ hiển thị gọn/thoải mái (`Compact` / `Comfortable`) cho danh sách chat desktop | `frontend/src/features/chat/` | PLANNED |

## Track G — Chuyển động, Phản hồi & Khả năng tiếp cận (Bước 42–46)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 42 | Rà soát `prefers-reduced-motion` / `MediaQuery.disableAnimations` cho toàn bộ animation mới | Web & Mobile | PLANNED |
| 43 | Chuẩn hoá chuyển động mở/đóng sheet và picker (spring ngắn gọn, không giật khung) | Web & Mobile | PLANNED |
| 44 | Quét kích thước vùng chạm tối thiểu `44×44 px` (`min-h-control-touch` / `SocoTokens.touch`) | Web & Mobile | PLANNED |
| 45 | Rà soát `aria-label` / `Semantics` đầy đủ cho nút sticker, tem hộ chiếu và card du lịch | Web & Mobile | PLANNED |
| 46 | Hộp thoại phím tắt trên Web (`Ctrl+K`, `/`, `Esc` đóng picker) | `frontend/src/features/chat/` | PLANNED |

## Track H — Quản trị Tài sản & Chất lượng Phát hành (Bước 47–50)
| # | Hạng mục | Phạm vi / File chính | Trạng thái |
|---|---|---|---|
| 47 | Cổng kiểm soát ngân sách dung lượng ảnh (`assets` WebP budget check trong CI) | `scripts/` | PLANNED |
| 48 | Ma trận chụp ảnh kiểm thử trực quan tự động (Light/Dark × `vi`/`en`/`ja`) | Playwright + Flutter golden | PLANNED |
| 49 | Bảng đối chiếu đồng bộ thiết kế giữa `ChatNet-Mobile.figcraft` và bản dựng thực tế | `docs/design/DESIGN_SYNC_*.md` | OWNER-GATE |
| 50 | Bộ ảnh chụp màn hình phát hành cửa hàng (App Store / Google Play) cho 5 ngôn ngữ | `docs/design/store-screenshots/` | OWNER-GATE |

---

## Nhật ký các đợt triển khai trên `nguyentoanA`
- **Trước lộ trình này (đã push):**
  - `04b3fb5e`: Bộ 24 sticker/meme Sovi gốc + DB migration `103` + Web & Mobile.
  - `c38de065`: Mở rộng 48 sticker/meme Zalo/TikTok + DB migration `104` + `StickerSuggestionBar`.
  - `84d1b76f`: Bộ 30 meme mèo thực hiệu ứng Stitch (`real-cats`) + DB migration `105` (tổng 6 pack / 78 mục).
- **Đợt 1 (đã push lên `nguyentoanA`):** `0155f19b` — Bước **9**, **10**, **16**, **17**, **18** (Meme Studio 1 chạm, xem trước sticker phóng to, Empty States dùng linh vật Sovi).
- **Đợt 2 (Digital Passport Studio & Sticker Customizer):**
  - DB migration `106_passport_customization.sql` (`travel_passport_settings.appearance_json`) + API `PUT /api/feed/travel/me/appearance` & trả `appearance` cho cả khách xem trên `GET /api/feed/travel/passports/{username}`.
  - Thiết kế lại trang hộ chiếu (`TravelPassportBanner`, `PassportCover` 4 màu nhũ ép kim + khẩu hiệu, `IdentityPage` sạch & sắc nét hơn, lớp `PassportStickerLayer` dán sticker tuỳ chỉnh lên bìa & trang thông tin).
  - Studio chỉnh sửa 3 tab gọn nhẹ (`PassportDesignPicker` + `PassportStickerEditor`): Bìa/Chất liệu, Nhũ/Khẩu hiệu, **4 ô dán cố định CHỈ ở trang bên trong** (bìa trước giữ sạch hoàn toàn — không dán sticker; 2 ô `Trang thông tin`: `id-tr`, `id-br` và 2 ô `Trang số liệu`: `prov-br`, `ctry-br`; server tự snap vị trí và loại bỏ mọi slot bìa cũ).
  - Cập nhật thiết kế chính `docs/design/ChatNet-Mobile.figcraft` (Trang `20 — Cá nhân · Sổ hộ chiếu`, export `docs/design/passport-redesign-stitch.png`) theo bố cục Stitch luxury + chuẩn thao tác điện thoại (segmented tab `46px` / pill `38px`, nút lưu giữ vùng an toàn Home Indicator `≥34px`, tăng độ đọc chữ `NO. VN-0248` `11px` & khẩu hiệu `12px`, ô dán tối thiểu `44px`).
  - Model thuần Dart đồng bộ trên Mobile (`passport_appearance.dart`).
  - Còn **45/50 bước** theo Track A–H.
