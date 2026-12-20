# Kế hoạch kiểm thử mobile

Phạm vi ARC-018, SOCCO-263. Đối chiếu tại `431a04dc`. Các ngưỡng hiệu năng cần chủ sản phẩm và QA duyệt theo D11 trước khi dùng làm gate phát hành.

| Loại | Công cụ và nơi chạy | Lệnh local | Ngưỡng chấp nhận |
| --- | --- | --- | --- |
| Unit, widget | Flutter test, fixture trong `mobile/test` | `cd mobile; flutter test` | 100% test bắt buộc đạt; ghi rõ test bỏ qua. |
| Golden | Flutter `matchesGoldenFile`, ảnh tham chiếu theo thiết bị và locale | `cd mobile; flutter test test/<golden_test>.dart` | Ảnh khớp toàn bộ tham chiếu đã duyệt. Chỉ cập nhật ảnh khi có review. |
| Integration | `integration_test` trên emulator hoặc thiết bị thử, API fixture | `cd mobile; flutter test integration_test -d <device-id>` | Luồng bắt buộc đạt trên từng thiết bị; không gửi dữ liệu thật. |
| E2E | Flutter integration test qua đăng nhập, chat, Feed, Khám phá và hồ sơ | `cd mobile; flutter test integration_test -d <device-id> --tags e2e` | 100% luồng được chọn đạt, gồm lỗi mạng và thử lại. |
| Accessibility | Widget semantics, kiểm focus và tương phản; kiểm trình đọc màn hình trên thiết bị | `cd mobile; flutter test test/story_navigation_accessibility_integration_test.dart test/story_reaction_accessibility_integration_test.dart test/inbox_contrast_integration_test.dart` | Mọi hành động có tên và trạng thái đúng; không đọc trùng; kiểm tra thiết bị ghi riêng. |
| Performance | Flutter `integration_test` timeline trong profile mode; đo trên thiết bị đại diện | `cd mobile; flutter drive --profile --driver=<driver.dart> --target=<benchmark.dart> -d <device-id>` | Ghi p50/p95 và điều kiện máy, mạng, RAM. So với ngân sách được duyệt sau D11. |

Golden, E2E và benchmark cần bổ sung bộ chạy, ảnh hoặc thiết bị tương ứng. Lệnh có dấu `<...>` là mẫu cho bộ chạy chưa có. Không tự đánh dấu PASS khi chưa chạy.

## Hiệu năng

Mục tiêu trong ARC-014 và SOCCO-268 gồm 60 FPS khi phù hợp, cold start 2,5 giây và mở chat có cache 300 ms. Đề xuất p95 thời gian frame không quá 16,67 ms trên màn 60 Hz, p95 cold start không quá 2,5 giây và p95 mở chat có cache không quá 300 ms. Ghi cả p50 và p95 theo nhóm máy yếu và máy trung bình, mạng ổn định và mạng chậm. Số đo native và ngưỡng cuối cùng chờ SOCCO-268. Ghi thiết bị, phiên bản hệ điều hành, RAM, mạng, số lần chạy và SHA cùng kết quả.

## CI và bằng chứng

`.github/workflows/mobile-policy-ci.yml` chạy self-test và kiểm chính sách trên PR và push. `scripts/ci/stage1-runner.mjs` có lane mobile gồm kiểm chính sách, lấy dependency theo lockfile, analyze và test. Chạy từ checkout sạch bằng `node scripts/ci/stage1-runner.mjs --target origin/main --lanes mobile`. Các lane không chọn có trạng thái NOT RUN.

Để kiểm tra riêng, chạy `node --test scripts/mobile-policy-check.test.mjs` và `node scripts/mobile-policy-check.mjs origin/main` tại gốc repo. Trong `mobile`, chạy `flutter pub get --enforce-lockfile`, `flutter analyze --no-fatal-infos` và `flutter test`.

Workflow hiện chưa chứng minh chạy native trên Android hoặc iOS. Golden, E2E và benchmark trên thiết bị cần runner và fixture riêng. Lưu SHA, lệnh, thiết bị, kết quả và lý do SKIP. Đánh dấu BLOCKED khi thiếu runner hoặc dữ liệu; không dùng kết quả Flutter Web làm bằng chứng native.
