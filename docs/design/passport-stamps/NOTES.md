# Ghi chú thiết kế — Bộ 34 con dấu Sovo Passport (1:1 Vector từ Stitch)

## Tổng quan quy trình

- **Nguồn tạo hình**: Bộ ảnh mẫu sắc nét sinh bằng **Stitch** (`1024 × 1024`, 2×2 mỗi bảng, nền trắng `#FFFFFF`):
  - Bước 1 (4 mẫu): dự án `17008816343683098362`, màn hình `32d8ec43e3084b41b23fe526b1cbbbe0`
  - Bước 2 (30 mẫu, 8 bảng): dự án `5486207855203919389` (`6645a9ce...`, `4f07177d...`, `3dd4bd52...`, `f0c4d4df...`, `e2295edb...`, `fdfee4c4...`, `6bf8839a...`, `b06f755d...`)
- **Quy tắc chủ dự án đã duyệt**:
  - Chỉ sử dụng **6 hình khung cơ bản**: `circle` (6), `square` (9), `hexagon` (6), `pentagon` (5), `octagon` (6), `rectangle` (2) = **34**.
  - **Không có khung vuông trắng / ô trống ngày tháng ở giữa** (`dateSlot: null` trong `manifest.json`).
  - **Không ghi mã chữ/mã số** bên trong con dấu.
  - Sáng tạo lại từ các biểu tượng tỉnh thành Việt Nam (tham khảo danh sách biểu trưng trên [Wikipedia tiếng Việt](https://vi.wikipedia.org/wiki/Danh_s%C3%A1ch_bi%E1%BB%83u_tr%C6%B0ng_t%E1%BB%89nh_th%C3%A0nh_v%C3%A0_l%C3%A3nh_th%E1%BB%95_Vi%E1%BB%87t_Nam) và địa danh của 34 tỉnh thành sau sắp xếp năm 2025).
- **Vector hóa**: Khử sạch nền trắng, phóng chuẩn `960 px`, trace **1:1** trong **VectorCraft** bằng `imageTrace.makeAndExpand` (`mode: "blackAndWhite"`, `ignoreWhite: true`, `snapCurvesToLines: true`), căn giữa trong `viewBox="0 0 240 240"`, lỗ thủng thật, nền trong suốt, xuất màu mực `currentColor`, tối ưu dung lượng mỗi SVG dưới `40 KB`.

## Lưu ý kỹ thuật

- Mỗi SVG có ba nhóm: `frame` (khung), `art` (hình và hoa văn), `name` (tên tỉnh). File `.vectorcraft` có ba layer cùng tên.
- Khung được dựng lại bằng hình học chuẩn, không còn răng cưa. Nét trong hình được làm mượt.
- Tên tỉnh dùng một phông cho cả bộ: **Montserrat ExtraBold** (bản Việt hoá #9Slide03, giấy phép SIL Open Font License 1.1), đã chuyển thành path.
- Mọi SVG dùng `currentColor`, nền trong suốt, dưới `40 KB`. File gốc dùng màu đen `#000000`.

## Các chi tiết đã sửa sau bản trace

| Mã | Tỉnh thành | Đã sửa |
|---|---|---|
| 01 | Hà Nội | Tầng dưới Khuê Văn Các là bốn trụ gạch để trống, bỏ cửa vòm |
| 11 | Điện Biên | Vẽ lại hoa ban: cánh thuôn, tách rời, nhị dài |
| 31 | Hải Phòng | Vẽ lại hoa phượng: cánh có cuống hẹp, một cánh khác màu, nhị dài |
| 33 | Hưng Yên | Gác chuông chùa Keo đủ ba tầng mái |
| 38 | Thanh Hóa | Thành nhà Hồ là cổng đá ba vòm, bỏ lầu phía trên, thêm núi phía sau |
| 42 | Hà Tĩnh | Bỏ mảng trắng giống tuyết trên đỉnh Hồng Lĩnh |
| 44 | Quảng Trị | Cầu Hiền Lương là cầu dầm phẳng trên trụ mảnh, bỏ vòm đá |
| 46 | Huế | Thêm hai lầu phụ hai bên cho Lầu Ngũ Phụng |
| 66 | Đắk Lắk | Vẽ lại hoa cà phê: cánh hẹp, nhọn |
| 79 | Hồ Chí Minh | Bỏ dòng chữ quá nhỏ trên chợ Bến Thành |
| 80 | Tây Ninh | Núi Bà Đen đỉnh tròn, không có tuyết |

Các chi tiết trên sửa theo hiểu biết chung, chưa đối chiếu với ảnh tư liệu.

## Danh sách đầy đủ 34 con dấu

| Mã | Tỉnh thành | Mã chữ | Hình khung | File SVG | Dung lượng | Biểu tượng chính |
|---|---|---|---|---|---:|---|
| 01 | Hà Nội | `HAN` | `circle` | `svg/01-ha-noi.svg` | 29.9 KB | Khuê Văn Các (Văn Miếu – Quốc Tử Giám) |
| 04 | Cao Bằng | `CBG` | `square` | `svg/04-cao-bang.svg` | 36.2 KB | Thác Bản Giốc và núi đá vôi biên giới |
| 08 | Tuyên Quang | `TQG` | `pentagon` | `svg/08-tuyen-quang.svg` | 36.4 KB | Cột cờ Lũng Cú, đỉnh núi đá Mã Pí Lèng và hoa tam giác mạch |
| 11 | Điện Biên | `DIN` | `hexagon` | `svg/11-dien-bien.svg` | 26.5 KB | Hoa ban Tây Bắc, đèo Pha Đin và thung lũng Mường Thanh |
| 12 | Lai Châu | `LCH` | `pentagon` | `svg/12-lai-chau.svg` | 29.0 KB | Đỉnh Pu Ta Leng, đèo Ô Quy Hồ và chè cổ thụ |
| 14 | Sơn La | `SLA` | `hexagon` | `svg/14-son-la.svg` | 34.2 KB | Đồi chè Mộc Châu và hoa mận trắng |
| 15 | Lào Cai | `SAP` | `hexagon` | `svg/15-lao-cai.svg` | 27.0 KB | Đỉnh Fansipan và ruộng bậc thang Mù Cang Chải |
| 19 | Thái Nguyên | `TNG` | `pentagon` | `svg/19-thai-nguyen.svg` | 23.4 KB | Búp chè Tân Cương, hồ Ba Bể và thuyền độc mộc |
| 20 | Lạng Sơn | `LSN` | `hexagon` | `svg/20-lang-son.svg` | 36.8 KB | Hoa hồi tám cánh, đỉnh Mẫu Sơn, hoa đào và ải Chi Lăng / thành nhà Mạc |
| 22 | Quảng Ninh | `VDO` | `rectangle` | `svg/22-quang-ninh.svg` | 35.2 KB | Vịnh Hạ Long, hòn Trống Mái và thuyền buồm cánh dơi |
| 24 | Bắc Ninh | `BNH` | `circle` | `svg/24-bac-ninh.svg` | 26.9 KB | Nón quai thao, thuyền quan họ và hoa sen |
| 25 | Phú Thọ | `PTH` | `square` | `svg/25-phu-tho.svg` | 36.5 KB | Cổng Đền Hùng, trống đồng Đông Sơn và lá cọ |
| 31 | Hải Phòng | `HPH` | `circle` | `svg/31-hai-phong.svg` | 28.0 KB | Hoa phượng đỏ và đảo đá vôi Cát Bà |
| 33 | Hưng Yên | `HYN` | `square` | `svg/33-hung-yen.svg` | 36.5 KB | Gác chuông chùa Keo ba tầng mái và chùm nhãn lồng |
| 37 | Ninh Bình | `NBH` | `octagon` | `svg/37-ninh-binh.svg` | 34.1 KB | Vòm hang Tràng An, thuyền nan và tháp Phổ Minh |
| 38 | Thanh Hóa | `THD` | `octagon` | `svg/38-thanh-hoa.svg` | 18.1 KB | Cổng đá ba vòm Thành nhà Hồ |
| 40 | Nghệ An | `VII` | `circle` | `svg/40-nghe-an.svg` | 34.9 KB | Hoa sen Làng Sen, đồi chè và lũy tre |
| 42 | Hà Tĩnh | `HTH` | `square` | `svg/42-ha-tinh.svg` | 31.7 KB | Dãy núi Hồng Lĩnh, sông Lam và bưởi Phúc Trạch |
| 44 | Quảng Trị | `QTI` | `square` | `svg/44-quang-tri.svg` | 35.1 KB | Vòm hang Phong Nha – Sơn Đoòng, thạch nhũ và cầu Hiền Lương |
| 46 | Huế | `HUI` | `rectangle` | `svg/46-hue.svg` | 36.5 KB | Ngọ Môn – Lầu Ngũ Phụng và sông Hương |
| 48 | Đà Nẵng | `DAD` | `octagon` | `svg/48-da-nang.svg` | 33.2 KB | Cầu Rồng, đèn lồng và Chùa Cầu Hội An |
| 51 | Quảng Ngãi | `VCL` | `square` | `svg/51-quang-ngai.svg` | 36.0 KB | Mái nhà rông Kon Tum, vách đá Lý Sơn và tỏi Lý Sơn |
| 52 | Gia Lai | `PXU` | `circle` | `svg/52-gia-lai.svg` | 20.7 KB | Cồng chiêng Tây Nguyên, Biển Hồ và tháp Chăm Bình Định |
| 56 | Khánh Hòa | `CXR` | `pentagon` | `svg/56-khanh-hoa.svg` | 36.5 KB | Tháp Chăm Ponagar / Po Klong Garai, chùm nho và chim yến |
| 66 | Đắk Lắk | `BMV` | `hexagon` | `svg/66-dak-lak.svg` | 34.0 KB | Voi Tây Nguyên, hoa và hạt cà phê, Gành Đá Đĩa Phú Yên |
| 68 | Lâm Đồng | `DLI` | `octagon` | `svg/68-lam-dong.svg` | 32.2 KB | Ga Đà Lạt, rừng thông, đồi cát Mũi Né và thuyền thúng |
| 75 | Đồng Nai | `DNI` | `square` | `svg/75-dong-nai.svg` | 32.5 KB | Rừng Cát Tiên, hồ Trị An, Văn miếu Trấn Biên và đàn đá |
| 79 | Hồ Chí Minh | `SGN` | `square` | `svg/79-ho-chi-minh.svg` | 36.3 KB | Chợ Bến Thành và hải đăng Vũng Tàu |
| 80 | Tây Ninh | `TNH` | `pentagon` | `svg/80-tay-ninh.svg` | 36.5 KB | Núi Bà Đen, Tòa Thánh Tây Ninh và hoa sen |
| 82 | Đồng Tháp | `DTH` | `circle` | `svg/82-dong-thap.svg` | 30.3 KB | Sếu đầu đỏ, sen Tháp Mười và xuồng chợ nổi |
| 86 | Vĩnh Long | `VLG` | `octagon` | `svg/86-vinh-long.svg` | 29.8 KB | Rặng dừa Bến Tre, lò gạch gốm Mang Thít và mái chùa Khmer Trà Vinh |
| 91 | An Giang | `AGI` | `hexagon` | `svg/91-an-giang.svg` | 27.3 KB | Cây thốt nốt, đồi Bảy Núi và rừng tràm Trà Sư |
| 92 | Cần Thơ | `VCA` | `octagon` | `svg/92-can-tho.svg` | 21.2 KB | Ghe ngo Sóc Trăng và chợ nổi Cái Răng (mắt ghe, cây bẹo treo khóm và bầu) |
| 96 | Cà Mau | `CAH` | `square` | `svg/96-ca-mau.svg` | 22.2 KB | Mốc mũi Cà Mau hình cánh buồm, rừng đước, điện gió và đàn kìm |
