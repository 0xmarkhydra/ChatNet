# Prompt: thiết kế 34 con dấu hộ chiếu tỉnh thành

## Vai trò và mục tiêu

Bạn là nhà thiết kế con dấu và tem bưu chính, hiểu văn hoá các vùng Việt Nam. Hãy thiết kế 34 con dấu (stamp) cho cuốn Sovo Passport, mỗi tỉnh thành một con dấu độc bản.

Người dùng check-in ở một tỉnh thì con dấu của tỉnh đó được đóng vào trang hộ chiếu. Con dấu phải khiến người ta muốn sưu tầm đủ bộ. Che tên tỉnh đi, người Việt vẫn đoán được phần lớn các tỉnh.

Bạn được tự do sáng tạo về hình dáng, bố cục, hoa văn và biểu tượng. Phần "Gợi ý" chỉ là điểm khởi đầu: có ý hay hơn và đúng văn hoá hơn thì dùng ý của bạn.

## Công cụ và nơi lưu

- Vẽ bằng MCP server `vectorcraft`. Mở đầu bằng `inspect_document` để chắc đang đúng tài liệu. Không vẽ đè lên tài liệu đang mở của việc khác: tạo tài liệu mới.
- Các công cụ hay dùng: `draw_path`, `draw_shape`, `pathfinder`, `transform`, `add_text`, `run_command`, `screenshot`, `save_file`, `export`. Tìm lệnh khác bằng `list_commands`.
- Mọi file nằm trong thư mục này, không ghi ra chỗ khác:

```
D:/06-work/ChatNet/.worktrees/passport-book/docs/design/passport-stamps/
  source/<mã>-<slug>.vectorcraft   file gốc, còn sửa được
  svg/<mã>-<slug>.svg              bản dùng trong app
  manifest.json                    dữ liệu từng con dấu
  sheet.png                        bảng tổng hợp cả bộ
  NOTES.md                         ý nghĩa hoạ tiết và nguồn tra cứu
```

- `<mã>` là mã trong bảng bên dưới, `<slug>` là tên không dấu. Ví dụ `01-ha-noi.svg`.
- Không sửa code, không sửa file `.figcraft`, không chạy lệnh git, không commit.

## Hình dáng

Đường viền ngoài cũng là một phần câu chuyện, không chỉ là khung.

- Khoảng một nửa bộ dùng **hình đặc biệt** mang dáng của biểu tượng: cột cờ, đỉnh Fansipan, mái chùa, cánh buồm, tháp Chăm, nhà rông, búp sen, lá, thuyền...
- Phần còn lại dùng **hình cơ bản**, có biến tấu: tròn, vuông, chữ nhật, lục giác, bát giác, bầu dục, tam giác, hình thoi, khiên, viền răng cưa kiểu tem.
- Không có hai tỉnh nào trùng cả hình viền lẫn bố cục.
- Đa dạng phải thấy ngay khi xếp sáu con dấu cạnh nhau trên một trang.
- Hình đặc biệt vẫn phải gọn: thu về 96 px vẫn nhận ra dáng.

## Hoa văn và hoạ tiết

- Mỗi con dấu có một **biểu tượng chính** rõ ràng và một hoặc hai **lớp hoa văn phụ** trong viền hoặc nền.
- Hoa văn phụ lấy từ đúng vùng đó: thổ cẩm của dân tộc sống tại địa phương, hoa văn trống đồng, gốm, chạm khắc đình chùa, gạch Chăm, hoa văn Khmer, sóng nước, ruộng bậc thang, chiếu cói, lưới chài.
- Không dùng lẫn hoa văn của vùng khác cho đẹp. Không dùng một hoa văn chung cho cả bộ.
- Vẽ cách điệu bằng mảng và nét, theo lối khắc gỗ hoặc dấu cao su. Không vẽ lại từ ảnh chụp, không sao chép logo, tem hay huy hiệu có sẵn.
- Sáng tối tạo bằng nét gạch, chấm và mảng đặc rỗng.

## Một bộ, không phải 34 thứ rời rạc

Giữ giống nhau trên cả bộ:

- Cỡ nét chính, cỡ nét phụ và độ dày viền.
- Một phông chữ cho tên tỉnh, một phông cho mã. Phông phải có đủ dấu tiếng Việt và giấy phép cho dùng thương mại. Ghi tên phông và giấy phép vào `NOTES.md`.
- Mật độ mực: nheo mắt nhìn, không con nào đậm hoặc nhạt hẳn so với các con khác.

## Yêu cầu kỹ thuật (bắt buộc)

SVG dùng cho cả web (React) và mobile (`flutter_svg`), nên phải đơn giản và sạch.

