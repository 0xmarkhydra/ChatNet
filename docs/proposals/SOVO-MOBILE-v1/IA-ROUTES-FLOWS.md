# SOVO Mobile: IA, route và flow

Trạng thái: chủ sản phẩm đã duyệt thứ tự tab IA-001 và [bảng feature và tab](FEATURE-TAB-MAP.md). S03 đã có đối chiếu tĩnh. Tên node dưới đây là tên màn hình trong thiết kế. Chưa phải route hoặc URL đã triển khai.

## Hiện trạng

- `mobile/lib/presentation/soco_bottom_navigation.dart` dùng nhãn từ `localization.dart`: Tin nhắn, Bạn bè, Bảng tin, Chợ, Cá nhân.
- `mobile/lib/home_shell.dart` có Khám phá qua lối vào riêng và lưu tab trước khi mở.
- `mobile/lib/presentation/mobile_shell_state.dart` quản lý tab và trạng thái hội thoại. Không coi enum là danh sách tab hiển thị.

## Route graph đề xuất

```mermaid
flowchart TD
  Entry["Mở ứng dụng hoặc liên kết"] --> Session{"Phiên hợp lệ?"}
  Session -->|Chưa đăng nhập| Auth["Đăng nhập"]
  Auth --> Shell["App shell"]
  Session -->|Có| Shell
  Shell --> Chat["Chat"]
  Shell --> Contacts["Danh bạ"]
  Shell --> Explore["Khám phá"]
  Shell --> Feed["Bảng tin"]
  Shell --> Profile["Cá nhân"]
  Chat --> Conversation["Hội thoại"]
  Conversation --> Details["Chi tiết hội thoại"]
  Contacts --> Contact["Hồ sơ liên hệ"]
  Contact --> Conversation
  Explore --> Place["Chi tiết địa điểm"]
  Explore --> Community["Community và sự kiện"]
  Explore --> Market["Chợ"]
  Feed --> Post["Chi tiết bài viết"]
  Feed --> Composer["Soạn bài"]
  Profile --> Settings["Cài đặt và quyền riêng tư"]
  Profile --> Trip["Travel Passport và chuyến đi"]
  Shell --> Quick["Quick Actions"]
  Quick --> AI["AI và phiên dịch"]
```

## Lối vào và lối ra

| Màn hình | Lối vào | Back / đóng |
| --- | --- | --- |
| Hội thoại | Chat, hồ sơ liên hệ, tìm kiếm, thông báo | Đóng màn hình con về hội thoại. Khi đóng hội thoại, về ngữ cảnh mở trước đó hoặc danh sách Chat. |
| Hồ sơ liên hệ | Danh bạ, tìm kiếm, tác giả bài viết | Về màn hình mở hồ sơ. Yêu cầu nhắn tin mở hội thoại khi có quyền. |
| Địa điểm, Community, Chợ | Khám phá, liên kết trong nội dung | Về danh sách hoặc nội dung đã mở. Giữ bộ lọc và vị trí cuộn. |
| Bài viết, composer | Bảng tin, tìm kiếm, thông báo, Quick Actions | Về màn hình trước. Khi có bản nháp, giữ bản nháp hoặc hỏi trước khi bỏ. |
| Cài đặt, chuyến đi | Cá nhân, Khám phá, Quick Actions | Về màn hình mở. Giữ thay đổi chưa lưu hoặc hỏi trước khi bỏ. |
| AI và phiên dịch | Quick Actions, hội thoại, cuộc gọi, nội dung | Đóng về ngữ cảnh gọi. Giữ nguyên văn và lựa chọn ngôn ngữ. |

Khi đổi tab, giữ stack, scroll, filter và draft của từng tab. Back đóng sheet hoặc dialog trước, sau đó đóng màn hình con. Tại màn hình gốc, áp dụng hành vi hệ điều hành. Giữ nút Back có nhãn truy cập khi dùng gesture.

## Deep link và trạng thái ngoại lệ

