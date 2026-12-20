# Kiểm chứng FigCraft cho SOVO Mobile

Phạm vi SOCCO-252: khả năng phục vụ thiết kế mobile theo PD-004, DS-012 và REL-021. Đây là kiểm chứng công cụ. Phê duyệt foundations và từng màn hình thuộc SOCCO-273 và các gate tiếp theo.

## Bằng chứng

Nguồn kiểm tra là bản cục bộ `docs/design/ChatNet-Mobile.figcraft`, SHA-256 `4C4E2F6AB45222F40BE48A794373B416E7AA07C1E2C5DABA7017C11253DB3DE8`. Tệp chưa nằm trong nhánh này. Mọi thử nghiệm thay đổi dùng bản sao tạm và không lưu vào nguồn.

| Hạng mục | Kết quả | Bằng chứng |
| --- | --- | --- |
| Tokens | PASS | Đọc biến Light/Dark trong F01. Tạo biến màu hai mode trên bản sao, bind vào fill và lưu mode Dark qua lần mở lại. |
| Variants | PASS | Tạo hai component State=Default/Selected, ghép thành set, tạo instance và đổi State. Sau khi mở lại, instance trỏ đến variant Selected. |
| Export | PASS | Export F01 sang SVG trong bộ nhớ, nhận SVG 968×550 có nội dung vector. Chưa kiểm tra độ tương đương pixel ở Flutter. |
| Prototype | PASS | Tạo hai frame, nối click navigate, tạo link bắt đầu. Sau khi mở lại, interaction vẫn trỏ đến frame đích. Chưa kiểm tra thao tác phát trên thiết bị. |
| Handoff | PASS | Đọc design context và font của F01. Component playground trả thuộc tính variant và mã Flutter cho instance thử. Mã sinh chỉ để tham khảo; khi triển khai dùng SocCO tokens và widget hiện có. |

## Kết luận

Không phát hiện thiếu khả năng trong phạm vi thử. Chưa cần phương án dự phòng. Nếu một màn hình cần khả năng chưa kiểm chứng, ghi lỗi và trình chủ sản phẩm duyệt phương án trước khi thay chuẩn. Việc kiểm chứng này chưa phê duyệt thiết kế hoặc phát hành.

Chuẩn Penpot của màn hình cũ giữ nguyên cho đến khi màn hình có thiết kế FigCraft được duyệt. Xem [quy chuẩn Flutter](../../engineering/FLUTTER_UI_STANDARDS.md).
