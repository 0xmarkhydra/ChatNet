# Bộ Sticker & Meme Sovo — **Sovi**

Tài sản thiết kế gốc cho dự án **Sovo (ChatNet)**, làm trên nhánh `nguyentoanA` theo đầu việc **`AGENT-174`**.

## 1. Nhận diện nhân vật & Bảng màu
- **Linh vật:** **Sovi** — linh vật bong bóng chat / đám mây tròn mềm (`#F4F7FC`), có đuôi bong bóng nhỏ, **chỏm tóc chữ S** và **khăn sọc 4 màu** lấy cảm hứng trực tiếp từ logo `soco-mark.svg`.
- **Bảng màu thương hiệu:**
  - Sovo Blue: `#126DF7`
  - Royal Violet: `#8B5CF6`
  - Magenta Pink: `#EF4DBB`
  - Warm Amber: `#FF9F0E`
  - Heart Rose: `#EE416A`
  - Viền mực (Navy Outline): `#111B33`
  - Thân mây (Cloud Body): `#F4F7FC`

## 2. Nguồn sinh ảnh (Stitch)
- **Stitch Project:** `Sovo Sticker & Meme Pack - Sovi` (`4902223606423109869`, `DESIGN_V2`)
- **URL:** `https://stitch.google.com/projects/4902223606423109869`
- **Lưu ý prompt:** Prompt ngắn gọn dưới ~90 từ hoạt động ổn định và nhanh (26–46 giây/bảng). Các bảng 2–6 đều neo theo ảnh gốc `node_12834084728796151405` để giữ đồng nhất nhân vật, độ dày viền và màu khăn.

| Bảng gốc | Canvas node Stitch | Nội dung |
|---|---|---|
| `source/sheet-01-core.jpg` | `node_12834084728796151405` | 4 sticker cơ bản (chào, thương quá, cười xỉu, ổn áp) — ảnh neo phong cách |
| `source/sheet-02-moods.jpg` | `node_17543758834948670998` | 4 sticker phản ứng (sốc, khóc, buồn ngủ, dỗi) |
| `source/sheet-03-sovo-life.jpg` | `node_17255386049818086680` | 4 sticker chất riêng Sovo (cà phê phin, dịch AI, hộ chiếu du lịch, chúc mừng) |
| `source/sheet-04-social.jpg` | `node_3669463536932426088` | 4 sticker kết nối (đang gõ, vỗ tay, ngại quá, cạn ly trà sữa) |
| `source/sheet-05-memes-1.jpg` | `node_5514002489828513442` | 4 meme kinh điển biến tấu (vẫn ổn, não lag, nghi ngờ, giác ngộ) |
| `source/sheet-06-memes-2.jpg` | `node_6796143716799336003` | 4 meme đời sống & Việt vibe (đợi mòn mỏi, chốt đơn, hết cứu, kính ngầu) |

## 3. Cấu trúc thư mục
```text
docs/design/stickers-sovi/
  source/     6 bảng gốc 1024×1024 JPEG tải trực tiếp từ Stitch
  clean/      24 file 512×512 PNG nền trong suốt, không chữ (dùng chung vi, en, zh, ja, ko)
  meme-vi/    8 file 512×512 PNG meme có chữ tiếng Việt sắc nét
  sheet.png   Bảng tổng hợp kiểm duyệt (Light & OLED Dark #080D1A / #121B30)
  manifest.json Danh mục kèm nhãn 5 ngôn ngữ và ánh xạ nguồn Stitch
  NOTES.md    Ghi chú thiết kế này
```

## 4. Quy trình xử lý ảnh cục bộ
- Dùng **Node.js + Chromium Canvas (Playwright)** để giữ chất lượng chống răng cưa và render phông chữ tiếng Việt chuẩn.
- Tự động tìm rãnh trắng sạch nhất quanh trục giữa `512` của từng bảng `1024×1024` để không cắt phạm chi tiết.
- **Flood-fill tách nền từ viền ngoài** (thay vì xóa toàn bộ pixel trắng), nhờ đó **thân mây trắng `#F4F7FC` của Sovi giữ đặc 100%**, không bị thủng trong suốt.
- Làm sạch đường viền xám mờ ngoài cùng của sticker để tạo **viền die-cut trắng mịn**, hiển thị nổi bật trên cả nền sáng (`#F4F6FC`) và OLED Dark (`#080D1A` / `#121B30`).
- **Chữ tiếng Việt cho `meme-vi/`:** `Be Vietnam Pro Bold` (SIL OFL 1.1, cùng phông chữ chính của ứng dụng Sovo, tối ưu riêng cho dấu tiếng Việt), chữ trắng `#FFFFFF`, viền `#111B33` bo tròn, đổ bóng nhẹ, giới hạn bề ngang `420 px` trong khung `512×512`. Nhãn trên `sheet.png` dùng `Be Vietnam Pro`.

## 5. Ghi chú kiểm tra chất lượng (QA)
- Đã kiểm tra trực quan `sheet.png` (bao gồm dải đối chiếu OLED Dark Mode): tất cả 24 ảnh gốc sắc nét, đồng nhất nhân vật, không mất thân trắng, không có viền xám thừa.
- Chi tiết chữ nhỏ nằm sẵn trong nét vẽ Stitch (chấp nhận được cho đa ngôn ngữ):
  - `sovi-travel`: bìa hộ chiếu có chữ tiếng Anh quốc tế `PASSPORT`.
  - `sovi-sleepy` & `meme-no-more-work`: có ký hiệu truyện tranh `ZZZ` / `Z z`.
- Chưa tích hợp vào code Web/Flutter (chờ chủ dự án duyệt bộ ảnh này trước).
- Project Stitch trùng lúc thử API ban đầu (`projects/5826629284044815542`) hiện đang trống — chưa xóa để chờ chủ dự án xác nhận.

## 6. Mở rộng v2 — 48 sticker (5 bộ Zalo & TikTok) & Gợi ý sticker
- **Tổng số:** **48 sticker & meme** trong **5 bộ chính thức** (`sovi` 24, `sovi-work` 8, `sovi-slang` 8, `sovi-love` 4, `sovi-daily` 4), **64 file WebP `384×384` ≈ 1.25 MB**.
- **6 bảng Stitch mới** (project `4902223606423109869`, neo `node_12834084728796151405`):
  - `source/sheet-07-work-1.jpg` (`node_14587765752749423783`)
  - `source/sheet-08-work-2.jpg` (`node_13725192362963987619`)
  - `source/sheet-09-slang-1.jpg` (`node_7534740573011683275`)
  - `source/sheet-10-slang-2.jpg` (`node_2159613604524146063`)
  - `source/sheet-11-love.jpg` (`node_8647168359372248941`)
  - `source/sheet-12-daily.jpg` (`node_1947439321548188489`)
- **8 bản chữ Việt (`meme-vi/`) mới** dùng `Be Vietnam Pro Bold` chữ navy đậm `#111B33` trên viền trắng die-cut sắc nét (`work-yes-boss`, `work-deadline`, `work-clock-out`, `work-payday`, `slang-alo`, `slang-slay`, `slang-sip-tea`, `slang-ten-points`).
- **Ảnh xem thử mới:** `sheet-v2.png` (24 sticker mới) và `suggestion-ui-preview.png` (thanh gợi ý sticker `StickerSuggestionBar` & thanh chọn bộ kiểu Zalo trên Light & OLED Dark Mode).
- **DB & API:** Migration `104_sticker_packs_and_suggest.sql` (cột `suggest_phrases`, seed 4 bộ mới + 24 sticker) + `GET /api/stickers/suggest?q=...`.
