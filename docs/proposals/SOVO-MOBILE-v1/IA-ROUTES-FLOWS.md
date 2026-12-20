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