1. `viewBox="0 0 240 240"`, nền trong suốt, hình nằm giữa, chừa lề tối thiểu 6 đơn vị.
2. **Một màu mực duy nhất.** App tự tô màu, nên trong SVG cuối mọi `fill` và `stroke` là `currentColor` hoặc `none`. Khi vẽ dùng `#000000`, xuất xong thì đổi `#000000` thành `currentColor`.
3. Chỗ trống phải là lỗ thủng thật (dùng `pathfinder` hoặc `fill-rule="evenodd"`). Không phủ mảng trắng, vì trang hộ chiếu có nhiều màu.
4. Không dùng: gradient, filter, mask, pattern, ảnh nhúng, `<style>`, `<text>`, `<foreignObject>`, đổ bóng, độ trong suốt. Hoa văn lặp thì vẽ ra thành path.
5. Chữ chuyển thành outline. Dấu tiếng Việt phải đúng và không dính nét.
6. Nét mảnh nhất 2.5 đơn vị, khe hở nhỏ nhất 2.5 đơn vị. Con dấu hiện ở khoảng 96 đến 180 px, chi tiết nhỏ hơn sẽ bết mực.
7. Chữ tên tỉnh cao tối thiểu 20 đơn vị. Tên dài được xuống hai dòng hoặc chạy theo cung tròn.
8. Mỗi file dưới 40 KB. Gộp path, bỏ điểm neo thừa, toạ độ tối đa hai chữ số thập phân.
9. Chia nhóm có `id` để sau này dùng lại từng phần: `frame` (viền), `motif` (biểu tượng chính), `pattern` (hoa văn), `name` (tên tỉnh), `code` (mã). Nếu bản xuất mất `id` thì bọc lại bằng `<g id="...">`.
10. Không làm giả vết mực loang, vết xước hay góc nghiêng. App sẽ tự thêm.

### Ô ngày tháng

Ngày check-in do app điền, nên không vẽ ngày vào SVG. Mỗi con dấu phải chừa một ô trống thật sự cho ngày:

- Tối thiểu 128 × 26 đơn vị, không có nét nào đi qua.
- Ô phải thuộc về bố cục: một dải băng, một ô kẻ, chân cột cờ, mặt nước. Không để như chỗ trống bị quên.
- Ô có thể xoay tối đa 15 độ. Không uốn cong.

### manifest.json

```json
{
  "viewBox": [240, 240],
  "stamps": [
    {
      "id": "01",
      "name": "Hà Nội",
      "code": "HAN",
      "file": "svg/01-ha-noi.svg",
      "shape": "flag-tower",
      "motif": "Cột cờ Hà Nội",
      "pattern": "...",
      "dateSlot": { "x": 56, "y": 190, "width": 128, "height": 26, "rotate": 0 }
    }
  ]
}
```

`rotate` tính bằng độ, quanh tâm ô, chiều dương là chiều kim đồng hồ.

## Đúng văn hoá

- Đây là 34 tỉnh thành sau sắp xếp năm 2025. Nhiều tỉnh gồm cả tỉnh cũ, nên chọn biểu tượng từ toàn bộ địa bàn mới. Cột "Gồm cả" trong bảng ghi tỉnh cũ được nhập vào.
- Tra cứu trước khi vẽ. Mỗi biểu tượng và hoa văn phải kiểm tra được là có ở tỉnh đó. Ghi nguồn vào `NOTES.md`. Không chắc thì đổi hoạ tiết khác, không đoán.
- Vẽ đúng cấu trúc thật: số tầng tháp, dáng mái, số nhịp cầu, kiểu buồm.
- Không vẽ bản đồ, ranh giới hay đường biên.
- Không vẽ chân dung người thật. Không dùng quốc huy, huy hiệu cơ quan nhà nước hoặc logo doanh nghiệp.
- Hoạ tiết tôn giáo, lễ hội và dân tộc thiểu số phải trang trọng, không hài hoá.

## Danh sách và gợi ý

