# Phạm vi locale và RTL của Sovo Mobile

Chủ sản phẩm đã duyệt hỗ trợ RTL (AGENT-48). Danh sách locale RTL và phạm vi phát hành sẽ được chốt riêng. Các locale dưới đây là đề xuất để kiểm thử. SOCCO-260, ARC-016, REL-014. Đối chiếu source tại `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`.

## Hiện trạng

`mobile/lib/language_picker.dart:7` khai báo 33 locale. Hai catalogue cục bộ `mobile/lib/core/i18n/screen_messages.dart` và `control_messages.dart` có năm locale. `mobile/lib/localization.dart` tìm nội dung cục bộ trước, sau đó dùng bundle hoặc nguồn fallback. `mobile/lib/app.dart:91` chuẩn hóa mã locale theo ngôn ngữ, bỏ phần region và fallback về vi. `_loadLocale` tải bundle qua `/api/i18n/bundle` và lưu bản đã chọn khi có thể.

`mobile/lib/app.dart` truyền locale và danh sách ngôn ngữ của bộ chọn vào `MaterialApp`. Flutter xác định hướng bố cục theo locale qua `GlobalWidgetsLocalizations`. Kiểm thử chuyển ngôn ngữ xác nhận hướng của `HomeShell`. Phạm vi phát hành từng locale vẫn chờ duyệt.

## Phạm vi đề xuất cho release

| Nhóm | Locale | Hướng UI | Quyết định đề xuất |
| --- | --- | --- | --- |
| Bắt buộc đợt đầu | vi, en, zh (Giản thể), ja, ko | LTR | Đủ catalogue cục bộ, kiểm offline, định dạng locale và accessibility |
| Locale mở rộng hiện có trong picker | th, id, ms, fil, fr, de, es, pt, it, nl, pl, ru, uk, tr, hi, bn, sv, da, no, fi, cs, hu, ro, el | LTR | Giữ lựa chọn hiện có. Công bố mức hỗ trợ đầy đủ sau nghiệm thu từng locale |
| Locale RTL hiện có trong picker | ar, ur, fa, he | RTL | Đề xuất ar là locale thiết kế và nghiệm thu RTL đầu tiên. ur, fa, he cùng yêu cầu RTL nhưng cần bộ bằng chứng riêng trước khi công bố đầy đủ |

Yêu cầu thiết kế hỗ trợ RTL từ S06–S08. Không coi chế độ RTL tổng quát là đã đạt chỉ vì picker có locale RTL. Product cần chốt thứ tự bốn locale RTL và phạm vi rollout. Không đổi danh sách picker hoặc nội dung người dùng đã lưu trong đợt tài liệu này.

## Tiêu chí nghiệm thu

| Phạm vi | Ca kiểm tra theo locale | Bằng chứng hiện tại |
| --- | --- | --- |
| Auth, tab shell, settings, Chat, Feed, Discover, Market, Profile | Chuyển vi/en/zh/ja/ko ngay trong app, kiểm sau mở lại và khi offline, không hiện key hoặc fallback sai ngôn ngữ | Catalogue có trong source; runtime toàn bộ NOT RUN |
| RTL | ar, ur, fa, he: kiểm hướng tab/drawer, leading/trailing, sheet, nút quay lại, trục ngang và gesture phù hợp ngữ nghĩa | PASS ở HomeShell khi chuyển ar, ur, fa, he rồi trở lại vi, en, zh, ja, ko trong `date_localization_test.dart`. Chưa nghiệm thu từng màn và cử chỉ trên thiết bị |
| Nội dung hỗn hợp | Tên, số điện thoại, URL, filename, mã đơn, emoji và đoạn chat LTR/RTL sống cùng UI; không dịch user content hoặc đảo chuỗi thủ công | NOT RUN |
| Định dạng locale | Ngày giờ, múi giờ, plural, số, tiền tệ, phần trăm và lỗi nhập liệu trong từng locale | PASS cho định dạng ngày trong `date_localization_test.dart` và `chat_locale_format_test.dart`. Chưa kiểm đủ các định dạng khác |
| Responsive và accessibility | 320/390/768 px, text scale 1.0–2.0, screen reader và focus theo thứ tự; kiểm chữ dài, glyph zh/ja/ko và danh sách RTL | NOT RUN |
| Đồng bộ | Đổi locale giữa request chậm, offline rồi reconnect, chuyển tài khoản; bundle cũ không ghi đè lựa chọn mới, không refetch dữ liệu nghiệp vụ vô cớ | Source có kiểm generation/request; runtime NOT RUN |

Test hiện có để đối chiếu gồm `mobile/test/ui_bundle_loader_test.dart`, `language_picker_figcraft_test.dart`, `language_picker_rows_integration_test.dart`, `inchat_filter_localization_integration_test.dart`, `market_localization_integration_test.dart` và `call_detail_localization_integration_test.dart` trong cùng thư mục. Không dùng kết quả trên SHA khác để xác nhận bảng này. Cần bổ sung bằng chứng widget và thiết bị thật ở S08, sau khi Product duyệt phạm vi locale.
