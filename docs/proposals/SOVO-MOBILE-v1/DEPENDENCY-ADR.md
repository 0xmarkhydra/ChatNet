# Hồ sơ ADR dependency mobile

Trạng thái DRAFT, SOCCO-253 (ARC-003/009/022). Source `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`. License và platform theo metadata upstream của phiên bản ghi trong bảng. Đã có bản đo Android arm64 cho các package hiện hữu. Các package mới vẫn chờ duyệt. Các phiên bản candidate dùng để đánh giá, chưa là version được chọn.

## ADR cho từng package

| Quyết định | Package và phiên bản | License trực tiếp | Android/iOS upstream | Trạng thái và người duyệt |
| --- | --- | --- | --- | --- |
| D-01 State | [flutter_riverpod 3.4.3](https://pub.dev/packages/flutter_riverpod/versions/3.4.3) | MIT | Có / Có | Đã có trong lockfile; xác nhận phạm vi sử dụng với Architecture/Product |
| D-02 Map | [flutter_map 8.3.2](https://pub.dev/packages/flutter_map/versions/8.3.2) | BSD-3-Clause | Có / Có | Đã có trong lockfile; xác nhận phạm vi sử dụng với Architecture/Product |
| D-03 Router | [go_router 18.2.1](https://pub.dev/packages/go_router/versions/18.2.1) | BSD-3-Clause | Có / Có | Candidate; chưa duyệt, Architecture/Product |
| D-04 Local database | [drift 2.36.0](https://pub.dev/packages/drift/versions/2.36.0) | MIT | Có / Có | Candidate; chưa duyệt, Architecture/Security/Product |
| D-05 Calling | [livekit_client 2.15.0](https://pub.dev/packages/livekit_client/versions/2.15.0) | Apache-2.0 | Có / Có | Candidate; chưa duyệt, Architecture/Security/Product |
| D-06 Crash reporting | [sentry_flutter 10.9.0](https://pub.dev/packages/sentry_flutter/versions/10.9.0) | MIT | Có / Có | Candidate; chưa duyệt, Security/Privacy/Product |

**D-01 — Giữ Riverpod hiện có.** `mobile/lib/app.dart`, `chat_screen.dart`, `contacts_screen.dart` đã import package. Tận dụng provider hiện tại, không thêm state framework. Điều kiện: lifecycle, dispose, phiên, SSE và test repository không hồi quy. Kiểm tra license transitive khi nâng version.

**D-02 — Giữ flutter_map hiện có.** `mobile/lib/features/map/presentation/soco_map_view.dart` và Discover đã sử dụng. Không thêm map SDK khác nếu chưa có gap. License SDK không thay thế điều khoản map/tile provider, attribution hoặc quota. SOCCO-257 quyết định provider. Test quyền vị trí bằng fixture và offline fallback.

**D-03 — Trì hoãn go_router.** ARC-005 cần typed route, nested navigation và deep link. Kiểm thử khả năng đáp ứng bằng Navigator hiện có trước. Chỉ mở spike candidate khi route gap được chứng minh. Hệ quả cần đo: restore tab, back, session gate, deep link và tương thích Flutter/Dart hiện tại.

**D-04 — Trì hoãn drift.** ARC-006 cần cache/local persistence nhất quán. Hiện có repository và storage theo phiên. Candidate SQLite chỉ xem xét sau khi audit persistence chứng minh nhu cầu DB có cấu trúc. Cần migration tiến/lùi, key management cho dữ liệu nhạy cảm, phân tách tài khoản, đồng bộ và license các thư viện native/transitive. Không migrate dữ liệu thật trong spike.

**D-05 — Đề xuất xem xét LiveKit.** ARC-009 có backend Call Service, nhưng client Flutter chưa có `livekit_client` trong pubspec/lock. SDK có native media dependencies. Cần xác nhận min SDK/OS, WebRTC, quyền thiết bị, lifecycle/reconnect, credential và consent. Tái sử dụng backend hiện có; không phát sinh provider hoặc gọi dịch vụ thật trong spike fixture.

**D-06 — Trì hoãn Sentry.** ARC-017 cần báo lỗi có kiểm soát. Đánh giá logging hiện có trước, sau đó so sánh SDK native nếu có gap. Đòi hỏi redaction token, nội dung chat, media, location, PII; consent, retention và quota theo hợp đồng provider. Không bật upload telemetry trong spike.

## Kích thước và tương thích build

Baseline iOS `mobile/ios/Podfile` đặt platform 14.0; Android lấy minSdk/targetSdk từ Flutter trong `mobile/android/app/build.gradle.kts`. Có platform trên pub.dev chưa chứng minh tương thích với phiên bản cụ thể của toolchain dự án.

Ngày 2026-12-27, SHA `97b1067671808263c22faaa02c330c91392c03d6`, Flutter 3.50.0 và Dart 3.14.0: `flutter build apk --release --analyze-size --target-platform=android-arm64 --no-pub` thành công. APK có 60.642.331 byte, dùng khóa debug theo cấu hình hiện tại. Đây là số đo toàn ứng dụng trên Android, chưa đo delta từng package. iOS chưa chạy vì môi trường Windows.

### Dung lượng Android theo package đã cài

Đã đối chiếu APK 60.642.331 byte với báo cáo `apk-code-size-analysis_01.json` của bản đo trên. Tổng các nút lá trong `lib/arm64-v8a/libapp.so (Dart AOT)` cho biết số byte công cụ gán trực tiếp cho từng package.

| Package | Dart AOT (byte) | Asset riêng (byte) |
| --- | ---: | ---: |
| flutter_riverpod | 13.689 | 0 |
| riverpod | 124.765 | 0 |
| flutter_map | 196.619 | 2.424 |

Asset riêng của flutter_map là `flutter_map_logo.png`. Các số đo này chưa phản ánh chênh lệch APK khi bỏ một package. Mã dùng chung, tree shaking và nén có thể làm thay đổi kết quả.

- SHA-256 APK `40bbfa36404fa5696e9577e9b1c522a401ef58d8647173e0c088cf394e774651`
- SHA-256 báo cáo `77906c3563a5b1ff4cdda03d0c1ee48524728f6c19763d62d39feb093360646f`

| Package | Android delta release | iOS delta release | Cách đo và điều kiện |
| --- | --- | --- | --- |
| flutter_riverpod | NOT RUN | NOT RUN | Đã nằm trong baseline; đo đóng góp bằng size-analysis, giữ version nếu chưa có lợi ích nâng cấp |
| flutter_map | NOT RUN | NOT RUN | Đã nằm trong baseline; đo đóng góp và asset, kiểm tile/cache riêng |
| go_router | NOT RUN | NOT RUN | So baseline với candidate entry points thực sự sử dụng router |
| drift | NOT RUN | NOT RUN | Bao gồm SQLite, native binaries và migration code |
| livekit_client | NOT RUN | NOT RUN | Bao gồm WebRTC/native codecs và quyền media |
| sentry_flutter | NOT RUN | NOT RUN | Bao gồm native SDK và các symbol/upload hook; telemetry tắt |

Sau khi có phép spike, dùng cùng SHA, Flutter/Dart, build mode, target ABI, assets và min SDK. Đo artifact byte và delta so với baseline bằng `flutter build apk --release --analyze-size --target-platform=android-arm64` và trên macOS `flutter build ios --release --no-codesign --analyze-size`. Ghi SHA, lockfile, output, cấu hình và mã lỗi. Không ký bằng khóa release/đẩy store để đo package. Đo tải trên thiết bị đại diện riêng, kiểm min OS và permission. Chốt budget sau SOCCO-268. Kiểm tra license toàn dependency tree và vulnerability theo runner security trước duyệt.

Chưa có số đo delta từng package hoặc số đo iOS. Package candidate chưa được thêm vào pubspec.yaml hoặc lockfile. Mỗi quyết định cần người duyệt có tên và ngày trong approval register trước khi thêm package vào dự án.