| Mã | Tỉnh thành | Mã chữ | Gồm cả | Gợi ý biểu tượng | Gợi ý hoa văn, hình viền |
|---|---|---|---|---|---|
| 01 | Hà Nội | HAN | | Cột cờ Hà Nội, Khuê Văn Các, Tháp Rùa | Viền dáng cột cờ; mây rồng thời Lý |
| 04 | Cao Bằng | CBG | | Thác Bản Giốc, hang Pác Bó | Thổ cẩm Tày, Nùng; nước đổ nhiều tầng |
| 08 | Tuyên Quang | TQG | Hà Giang | Cột cờ Lũng Cú, Mã Pí Lèng, hoa tam giác mạch, cây đa Tân Trào | Hoa văn Mông, Lô Lô; viền tam giác núi đá |
| 11 | Điện Biên | DIN | | Hoa ban, đèo Pha Đin, cánh đồng Mường Thanh | Hoa văn khăn piêu Thái |
| 12 | Lai Châu | LCH | | Đèo Ô Quy Hồ, đỉnh Pu Ta Leng, chè cổ thụ | Hoa văn Dao, Hà Nhì, Lự |
| 14 | Sơn La | SLA | | Đồi chè Mộc Châu, hoa mận, vòng xoè | Hoa văn Thái đen; luống chè cong |
| 15 | Lào Cai | SAP | Yên Bái | Đỉnh Fansipan, ruộng bậc thang Mù Cang Chải | Viền dáng đỉnh núi; hoa văn Mông, Dao đỏ |
| 19 | Thái Nguyên | TNG | Bắc Kạn | Búp chè Tân Cương, hồ Ba Bể, thuyền độc mộc | Viền búp chè; hoa văn Tày |
| 20 | Lạng Sơn | LSN | | Đỉnh Mẫu Sơn, hoa đào, ải Chi Lăng, thành nhà Mạc | Hoa hồi tám cánh làm viền |
| 22 | Quảng Ninh | VDO | | Vịnh Hạ Long, hòn Trống Mái, thuyền buồm | Viền cánh buồm; sóng, than đá |
| 24 | Bắc Ninh | BNH | Bắc Giang | Nón quai thao, thuyền quan họ, chùa Dâu | Nét tranh Đông Hồ; hình tròn nón quai thao |
| 25 | Phú Thọ | PTH | Vĩnh Phúc, Hoà Bình | Đền Hùng, trống đồng, lá cọ | Vành hoa văn Đông Sơn; hoa văn cạp váy Mường |
| 31 | Hải Phòng | HPH | Hải Dương | Hoa phượng, đảo Cát Bà, chọi trâu, Côn Sơn Kiếp Bạc | Hoa văn gốm Chu Đậu; sóng biển |
| 33 | Hưng Yên | HYN | Thái Bình | Chùa Keo, nhãn lồng, phố Hiến | Dệt chiếu cói; gác chuông ba tầng mái |
| 37 | Ninh Bình | NBH | Hà Nam, Nam Định | Tràng An, cố đô Hoa Lư, nhà thờ đá Phát Diệm, tháp Phổ Minh | Viền vòm hang; chạm đá |
| 38 | Thanh Hóa | THD | | Thành nhà Hồ, trống đồng Đông Sơn, ruộng Pù Luông | Cổng đá vòm; hoa văn Đông Sơn |
| 40 | Nghệ An | VII | | Làng Sen, đồi chè, ví giặm | Viền búp sen; hoa văn Thái Nghệ An |
| 42 | Hà Tĩnh | HTH | | Núi Hồng Lĩnh, ngã ba Đồng Lộc, bưởi Phúc Trạch | Lớp núi chồng; sóng Lam |
| 44 | Quảng Trị | QTI | Quảng Bình | Cầu Hiền Lương, Thành cổ, động Phong Nha, Sơn Đoòng | Viền cửa hang; thạch nhũ |
| 46 | Huế | HUI | | Ngọ Môn, chùa Thiên Mụ, cầu Trường Tiền | Viền bát giác tháp Phước Duyên; pháp lam cung đình |
| 48 | Đà Nẵng | DAD | Quảng Nam | Cầu Rồng, Chùa Cầu Hội An, đèn lồng, Mỹ Sơn | Viền đèn lồng; hoa văn Chăm |
| 51 | Quảng Ngãi | VCL | Kon Tum | Lý Sơn, cánh đồng tỏi, nhà rông, nhà thờ gỗ Kon Tum | Viền mái nhà rông; hoa văn Ba Na, Xơ Đăng |
| 52 | Gia Lai | PXU | Bình Định | Biển Hồ, cồng chiêng, tháp Chăm, võ Bình Định | Hình tròn cồng chiêng; thổ cẩm Gia Rai |
| 56 | Khánh Hòa | CXR | Ninh Thuận | Tháp Bà Ponagar, tháp Po Klong Garai, yến sào, nho | Viền tháp Chăm; gốm Bàu Trúc |
| 66 | Đắk Lắk | BMV | Phú Yên | Hạt và hoa cà phê, voi, nhà dài, Gành Đá Đĩa | Ô lục giác đá đĩa; thổ cẩm Ê Đê |
| 68 | Lâm Đồng | DLI | Đắk Nông, Bình Thuận | Rừng thông Đà Lạt, ga Đà Lạt, đồi cát Mũi Né, thuyền thúng | Viền dáng mái ga; hoa văn K'Ho; gợn cát |
| 75 | Đồng Nai | DNI | Bình Phước | Hồ Trị An, rừng Cát Tiên, Văn miếu Trấn Biên, đàn đá | Hoa văn gốm Biên Hoà; vân lá |
| 79 | Hồ Chí Minh | SGN | Bình Dương, Bà Rịa – Vũng Tàu | Chợ Bến Thành, Bưu điện Thành phố, hải đăng Vũng Tàu, gốm Lái Thiêu | Viền tháp đồng hồ chợ; gạch bông |
| 80 | Tây Ninh | TNH | Long An | Núi Bà Đen, Toà Thánh Cao Đài, làng nổi Tân Lập | Viền núi đơn; sen, bánh tráng phơi sương |
| 82 | Đồng Tháp | DTH | Tiền Giang | Sen Tháp Mười, sếu đầu đỏ, chợ nổi Cái Bè, làng hoa Sa Đéc | Viền hoa sen; khăn rằn |
| 86 | Vĩnh Long | VLG | Bến Tre, Trà Vinh | Dừa, lò gạch gốm Mang Thít, chùa Khmer Trà Vinh | Viền lò gạch; hoa văn Khmer |
| 91 | An Giang | AGI | Kiên Giang | Rừng tràm Trà Sư, cây thốt nốt, đua bò Bảy Núi, Phú Quốc | Viền cây thốt nốt; hoa văn Chăm Châu Đốc, Khmer |
| 92 | Cần Thơ | VCA | Hậu Giang, Sóc Trăng | Chợ nổi Cái Răng, bến Ninh Kiều, ghe ngo, chùa Dơi | Viền thân ghe; mắt ghe, cây bẹo |
| 96 | Cà Mau | CAH | Bạc Liêu | Mốc mũi Cà Mau, rừng đước, đờn ca tài tử, điện gió | Viền cánh buồm mốc mũi; rễ đước, đàn kìm |

