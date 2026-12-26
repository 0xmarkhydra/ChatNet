# Bộ 30 Meme Mèo Thực — Không Nền, Không Chữ

Tài sản thiết kế gốc cho dự án **Sovo (ChatNet)** trên nhánh `nguyentoanA`, theo đầu việc **`AGENT-177`**.

## 1. Mô tả bộ ảnh
- **Số lượng:** **30 ảnh** mèo thật (tuyển từ 32 ảnh trong 8 bảng 2×2 sinh bởi **Stitch**).
- **Phong cách:** Ảnh chụp chân dung mèo thật (nhiều giống mèo: mướp vàng, mướp nâu, Anh lông ngắn xám, tam thể, nhị thể tuxedo, Xiêm, tai cụp Scottish Fold, đồi mồi, mèo đen), **chỉ giữ chủ thể mèo, nền trong suốt, không chữ cứng, tập trung biểu cảm khuôn mặt**.
- **2 ảnh dự phòng không đưa vào bộ 30:**
  - `sheet-08` ô trên-trái (mèo vàng nằm nghiêng): bị cắt mép trái và có bóng sàn.
  - `sheet-08` ô dưới-phải (mèo Xiêm): biểu cảm trung tính, ít tính meme hơn 30 mẫu còn lại.

## 2. Nguồn Stitch
- **Stitch Project:** `Sovo Sticker & Meme Pack - Sovi` (`4902223606423109869`, `DESIGN_V2`)
- **URL:** `https://stitch.google.com/projects/4902223606423109869`
- **Lưu ý:** Dùng lại conversation đang hoạt động trên project `4902223606423109869` (project tạo mới tinh `15505893546487019534` chưa có conversation nên trả lỗi quyền `PERMISSION_DENIED` khi gọi sinh ảnh đầu tiên qua MCP).

| Bảng gốc | Canvas node Stitch | Các mẫu chọn |
|---|---|---|
| `source/sheet-01.jpg` | `node_9067587913118232629` | `cat-01` .. `cat-04` |
| `source/sheet-02.jpg` | `node_15048322813415433047` | `cat-05` .. `cat-08` |
| `source/sheet-03.jpg` | `node_16561003612135959008` | `cat-09` .. `cat-12` |
| `source/sheet-04.jpg` | `node_13048798333796196844` | `cat-13` .. `cat-16` |
| `source/sheet-05.jpg` | `node_4045122974350060377` | `cat-17` .. `cat-20` |
| `source/sheet-06.jpg` | `node_15255366700253751972` | `cat-21` .. `cat-24` |
| `source/sheet-07.jpg` | `node_17449231802609109964` | `cat-25` .. `cat-28` |
| `source/sheet-08.jpg` | `node_8631255773058368323` | `cat-29`, `cat-30` |

## 3. Cấu trúc thư mục
```text
docs/design/cat-memes/
  source/       8 bảng gốc 1024×1024 JPEG mèo sạch tải từ Stitch
  source-fx/    8 bảng 1024×1024 JPEG hiệu ứng meme do Stitch thiết kế trực tiếp
  clean/        30 file 512×512 PNG nền trong suốt, không chữ
  webp/         30 file 384×384 WebP tối ưu dung lượng (610.1 KB)
  meme/         30 file 512×512 PNG bản hiệu ứng Stitch, viền die-cut trắng
  meme-webp/    30 file 384×384 WebP bản hiệu ứng Stitch (764.9 KB)
  sheet.png     Bảng tổng hợp 30 ảnh mèo sạch + dải OLED Dark Mode
  sheet-effects.png Bảng tổng hợp 30 ảnh hiệu ứng Stitch + dải OLED Dark Mode
  manifest.json Danh mục kèm nhãn 5 ngôn ngữ (vi, en, zh, ja, ko)
  NOTES.md      Ghi chú thiết kế này
```

## 4. Xử lý tách nền
- Cắt từng bảng `1024×1024` theo rãnh trắng sạch nhất quanh trục giữa.
- **Flood-fill từ 4 viền ngoài** với ngưỡng trắng studio chặt (`lum >= 242`, `sat <= 14`) để **giữ đặc vùng lông trắng** (ngực mèo tuxedo, cổ tam thể, cằm mèo vàng) trong khi nền `#FFFFFF` thành trong suốt hoàn toàn.
- Khử viền sáng JPEG quanh lông (3 lượt soft alpha ramp trên biên tiếp giáp vùng trong suốt) để hạn chế viền trắng khi đặt trên nền tối OLED `#080D1A / #121B30`.
- Căn đáy gọn gàng trong khung `512×512` (lề `16 px`), xuất song song `384×384` WebP (chất lượng `0.86`).

## 5. Phiên bản hiệu ứng phong cách `Mèo Méo Meo` (`meme/` & `meme-webp/`)
- Bản overlay SVG vẽ bằng code trước đó đã bị thay thế hoàn toàn bằng **8 bảng do Stitch thiết kế/chỉnh sửa hiệu ứng trực tiếp** trên từng ảnh mèo thật (`source-fx/fx-sheet-01.jpg`..`08.jpg`).

