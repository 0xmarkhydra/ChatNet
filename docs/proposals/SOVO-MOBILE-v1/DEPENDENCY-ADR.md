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

## AGENT-65 / SOCCO-257 — đề xuất provider và ngân sách (2026-12-30)

Trạng thái: Product đã duyệt hoãn provider mới cho bản đầu (2026-12-30); danh sách ứng viên bên dưới chỉ phục vụ đánh giá tương lai, chưa được duyệt kích hoạt. D `996f32af` có tích hợp dịch phía server và Gemini Live theo [chính sách AI/call](../../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md); weather, FX và sắp xếp lịch trình còn ở [travel_utilities.go](../../../backend/cmd/feed/travel_utilities.go#L19) dạng draft chưa mount. Giữ `flutter_map`; không bật route, không thay SDK/provider đang chạy, không đăng ký hoặc gọi API thật trong review này.

| Dịch vụ | Candidate và hạn chế điều khoản | Quota công bố / đề xuất |
|---|---|---|
| AI chữ | Gemini 2.5 Flash-Lite trả phí, đánh giá chất lượng dịch trước khi chọn; [giá](https://ai.google.dev/gemini-api/docs/pricing), [điều khoản](https://ai.google.dev/gemini-api/terms). **Điều kiện chặn:** điều khoản Gemini yêu cầu người dùng dịch vụ từ 18 tuổi, không dùng API trong ứng dụng hướng tới hoặc có khả năng được người dưới 18 truy cập. Không dùng dữ liệu chat thật ở free tier; cần review riêng tuổi/phạm vi, vùng xử lý, retention, DPA và khả năng dùng model trước khi chọn. | Giá công bố USD 0.10/1M token chữ đầu vào, 0.40/1M token đầu ra gồm thinking. Quota thực tế theo project/model, không giả định quota miễn phí. Đề xuất tối đa 20 request chữ/người/tháng trong pilot; giới hạn token và ngân sách server. |
| AI audio | Gemini Live là tích hợp hiện có; giá tham khảo 2.5 Native Audio là USD 3/1M token audio input, 12/1M token audio output theo trang giá trên. Điều khoản tuổi và consent áp dụng; không bật thêm trước review. | Giữ pilot mới tắt, budget mới 0. Nếu duyệt, đo token audio, số phiên đồng thời và phút dùng thật trước khi đặt quota. |
| Bản đồ | MapTiler Flex là ứng viên cho online: [giá](https://www.maptiler.com/cloud/pricing/), [điều khoản](https://www.maptiler.com/terms/cloud/); free-tier chỉ phù hợp thử nghiệm/phi thương mại. Điều khoản không cho mặc định proxy/cache dùng chung hoặc tải bulk/offline. Không chọn OSM public tile làm fallback tự động; [chính sách OSM](https://operations.osmfoundation.org/policies/tiles/) không cho prefetch hoặc offline. | Flex USD 30/tháng, gồm 500.000 API request/tháng hoặc 25.000 map session theo cơ chế tính phí tương ứng. Đề xuất trần 200.000 tile request/tháng, không overage tự động; nếu không bảo đảm kiểm soát chi phí/credential và quyền dùng thì giữ offline map chưa bật. |
| Thời tiết | WeatherAPI Starter đáp ứng dự báo 5 ngày ([giá](https://www.weatherapi.com/pricing), [điều khoản](https://www.weatherapi.com/terms), [privacy/DPA](https://www.weatherapi.com/privacy)). Free chỉ 3 ngày. Dữ liệu dự báo không dùng làm nguồn duy nhất cho an toàn; cache forecast không quá 24h, current không quá 60 phút theo điều khoản; không gửi vị trí người dùng chính xác không cần thiết. | USD 7/tháng, 3M call/tháng, 20 request/giây công bố; đề xuất 30.000 call/tháng, dự báo 5 ngày cache đề xuất 30 phút. Không mua top-up tự động. Open-Meteo là candidate riêng nếu duyệt thương mại, không tự fallback free endpoint. |
| FX | Frankfurter v2 ([tài liệu](https://frankfurter.dev/), [VND](https://frankfurter.dev/currencies/vnd/)) là ứng viên tỷ giá tham chiếu, không phải tỷ giá giao dịch. Kiểm nguồn dữ liệu, quyền dùng và SLA trước phát hành. Không ghi lại số tiền đơn hàng, lịch sử chi phí hoặc quyết toán dựa trên quote mới. | Public API công bố miễn phí, không cần key; chưa xác nhận quota hợp đồng/SLA. Đề xuất cache theo cặp tiền và mốc nguồn, 100 lượt tải nguồn/ngày toàn hệ thống; báo không khả dụng khi cũ hơn giới hạn 24h sẵn có. |

### Ước tính cho giả định 1.000 MAU (không phải số đo)

| Hạng mục | Giả định tháng | Chi phí tham khảo (USD/tháng) |
|---|---|---:|
| AI text | 1.000 × 20 request × (1.000 input + 300 output token) | 4.40 |
| AI audio | Tắt mở rộng | 0 |
| Bản đồ online | 1.000 × 10 lần mở × 16 tile request = 160.000 request, chưa tính pan/zoom | 30 trong gói |
| Weather | ≤30.000 call nguồn | 7 |
| FX | ≤3.000 call nguồn nếu giới hạn ngày và license cho phép | 0 phí API công bố |
| Tổng | Chưa gồm thuế, hạ tầng, traffic vượt gói, xử lý audio và bộ nhớ/cache | 41.40 |

Phương án tiết kiệm trước duyệt là giữ các route/provider mới chưa bật, **0 USD chi phí bổ sung**, không đổi dịch vụ hiện hữu. Khi có phép pilot, đề xuất trần tổng 50 USD/tháng trước thuế cho phạm vi trên, chỉ sau khi xác nhận hợp đồng và cơ chế dừng chi phí; đây không phải yêu cầu mua. Mỗi provider cần ngân sách riêng và cảnh báo 80/90/100%, dừng ở hạn mức được duyệt. Giá có thể đổi, phải xác minh trước khi mua. Nếu không có hard stop khả thi thì không mở rộng. Tỷ lệ cache hit, số tile khi pan/zoom, token thực và số MAU phải được đo; không lấy giả định làm báo cáo hiệu năng.

### Điều kiện triển khai sau duyệt

1. Backend dùng adapter/caching/singleflight hiện hữu; không thêm provider hoặc khóa vào client. Không dùng proxy/caching map trái điều khoản; nếu nhà cung cấp yêu cầu public key, Product/Security phải quyết định phương án được phép hoặc giữ bản đồ chưa bật mở rộng.
2. Chỉ gọi provider đã phê duyệt. Khi mất mạng, hết quota hoặc lỗi trả trạng thái rõ ràng; không báo thành công bằng dữ liệu giả, không tự chuyển provider chưa duyệt. Chỉ dùng cache còn hạn và nội dung offline được phép.
3. Kiểm bằng transport giả, dữ liệu giả: quota đồng thời, timeout, lỗi, freshness, precision FX, hủy yêu cầu, fallback, chi phí không tăng do refresh/retry. Confirm privacy/age compliance, DPA, region, retention, quota project, plan và chi phí bằng văn bản. Provider thật, đặt mua, UI/device và phát hành NOT RUN.

**Bằng chứng fixture:** `TestTravelExchangePrecision`, `TestTravelWeatherLocalDay`, `TestTravelUtilitiesIntegration`, `TestTravelStageSuggestionIntegration` đều PASS (4/4, 0 FAIL/SKIP) trên PostgreSQL/Redis cô lập; adapter giả, database test đã dọn. Không chứng minh nhà cung cấp thật hỗ trợ dữ liệu, quota, latency hoặc chi phí giả định.

**Quyết định Product, 2026-12-30 21:00 ICT:** chủ dự án chọn hoãn provider mới, chi phí phát sinh 0 USD. Không có danh sách provider mới được phép kích hoạt trong bản đầu, không mua gói, không bật route draft, không tự fallback sang provider khác; giữ dịch vụ đang chạy nguyên trạng. Con số 41,40 USD và trần đề xuất 50 USD chỉ là hồ sơ ước tính, không phải ngân sách đã duyệt. Việc chọn và kích hoạt trong tương lai cần Product/Security duyệt điều khoản tuổi, DPA, quota, ngân sách và chứng minh runtime riêng. Quyết định phạm vi bản đầu của AGENT-65 đã chốt; implementation và nhà cung cấp thật NOT RUN.