Bảng này là gợi ý, chưa phải nguồn đã kiểm chứng. Bạn tự kiểm tra lại từng mục.

## Cách làm

**Bước 1. Phác hướng, 4 con dấu mẫu.** Làm hoàn chỉnh Hà Nội (01), Lào Cai (15), Huế (46), Cần Thơ (92). Kèm `sheet.png` xếp 4 con ở cỡ 240 px và 96 px, trên nền giấy sáng `#F8FAFC`, dùng bốn màu mực `#1D4ED8`, `#BE123C`, `#047857`, `#6D28D9`. Bốn màu này chỉ dùng cho ảnh xem thử, SVG vẫn là `currentColor`.

**Dừng lại ở đây.** Gửi ảnh, nói ngắn hướng thiết kế và danh sách hình viền dự kiến cho 30 tỉnh còn lại. Chờ tôi duyệt.

**Bước 2. Làm 30 con còn lại**, mỗi đợt 6 con, bằng một trang hộ chiếu. Cuối mỗi đợt cập nhật `manifest.json` và `sheet.png`, rồi so với các đợt trước để không lặp dáng.

Với từng con dấu:
1. Tra cứu và chọn biểu tượng, viết một câu ý tưởng.
2. Vẽ dáng ngoài dạng bóng đen. Bóng đen chưa nhận ra được thì vẽ lại trước khi thêm chi tiết.
3. Thêm biểu tượng, hoa văn, chữ, ô ngày.
4. `screenshot` ở cỡ lớn và cỡ 96 px, nhìn kỹ và sửa.
5. Lưu file `.vectorcraft`, xuất SVG, đổi màu sang `currentColor`.
6. Mở lại chính file SVG đã xuất để kiểm tra, không chỉ nhìn trong tài liệu gốc.

## Tự kiểm tra trước khi báo xong

- [ ] Đủ 34 SVG, 34 file gốc, 34 mục trong `manifest.json`, mã và tên khớp bảng.
- [ ] Tìm trong thư mục `svg/` không có: `#`-màu, `gradient`, `filter`, `mask`, `<text`, `<image`, `<style`, `opacity`.
- [ ] Ô ngày của mỗi con trống thật và khớp toạ độ trong `manifest.json`.
- [ ] Ở 96 px vẫn đọc được tên tỉnh và nhận ra biểu tượng.
- [ ] Tên tỉnh đúng chính tả, đủ dấu.
- [ ] Không có hai con dấu trùng hình viền và bố cục.
- [ ] `NOTES.md` có ý nghĩa và nguồn cho cả 34 con.

Báo cáo trung thực: mục nào chưa đạt hoặc chưa kiểm tra được thì ghi rõ, không ghi là xong.