| Bảng hiệu ứng | Canvas node Stitch | Các mẫu chọn |
|---|---|---|
| `source-fx/fx-sheet-01.jpg` | `node_5276245133151886242` | `cat-01` .. `cat-04` |
| `source-fx/fx-sheet-02.jpg` | `node_15775306791775502999` | `cat-05` .. `cat-08` |
| `source-fx/fx-sheet-03.jpg` | `node_5629458218720339494` | `cat-09` .. `cat-12` |
| `source-fx/fx-sheet-04.jpg` | `node_17151678324035209666` | `cat-13` .. `cat-16` |
| `source-fx/fx-sheet-05.jpg` | `node_16175144276729130356` | `cat-17` .. `cat-20` |
| `source-fx/fx-sheet-06.jpg` | `node_8412802320093780096` | `cat-21` .. `cat-24` |
| `source-fx/fx-sheet-07.jpg` | `node_9060604221552409024` | `cat-25` .. `cat-28` |
| `source-fx/fx-sheet-08.jpg` | `node_14799252492787001414` | `cat-29`, `cat-30` |

- **Xử lý tách nền bản hiệu ứng:**
  - Cắt theo rãnh trắng giữa bảng 2×2; riêng hàng dưới của `fx-sheet-01.jpg` tách tại `x = 562` để giữ nguyên bóng thoại `hmm..` của `cat-03-side-eye` và không lẹm sang `cat-04-blank`.
  - Flood-fill nền trắng từ 4 biên, khử viền xám nhẹ ngoài bóng đổ, lọc nhiễu đốm rời (`removeTinySpecks`, ngưỡng `180 px`).
  - Bổ sung viền **die-cut trắng `6 px`** bao quanh silhouette trước khi xuất để các chữ tối (`TỨC Á!`, `hí hí`, `gì đó?`) nổi rõ trên nền tối OLED `#080D1A / #121B30`.
- **Hiệu ứng nổi bật:** `cat-01` (`? ? ?`), `cat-02` (`!! ??` + sét), `cat-03` (`hmm..`), `cat-04` (não đứt + icon loading), `cat-05` (kính râm + `COOL`), `cat-06` (`ha ha` + nước mắt), `cat-07` (hoa + má hồng + `hí hí`), `cat-08` (ria mép + `sus..`), `cat-09` (rưng rưng + tay chỉ nhau), `cat-10` (mây mưa + `dỗi!`), `cat-11` (`!!!` + mồ hôi), `cat-12` (`0%`), `cat-13` (mày quạu + `💢` + `TỨC Á!`), `cat-14` (`AAAAA!`), `cat-15` (`HI!`), `cat-16` (`💢` + `gı đo?`), `cat-17` (hào quang), `cat-18` (`năn nỉ ỉ`), `cat-19` (tim + chắp tay), `cat-20` (`! hóng`), `cat-21` (`Zzz`), `cat-22` (trăng + `ZZ`), `cat-23` (bánh mì bốc khói), `cat-24` (đồng hồ + `5%`), `cat-25` (`MEOMEO!`), `cat-26` (`duỗi...`), `cat-27` (tâm ngắm + `soi...`), `cat-28` (`! HẢ?!`), `cat-29` (hoa hồng + tim), `cat-30` (`? ? ?`).
- **Đầu ra:** `meme/` (30 PNG `512×512`), `meme-webp/` (30 WebP `384×384`, **764.9 KB**), `sheet-effects.png` (kèm dải đối chiếu OLED Dark Mode).
- **Lỗi nhỏ cần lưu ý (từ Stitch):**
  - `cat-16-glare`: chữ bị mất dấu thành `gı đo?` (thiếu dấu huyền `ì` và dấu sắc `ó`).
  - `cat-18-beg`: bị dư 1 chữ `ỉ` ở bên phải (`năn nỉ ỉ`).
  - Một vài mẫu còn vệt bóng xám rất mảnh từ viền die-cut gốc của Stitch (`cat-03-side-eye` cạnh tai phải, `cat-13-grumpy` mép đáy, `cat-26-stretch`).
- Vẫn giữ nguyên toàn bộ ảnh mèo sạch không chữ tại `clean/` và `webp/`.

## 6. Trạng thái
- Đã kiểm tra trực quan `sheet-effects.png` và các ảnh phóng to (`cat-03-side-eye`, `cat-04-blank`, `cat-13-grumpy`, `cat-16-glare`, `cat-18-beg`, `cat-26-stretch`).
- Đã tích hợp vào **DB** (`backend/internal/database/migrations/105_cat_meme_pack.sql`, pack `real-cats`, 30 mẫu `clean` + `meme-vi`), **Web** (`frontend/public/stickers/cats/`, `soviStickers.ts`) và **Mobile** (`mobile/assets/stickers/cats/`, `sovi_stickers.dart`, `pubspec.yaml`).
- Lưu ý: `image_url` dùng bản mèo sạch không chữ (`clean/`), `meme_vi_url` dùng bản hiệu ứng Stitch (`meme-vi/`), `cover_url` dùng `meme-vi/cat-01-curious.webp`.