| Trường hợp | Flow đề xuất |
| --- | --- |
| Liên kết hợp lệ | Kiểm tra phiên và quyền đối tượng, chọn tab chủ, mở màn hình đích. Back về danh sách của tab chủ. |
| Chưa đăng nhập | Mở đăng nhập. Sau khi đăng nhập, kiểm tra lại liên kết và quyền trước khi mở. |
| Liên kết sai hoặc đối tượng không còn | Hiển thị thông báo an toàn và nút về tab chủ hoặc app shell. |
| Offline | Mở dữ liệu đã lưu nếu còn quyền truy cập phù hợp. Ghi rõ dữ liệu đã lưu; cho thử lại khi có mạng. |
| Thiếu quyền camera, mic hoặc vị trí | Giải thích tại thao tác cần quyền. Nếu từ chối, giữ bản nháp và cho quay lại. |
| Lỗi tải | Giữ nội dung đã tải, hiển thị lỗi và nút thử lại. Không mở dữ liệu chưa được cấp quyền. |

Định dạng URL và hợp đồng deep link cần thiết kế kỹ thuật riêng. Không thay route, API hoặc thứ tự tab trong bước này.

## Đặc tả màn hình điều hướng

Thứ tự tab IA-001 đã được duyệt. Các hành vi còn lại dưới đây là đề xuất thiết kế theo [MASTER](https://github.com/0xmarkhydra/ChatNet/blob/b3f36621d3e61509926ffc5fd4eb6ad85cfad46d/docs/proposals/SOVO-MOBILE-v1/MASTER.md#3-navigation). Dùng graph và bảng lối vào/ra ở trên để đối chiếu. Các trạng thái cần kiểm trên bản thiết kế trước khi triển khai.

| Mã | Màn hình và bố cục | Hành vi và kiểm tra thiết kế |
| --- | --- | --- |
| IA-001 | App shell có Chat, Danh bạ, Khám phá, Bảng tin, Cá nhân theo thứ tự đã duyệt. Chợ nằm trong Khám phá. | Chọn tab hiển thị màn hình tương ứng. Mở Chợ rồi Back về Khám phá. |
| IA-002 | Header theo tab và thanh tab thích ứng chiều rộng. | Kiểm màn hẹp và rộng. Nhãn, nút Back và hành động chính vẫn truy cập được. |
| IA-003 | Thanh compact mặc định, có lựa chọn mật độ trong cài đặt. | Đổi mật độ giữ tab hiện tại. Hiển thị lựa chọn đang dùng. |
| IA-004 | Tìm kiếm chung trong header, bộ lọc theo module trên màn kết quả. | Kiểm trạng thái rỗng, đang tải, lỗi và thử lại. Back về màn đã mở tìm kiếm. |
| IA-005 | Quick Actions mở từ shell, có lối vào AI và Travel. | Chọn hành động mở đúng ngữ cảnh. Travel cần sự đồng ý trước khi bật. Đóng sheet giữ màn hiện tại. |
| IA-006 | Mỗi tab giữ màn con, vị trí cuộn, bộ lọc và bản nháp. | Đổi tab rồi quay lại giữ trạng thái. Back đóng sheet trước, sau đó đóng màn con. |
| IA-007 | Cử chỉ vuốt Back và nhấn giữ có nút Back hoặc menu tương đương. | Thử cả cử chỉ và nút. Nhãn truy cập mô tả hành động. Phản hồi rung tuân theo cài đặt thiết bị. |
| IA-008 | Dùng chung cấu trúc tab và token trên iOS/Android. | Kiểm vùng an toàn, cỡ chữ lớn và thứ tự đọc trên cả hai nền tảng. |
| IA-009 | Sheet cho Quick Actions và menu theo đối tượng đang chọn. | Mở đúng ngữ cảnh. Nút đóng và Back trả về màn trước, giữ bản nháp. |
| IA-010 | Chuyển tab và mở sheet có chuyển động ngắn. | Bật Reduce Motion để bỏ chuyển động không cần thiết. Giữ trạng thái chọn và khả năng thao tác. |
