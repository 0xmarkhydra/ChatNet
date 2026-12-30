# Rà soát 10 issue Sovo Mobile (SOCCO-253…288)

Ngày lập: 20/12/2026 · Mốc đọc: `c8dd8a2c` (đối chiếu `main` `fc932eb`, `refactor/solid` `1709fa48`) · Chỉ đọc, không sửa code

## Tóm tắt

Cả 10 issue là việc rà soát chỉ đọc; không sửa code, không thêm package, không đổi cờ, deploy, route hay thứ tự tab. Ba khoảng trống lớn nhất: chưa có xóa/xuất tài khoản và cổng tuổi, API chưa có version hay cơ chế phiên bản tối thiểu, và mobile chưa có gọi điện thật lẫn deep link.

- **Mốc đọc chính:** commit `c8dd8a2c` (nhánh `task/sovo-mobile-figcraft-20261219`, 19/12 22:03), nơi có `docs/proposals/SOVO-MOBILE-v1/MASTER.md` và fixture FigCraft. Đây cũng là commit mà luồng review song song đang xem.
- **Đối chiếu thêm:** `main` `fc932eb` (20/12) và `refactor/solid` `1709fa48`. Thư mục `mobile/` của main lệch 199 file so với c8dd8a2c; chỗ nào main khác thì ghi rõ.
- **Chưa chạy:** máy cloud không có Flutter SDK, nên mọi `flutter test`, build và hành vi lúc chạy là NOT RUN. Kết luận về hành vi là suy ra từ đọc code.
- **Cách đánh dấu:** ĐÃ XÁC MINH = đã mở file hoặc chạy lệnh, kèm `file:dòng`. ĐỀ XUẤT = ý kiến, chưa làm gì. CHƯA XÁC MINH = chưa có bằng chứng.
- Ánh xạ issue với tài liệu: 253 ↔ P1-3, 255 ↔ P1-5, 256 ↔ P1-6, 267 ↔ P3-3/REL-017, 272 ↔ gate S04, 280 ↔ P1-1/P3-1, 288 ↔ ARC-022/P2-6 trong `CLAUDE-REVIEW-SUMMARY.md`.

## SOCCO-253: Đánh giá package

Không tài liệu nào trong repo gọi tên một package Flutter mới cụ thể; danh sách ứng viên dưới đây là suy ra từ các mục ARC trong MASTER.md. Không thêm package nào. Danh sách dependency trực tiếp giống hệt nhau ở c8dd8a2c, main và refactor/solid (ĐÃ XÁC MINH bằng `diff`).

Quy tắc đang có: cấm thêm package/router khi chưa duyệt (`docs/engineering/FLUTTER_STRUCTURE.md:114`); muốn tích hợp phải duyệt license, Android/iOS/Web, kích thước build, a11y (`docs/engineering/FLUTTER_UI_STANDARDS.md:25`). Giấy phép đọc từ pub.dev API: dấu ✓ là bản lock trùng bản mới nhất, dấu \~ là bản lock cũ hơn nên chưa đối chiếu LICENSE của đúng bản lock.

### Package đang có (ĐÃ XÁC MINH trong `mobile/pubspec.yaml:36-58`)

| Package | Bản lock | Giấy phép | Ảnh hưởng build / quyền | Rủi ro, điều kiện duyệt |
| --- | --- | --- | --- | --- |
| geolocator | 14.1.1 | MIT \~ | `ACCESS_FINE/COARSE_LOCATION` (`AndroidManifest.xml:3-4`), `NSLocationWhenInUseUsageDescription` (`Info.plist:21`) | Dữ liệu vị trí, gắn với SOCCO-256 |
| mobile\_scanner | 7.4.2 | BSD-3 \~ | `CAMERA`; không có Windows/Linux | Có thể kéo ML Kit, tăng APK (CHƯA XÁC MINH); cần đo kích thước |
| record | 7.2.0 | BSD-3 ✓ | `RECORD_AUDIO`, `NSMicrophoneUsageDescription` | Quyền riêng tư giọng nói |
| speech\_to\_text | 7.5.0 | BSD-3 ✓ | `<queries>` RecognitionService; macOS thiếu key mô tả quyền nhận giọng (`macos/Runner/Info.plist:17-21`) | Có thể lỗi trên macOS; cần chốt nền tảng phát hành |
| flutter\_tts | 4.2.5 | MIT ✓ | `<queries>` TTS\_SERVICE; không có Linux | — |
| url\_launcher | 6.3.3 | BSD-3 ✓ | Không có `<queries>` cho https, không có `LSApplicationQueriesSchemes` | Android 11+ có thể không mở link (CHƯA XÁC MINH, cần máy thật) |
| flutter\_map + latlong2 | 8.3.2 / 0.10.1 | BSD-3 \~ / Apache-2.0 ✓ | Thuần Dart; tile lấy thẳng từ `tile.openstreetmap.org` (`mobile/lib/soco_map_view.dart:191`) | Ràng buộc là chính sách dùng tile OSM, không phải license; cần chọn nhà cung cấp tile |
| flutter\_secure\_storage | 11.2.0 | BSD-3 ✓ | Keystore/Keychain; manifest không đặt `allowBackup` | Cần quyết chính sách backup Android |
| http + dio | 1.6.0 / 5.11.1 | BSD-3 \~ / MIT ✓ | Thuần Dart; `http` chỉ dùng cho SSE (`mobile/lib/api.dart:127-128`) | Hai thư viện HTTP song song, nên ghi lý do |
| flutter\_riverpod | 3.4.3 | MIT \~ | pub.dev không gắn tag web, trong khi có bản Flutter web (`mobile/Dockerfile:21`) | Cần kiểm web (CHƯA XÁC MINH) |
| shadcn\_ui | 0.59.0 (pin) | MIT \~ | Thuần Dart | Bản 0.x dễ có thay đổi phá vỡ; mới nhất 0.61.2 |
| lucide\_icons\_flutter | 3.1.25 (pin) | MIT \~ | Font icon | Lên bản 4 phải đổi tên icon |
| video\_player, audioplayers, file\_picker, share\_plus, web\_socket\_channel, qr\_flutter, mime, flutter\_svg, cupertino\_icons | — | BSD-3 hoặc MIT | Phần lớn thuần Dart; video\_player không chạy Windows/Linux | Không thấy rủi ro riêng |

Ngoài ra: pubspec ghi `sdk: ^3.11.0` (`mobile/pubspec.yaml:22`) nhưng lock đòi Dart ≥3.13 và Flutter ≥3.44 (`mobile/pubspec.lock:1366-1367`). Mục dependency trong `docs/05-clients/MOBILE_FLUTTER.md:57` đã cũ, thiếu 10 package.

### Package suy ra từ yêu cầu (ĐỀ XUẤT, chưa có trong pubspec)

| Ứng viên | Suy ra từ | Giấy phép | Ảnh hưởng build | Cách làm không cần package |
| --- | --- | --- | --- | --- |
| go\_router | ARC-005 typed routes | BSD-3 | Đổi điều hướng toàn app (47 lời gọi `Navigator.push/of`) | Navigator 2.0 có sẵn trong SDK |
| app\_links | ARC-005 deep link | Apache-2.0 | Thêm intent-filter, Associated Domains | Deep link mặc định của Flutter |
| drift / sqflite | ARC-006 lưu cục bộ | MIT / BSD-2 | SQLite native, codegen; sqflite không có web | Cần ADR riêng |
| connectivity\_plus | ARC-007 offline | BSD-3 | Có native | Suy ra mất mạng từ lỗi request |
| livekit\_client | ARC-009 call | Apache-2.0 | WebRTC native, nặng, cần foreground service | Không có |
| sentry\_flutter / firebase\_crashlytics | ARC-017 | MIT / BSD-3 | SDK native, dữ liệu ra bên thứ ba | Log có cấu trúc gửi về backend |
| alchemist | ARC-018 golden | MIT | Chỉ dev | `matchesGoldenFile` có sẵn |
| intl / flutter\_localizations | ARC-016 | BSD-3 / SDK | Đã có dạng transitive (`pubspec.lock:337,552`) | Khai báo direct, không thêm gì mới |
| package\_info\_plus | P1-5 min version | BSD-3 | Có native | Truyền `--dart-define=APP_VERSION` |

**Điều kiện duyệt đề xuất:** mỗi package một ADR (license đúng bản lock, quyền manifest/Info.plist), đo kích thước APK/IPA/web trước và sau, chạy `flutter pub get --enforce-lockfile`, owner pubspec ký duyệt.

## SOCCO-255: Ma trận app/API cũ–mới

API chưa có version và backend không kiểm tra phiên bản client nào, nên khi phát hành store sẽ không ép được bản cũ cập nhật. Không bật cờ, không đổi phiên bản tối thiểu.

### Hiện trạng (ĐÃ XÁC MINH)

- Mọi route dùng tiền tố `/api/...`, không có `/api/v1`; bảng route gateway viết tay (`backend/cmd/gateway/main.go:57-93`). OpenAPI chỉ ghi `info.version 0.2.0` cho tài liệu.
- Grep `X-App-Version|MinVersion|Sunset|Deprecation|/api/v[0-9]` trong `backend/**/*.go`: 0 kết quả. Mobile chỉ gửi `Authorization` và `Idempotency-Key` (`mobile/lib/api.dart:520-525`).
- Cờ tính năng đều là cờ lúc build: mobile `bool.fromEnvironment` (`mobile/lib/api.dart:102-106`), web `VITE_FEED_CREATE_*`. Muốn tắt tính năng phải build lại client.
- Backend dùng `DisallowUnknownFields` ở 42 chỗ (ví dụ `backend/cmd/auth/main.go:155`): client mới gửi thêm trường lên server cũ sẽ bị 400.
- SSE `GET /api/events` không có version payload. Mobile bỏ qua frame lạ và đồng bộ lại khi nối lại (`mobile/lib/api.dart:716-731`), nhưng không xử lý `session-revoked` như web.
- Migration chỉ có chiều tiến (33 file, không có file down). Baseline dừng ở `028_travel_passport.sql`, main đã tới 034 trở lên.
- Cửa sổ xoay bí mật `*_PREVIOUS_UNTIL` (`backend/internal/authx/rotation.go:34-45`) chỉ có trên `refactor/solid`.

### Ma trận client

| Client | Phiên bản | Cách gọi API | Phiên bản tối thiểu | Cập nhật | Rủi ro khi API đổi |
| --- | --- | --- | --- | --- | --- |
| Flutter Android/iOS | `1.0.0+1` (`mobile/pubspec.yaml:19`) | `--dart-define=API_URL`, mặc định host production, bắt buộc HTTPS (`mobile/lib/api.dart:120-146`) | Không có | Chưa phát hành store | Cao khi phát hành: bản cũ không ép được |
| Flutter Web | `1.0.0+1` | `flutter build web --dart-define` (`mobile/Dockerfile:21-24`) | Không có | `index.html` gửi `no-cache` | Thấp: deploy lại là có bản mới |
| React PWA | `0.1.0` (`frontend/package.json:4`) | `VITE_API_URL` hoặc proxy | Không có | Service worker kiểm mỗi 60 giây, người dùng phải bấm áp dụng (`frontend/src/features/pwa/lib/pwa-updates.ts:53,60-63`) | Trung bình: tab mở lâu chạy bản cũ |
| Electron | `0.1.0` (`desktop/package.json:4`) | Bundle đóng gói sẵn, API cố định (`desktop/src/main.cjs:31-32`) | Không có | Không có auto-update, `publish: null` | Cao: bản đã cài bị đóng băng |

| Mảng API | Ghi chú |
| --- | --- |
| auth `/api/auth/*` | JSON chặt |
| chat `/api/conversations`, `/api/messages`, `/api/events` | SSE không có version |
| call `/api/calls/*` + WebSocket | Mobile chỉ dùng phiên dịch/dịch, không dùng LiveKit |
| feed `/api/posts`, `/api/stories`, `/api/feed/*` | Idempotency nằm dưới cờ, đang tắt |
| travel `/api/feed/travel/*` (`backend/cmd/feed/travel_routes.go:21-26`) | Ở c8dd8a2c không client nào gọi; trên main có client gọi (xem SOCCO-287) |

### Cách ngừng hỗ trợ và rollback (ĐỀ XUẤT, chưa làm)

1. Client gửi `X-Client-Platform` và `X-Client-Version`. Backend lúc đầu chỉ ghi log để đo còn bao nhiêu bản cũ, không chặn.
2. Endpoint công khai `GET /api/client-config` trả `minSupported`, `recommended` và kill switch theo tính năng. Mobile store chặn cứng, Electron hiện link tải, PWA tự áp dụng bản mới.
3. API chỉ đổi theo hướng mở rộng. Đổi phá vỡ thì làm route song song kèm header `Deprecation`/`Sunset`, giữ ít nhất N bản phát hành. Với endpoint `DisallowUnknownFields`, server lên trước client.
4. Rollback backend chỉ an toàn khi migration theo kiểu mở rộng rồi mới thu hẹp. Dùng mẫu `*_PREVIOUS_UNTIL` cho các cửa sổ chuyển tiếp khác.
5. Thêm trường `v` vào payload SSE/WS; client bỏ qua `type` lạ như mobile đang làm.

## SOCCO-256: Tuổi, vị trí, xóa và xuất dữ liệu

Chưa có cổng tuổi, chưa có xóa tài khoản và chưa có xuất dữ liệu ở cả mobile, web lẫn backend; vị trí bài đăng công khai đang được lưu và trả về ở độ chính xác cao. Bảng chỉ so với yêu cầu của chính dự án (MASTER.md:215-216, P1-6, OPS-OPEN-05); không dùng dữ liệu thật và không kết luận thay pháp chế.

| Hạng mục | Hiện trạng | Bằng chứng | Khoảng trống so với yêu cầu dự án | Cần ai quyết |
| --- | --- | --- | --- | --- |
| Ngày sinh, cổng tuổi | Không có. Đăng ký chỉ nhận email, username, displayName, password | ĐÃ XÁC MINH `backend/cmd/auth/main.go:174-203`; grep \`birth | dob | min\_age |
| Người dùng chưa đủ tuổi | Không có cờ, giới hạn hay luồng phụ huynh | ĐÃ XÁC MINH (cùng lệnh grep) | Thiếu hẳn | Sản phẩm, pháp chế |
| Companion | Chỉ có cờ `looking_for_companion` gắn với chuyến đi hiện tại; không matching, không kiểm tuổi | ĐÃ XÁC MINH `backend/cmd/feed/travel_passport.go:319,361`, migration `028_travel_passport.sql` | TRV-007/008 chưa có ràng buộc an toàn nào | Sản phẩm, pháp chế |
| Vị trí: Quanh đây | Lưu tọa độ đầy đủ vào Redis GEO; trạng thái active 15 phút nhưng cache giữ 7 ngày và người khác vẫn tìm thấy trong 7 ngày đó; có DELETE để thu hồi ngay | ĐÃ XÁC MINH `backend/cmd/chat/nearby.go:18-19,24-26,141-142,196-233`; mobile `mobile/lib/discover_screen.dart:99-101`; Redis bật AOF (`docker-compose.yml:18-20`) | Chỉ trạng thái active có thời hạn; tọa độ không bị làm tròn trước khi lưu. Khả năng suy vị trí từ khoảng cách 0,1 km: CHƯA XÁC MINH | Sản phẩm (thời hạn), kỹ thuật |
| Vị trí: bài công khai | Bài công khai bắt buộc gửi vị trí hiện tại (lat, lon, accuracy); lưu không hạn trong `posts.publish_location` và trả nguyên trong feed; check-in ghi `[map:lat,lng]` 6 chữ số thập phân | ĐÃ XÁC MINH `backend/cmd/feed/post_location.go:11-38`, `backend/cmd/feed/manage.go:164-171`, `backend/internal/database/schema.sql:236` | Trái với “không công khai tọa độ chính xác” (MASTER.md:215); không có thời hạn lưu | Sản phẩm, pháp chế, kỹ thuật |
| Vị trí: Passport, check-in | Check-in suy ra từ bài có vị trí; có chế độ private/counts/details; xóa chuyến đi cascade | ĐÃ XÁC MINH `backend/cmd/feed/travel_checkin.go:14-43`, `travel_routes.go:17-27` | Không có thời hạn; chưa có bước đề xuất rồi xác nhận (TRV-003) | Sản phẩm |
| Chia sẻ vị trí trực tiếp, trusted contacts | Không có backend; công tắc trên mobile luôn tắt và chỉ báo “sắp có”; bản đồ có chuỗi tĩnh “Đang bật chia sẻ vị trí · 6 bạn chung” | ĐÃ XÁC MINH `mobile/lib/profile_screen.dart:1443-1450`, `mobile/lib/soco_map_view.dart:549` | Chưa làm; chuỗi tĩnh dễ khiến người dùng hiểu nhầm là đang chia sẻ | Sản phẩm |
| Xin quyền vị trí đúng ngữ cảnh | Web xin quyền ngay ở onboarding; iOS chỉ có When In Use, mô tả chỉ nói “nearby” | ĐÃ XÁC MINH `frontend/src/features/auth/components/AuthSetup.tsx:28-34`, `mobile/ios/Runner/Info.plist:21-22` | Lệch “consent đúng ngữ cảnh” (MASTER.md:216) | Sản phẩm, kỹ thuật |
| Xóa tài khoản | Không có endpoint, không có UI. Auth chỉ có register, login, refresh, logout, sessions, e2ee, me | ĐÃ XÁC MINH `backend/cmd/auth/main.go:107-130`; grep ở c8dd8a2c và main: 0 kết quả | Thiếu hẳn | Sản phẩm, pháp chế, kỹ thuật |
| Phạm vi cascade nếu xóa user | Phần lớn khóa ngoại `ON DELETE CASCADE`; `market_orders.seller_id` để NO ACTION nên sẽ chặn xóa người từng bán | ĐÃ XÁC MINH `backend/internal/database/schema.sql:459` | Cần quyết giữ hay ẩn danh giao dịch, report, tin nhóm; xóa row không xóa media S3/R2 (`docs/06-security/MEDIA_ACCESS_CONTROL.md:37,67`) | Pháp chế, kỹ thuật |
| Backup | Chưa có chính sách giữ backup; khôi phục NOT RUN | ĐÃ XÁC MINH `docs/08-operations/MAINTENANCE_AND_RETIREMENT.md:55,91,95` | Không có quy trình xóa khỏi backup | Kỹ thuật, sản phẩm, pháp chế |
| Xuất dữ liệu | Không có endpoint, không có UI | ĐÃ XÁC MINH (grep route backend, frontend, mobile) | Thiếu hẳn | Sản phẩm, pháp chế |
| Lịch sử phiên dịch trên máy | Lưu tối đa 10 bản trong secure storage theo userId, chỉ khi người dùng bấm Lưu | ĐÃ XÁC MINH `mobile/lib/features/interpretation/presentation/interpretation_screen.dart:123-125,537-541` | Chưa có chính sách giữ/xóa | Sản phẩm |

## SOCCO-267: Đối chiếu môi trường

Trong repo chỉ có cấu hình cho dev (máy local và Railway dev) và production; QA, staging, alpha, beta, RC chỉ được nhắc trong tài liệu. Không workflow nào có bước deploy hay khai báo `environment:` (ĐÃ XÁC MINH bằng `git grep "environment:\|deploy" origin/main -- .github`). Không đổi gì về deploy.

| Môi trường | Cấu hình tìm thấy | Host được nhắc | CI/CD | Trạng thái | Chưa xác minh |
| --- | --- | --- | --- | --- | --- |
| dev (máy local) | `docker-compose.yml:2-80`, `Makefile:24`, `backend-run.sh:7-11`, `frontend/vite.config.ts:39` | localhost; nhưng build frontend trong compose mặc định gọi `VITE_API_URL` = host production (`docker-compose.yml:73`, `Dockerfile.frontend:3`) | Không | CÓ CẤU HÌNH | Comment ở `docker-compose.yml:71-72` nói là cố ý; cần xác nhận host đó có phải production không |
| dev (Railway) | `mobile/RAILWAY.md:25-48`: service `chatnet-flutter-web-preview`, environment `dev`, lệnh `railway up` chạy tay | chatnet-dev.up.railway.app, chat-net.up.railway.app, chatnet-flutter-web-preview-dev.up.railway.app | Không có job deploy | CHỈ NHẮC TRONG TÀI LIỆU | Service còn chạy không, DB riêng hay dùng chung production, SHA đang chạy |
| nhánh `dev` | `web-pwa-ci.yml:3-13`, `mobile-policy-ci.yml:3-8`, `desktop-foundation-ci.yml:3-8` (đọc trên main) | — | Chỉ có job kiểm tra | CÓ CẤU HÌNH CI | Nhánh `dev` có gắn với Railway dev không |
| QA | `mobile/lib/demo/qa_preview_main.dart:8-21`: chỉ chạy debug, API loopback 127.0.0.1; tài liệu nhắc tài khoản và bucket QA (`docs/08-operations/ENVIRONMENT_CONFIGURATION.md:19-20`) | 127.0.0.1 | Không | QA preview cục bộ: CÓ CẤU HÌNH; QA dùng chung: CHỈ NHẮC TRONG TÀI LIỆU | Có DB, bucket, LiveKit riêng cho QA không |
| staging | Chỉ trong `docs/08-operations/RELEASE_MANAGEMENT.md:17,24`, `DEPLOYMENT_AND_OPERATIONS.md:27` | Không | Không | CHỈ NHẮC TRONG TÀI LIỆU | Toàn bộ |
| alpha | MASTER.md REL-017, gate S11 | Không | Không | CHỈ NHẮC TRONG TÀI LIỆU | Toàn bộ |
| beta | MASTER.md REL-015, REL-017 | Không | Không có TestFlight hay Play internal track | CHỈ NHẮC TRONG TÀI LIỆU | Toàn bộ |
| RC | MASTER.md REL-017; desktop chỉ build bản nội bộ `--publish never` (`desktop-foundation-ci.yml:78-86`) | Không | Job desktop không upload | CHỈ NHẮC TRONG TÀI LIỆU | Toàn bộ |
| production | `mobile/RAILWAY.md:50-72` (service `chatnet-flutter-web`, autodeploy từ main khi được duyệt), `mobile/lib/api.dart:120-127` (mặc định API\_URL là host production), `desktop/src/auth-broker.cjs` | api-chat.codelocal.cloud, chat.codelocal.cloud | `flutter-web-ci.yml` chỉ “Build production image (no deployment)” | Cấu hình: CÓ; pipeline deploy: KHÔNG THẤY trong repo | SHA đang chạy, health, cách rollback, cơ chế “controlled production” |

**Build mobile (ĐÃ XÁC MINH):** Android chỉ có `buildTypes.release` và bản này ký bằng debug key (`mobile/android/app/build.gradle.kts:19-31`), không có flavor. iOS chỉ có scheme `Runner` với Debug/Profile/Release. Build không truyền `--dart-define` sẽ trỏ thẳng vào production.

Phần cấu hình nằm trên Railway (danh sách service, environment, SHA, healthcheck) ngoài tầm đọc từ repo, nên CHƯA XÁC MINH.

## SOCCO-272: Sơ đồ điều hướng hiện tại

App chỉ có một route: `HomeShell` giữ 5 tab trong `IndexedStack`, màn con mở bằng `Navigator.push`, sheet hoặc dialog; không có router, deep link hay push notification. Thanh tab trong code là Tin nhắn, Bạn bè, Bảng tin, Chợ, Cá nhân (`mobile/lib/presentation/soco_bottom_navigation.dart:33-48`), khác IA-001 (Chat, Danh bạ, Khám phá, Bảng tin, Cá nhân). Mục này chỉ ghi nhận để đối chiếu, không đề xuất đổi thứ tự tab. Main giữ cùng thứ tự.

Sơ đồ điều hướng dạng Mermaid: [SO_DO.md, mục SOCCO-272](SO_DO.md#socco-272-điều-hướng-hiện-tại).

Mọi màn nằm dưới một route duy nhất; Quanh đây (viền đứt) là tab thứ sáu chỉ mở được từ nút la bàn hoặc FAB.

### Phát hiện (ĐÃ XÁC MINH, hành vi lúc chạy NOT RUN)

- **Điểm vào:** `mobile/lib/main.dart:6-10` khôi phục session rồi chọn `AuthScreen` hoặc `HomeShell` (`mobile/lib/app.dart:157-167`). Màn đăng nhập của bản production có nút Demo chuyển sang `DemoApi` (`mobile/lib/app.dart:150,161`). Ba điểm vào fixture: `demo/preview_main.dart`, `demo/qa_preview_main.dart` (debug, API 127.0.0.1), `demo/preview_hub_main.dart` (chỉ web).
- **Khám phá (“Quanh đây”)** là tab thứ 6 trong enum (`mobile/lib/presentation/mobile_shell_state.dart:5`) nhưng không có trên thanh tab; vào qua nút la bàn ở header (`mobile/lib/home_shell.dart:697-700`) hoặc FAB phiên dịch (`home_shell.dart:1276-1294`).
- **Giữ trạng thái:** tab giữ nguyên nhờ `IndexedStack`, nhưng rời tab Chat hoặc chọn lại tab Chat sẽ đóng hội thoại đang mở (`mobile/lib/home_shell.dart:290`, `mobile_shell_state.dart:40-47`), và ô tìm kiếm bị xóa mỗi lần đổi tab (`home_shell.dart:284-291`). Hai điểm này lệch IA-006.
- **Quay lại:** vuốt mép chỉ có cho hội thoại ở màn ≤760px (`mobile/lib/chat_screen.dart:4392-4401`). `HomeShell` và `ChatScreen` không có `PopScope`, nên nút Back Android khi đang mở hội thoại, đang ở Quanh đây hay ở subtab Bạn bè nhiều khả năng thoát app (CHƯA XÁC MINH trên máy).
- **Deep link:** không có. Manifest chỉ có MAIN/LAUNCHER (`mobile/android/app/src/main/AndroidManifest.xml:28-31`), `Info.plist` không có `CFBundleURLTypes`. Hàm `feedPostLinkFromUri` (`mobile/lib/feed_post_links.dart:65`) không được gọi ở đâu.
- **Hết phiên:** chỉ thử refresh một lần khi gặp 401 (`mobile/lib/api.dart:264-273`); không thấy đường tự về màn đăng nhập khi refresh hỏng.

| Màn/luồng | Điểm vào | Quay lại | Mất mạng | Từ chối quyền | Bằng chứng |
| --- | --- | --- | --- | --- | --- |
| Đăng nhập, khôi phục phiên | `main` → restore | — | Không đăng nhập được | — | `mobile/lib/app.dart:157-167` |
| Tin nhắn → hội thoại | Tab 1, sheet thông báo, tìm kiếm | Vuốt mép hoặc nút back; Back Android CHƯA XÁC MINH | Hàng chờ tin đi, gửi lại mỗi 5 giây | Mic tin thoại báo lỗi | `mobile/lib/data/chat_local_state.dart:178` |
| Gọi điện | Header hội thoại, Bạn bè | Đóng dialog | — | Không xin quyền vì gọi thật chưa có | `mobile/lib/call_surface.dart:15-26` |
| Bạn bè (6 subtab) | Tab 2, menu Thêm | Chọn subtab khác | Lỗi kèm Thử lại | — | `mobile/lib/contacts_screen.dart:856-863` |
| Bảng tin | Tab 3 | Đóng dialog, pop | Giữ bản rollback | Vị trí khi đăng bài báo lỗi | `mobile/lib/feed_screen.dart:809,1539-1545` |
| Chợ | Tab 4 | pop | CHƯA XÁC MINH | — | `soco_bottom_navigation.dart:42` |
| Cá nhân | Tab 5 | pop | CHƯA XÁC MINH | Camera QR báo `qr.cameraDenied` | `mobile/lib/profile_qr.dart:88-94` |
| Quanh đây, bản đồ | La bàn header, FAB | Nút explore-back về tab trước, pop | CHƯA XÁC MINH | Vị trí báo lỗi rõ | `mobile/lib/discover_screen.dart:86-97` |

Không có package theo dõi kết nối và không có banner mất mạng toàn cục. App không xin quyền thông báo hay danh bạ.

**ĐỀ XUẤT (không đổi thứ tự tab):** xử lý Back Android ở cấp shell (đóng hội thoại, về tab trước rồi mới thoát); giữ hội thoại đang mở khi đổi tab; đưa người dùng về màn đăng nhập khi refresh hỏng. Deep link và typed route (ARC-005) cần quyết định phạm vi và duyệt package trước.

## SOCCO-280: PD-001 đến PD-004

Bốn mục PD mới “chốt ở mức yêu cầu cấp cao” trong MASTER.md, chưa được ghi vào sổ duyệt, và PD-004 đang mâu thuẫn với SRS cùng quy tắc repo. Bằng chứng chung (ĐÃ XÁC MINH):

- MASTER.md:3 ghi “yêu cầu cấp cao đã chốt; kế hoạch chờ Claude review; chưa phê duyệt triển khai”, baseline `toan-nguyen-dev 293af19` với working tree có thay đổi sẵn.
- `docs/00-governance/APPROVAL_REGISTER.md` không có hàng nào cho SOVO-MOBILE, và mọi cột người duyệt đang trống (dòng 16). `docs/proposals/README.md` cũng chưa liệt kê đề xuất này.
- `CLAUDE-REVIEW-SUMMARY.md:3` tự ghi là bản tóm tắt của ChatGPT, không phải transcript; verdict APPROVE WITH CONDITIONS, chặn S06 trở đi cho tới khi xử lý P0.

| PD | Phạm vi đã nêu | Bằng chứng hiện có | Xung đột hoặc chỗ chưa khớp | Quyết định còn thiếu |
| --- | --- | --- | --- | --- |
| PD-001 | Giao tiếp là trung tâm; gộp nhắn tin, mạng xã hội, AI, du lịch | Code có chat, feed, phiên dịch; backend travel 6 route ở c8dd8a2c và khoảng 41 route ở main; màn Travel mobile chỉ có trên main (SOCCO-287) | `PRODUCT_OVERVIEW.md:15` mô tả sản phẩm là “nhắn tin đa ngôn ngữ và mạng xã hội”, chưa có AI và du lịch | Thứ tự ưu tiên và các đợt phát hành (P0-1); hàng duyệt trong sổ |
| PD-002 | Mọi người, ưu tiên người hay đi du lịch | Không có persona hay nhóm người dùng mục tiêu trong `PRODUCT_OVERVIEW.md` và SRS (grep \`du lịch | travel | persona\`: 0 kết quả) |
| PD-003 | Nâng cấp UI/UX, tính năng, kiến trúc; giữ chức năng, dữ liệu, điều hướng hiện tại | Thanh tab hiện tại là Tin nhắn, Bạn bè, Bảng tin, Chợ, Cá nhân (SOCCO-272) | IA-001 lại ghi Chat, Danh bạ, Khám phá, Bảng tin, Cá nhân, nên “giữ điều hướng hiện tại” và IA-001 không cùng đúng được. Mobile trên main và nhánh FigCraft lệch 199 file; xung đột với SOLID Slice D (P0-2) | Bản nào là “hiện tại” để giữ; thứ tự tab chuẩn; kiểm kê AS-IS (S02) |
| PD-004 | Chỉ thiết kế mobile iOS/Android; không web/desktop; figCraft thay Penpot | Flutter có bản web chạy trên Railway; Android release ký bằng debug key; phát hành store chưa được xác lập (`FEATURE_STATUS_REGISTER.md:42`) | SRS:102 và `AGENTS.md` ghi Phase 1 là Web/PWA, không làm phát hành native khi chưa có yêu cầu rõ. Penpot vẫn là chuẩn đối chiếu ở `FLUTTER_UI_STANDARDS.md:9`, `DESIGN_SYSTEM.md:7`, `UI_SKILL_ORCHESTRATION.md:13,50` | Phát hành store hay thiết kế trước; cập nhật SRS và chuẩn UI sang figCraft; kết quả thử figCraft (S05) và phương án dự phòng |

**ĐỀ XUẤT:** thêm một hàng SOVO-MOBILE-v1 vào sổ duyệt với người duyệt, ngày và điều kiện, sau khi chủ sản phẩm chốt ba điểm mâu thuẫn ở PD-003 và PD-004. Tài liệu này không sửa sổ duyệt.

## SOCCO-284: Chat và Call qua fixture

Luồng tin nhắn chờ gửi đã khớp phần lớn yêu cầu “không hiện đã gửi trước ACK” (MASTER.md:212), nhưng khi server không bao giờ xác nhận thì tin nằm “Đang gửi” mãi. Gọi điện trên mobile chưa chạy với tài khoản thật: chỉ hiện thông báo “Cuộc gọi trên mobile chưa được hỗ trợ.” (`mobile/lib/call_surface.dart:15-20`, main giống). Chỉ đọc code và nội dung test; test NOT RUN.

| Trạng thái | Hành vi hiện tại | Fixture/test | Bằng chứng (ĐÃ XÁC MINH) | Khoảng trống |
| --- | --- | --- | --- | --- |
| Tạo tin đi | Tạo `clientId` 32 ký tự hex; lưu xuống thiết bị rồi mới vào hàng chờ | `chat_local_state_test.dart:39-80` | `mobile/lib/chat_screen.dart:2043-2075`, `mobile/lib/data/chat_local_state.dart:30-36,170-176` | Đạt |
| Chờ, đang gửi | `saving`, `queued`, `sending` cùng hiện “Đang gửi” kèm đồng hồ; gửi lần lượt từng tin | `message_screen_parity_test.dart:70-118` | `chat_screen.dart:6347-6358`, `chat_local_state.dart:178-197` | Không tách “chờ mạng” với “đang gửi” |
| Server xác nhận | Thay bản chờ bằng bản server; ẩn bản chờ khi lịch sử đã có cùng `clientId` | `message_screen_parity_test.dart:107-116` | `chat_local_state.dart:252-270`, `chat_screen.dart:2105-2128` | Tin thường không so `clientId` server trả về (chỉ Story reply có so) |
| Không hiện “Đã gửi” trước ACK | “Đã gửi”, “Đã xem” chỉ cho tin đã rời hàng chờ | như trên | `chat_screen.dart:6355-6358` | Đạt |
| Lỗi vĩnh viễn, thử lại tay | 4xx (trừ 408, 429) thành “Không gửi được”, nút “Thử lại” ≥44px, gửi lại đúng `clientId` | `message_screen_parity_test.dart:120-170`, `pending_message_delivery_test.dart` | `chat_local_state.dart:157-168,276-290` | Đạt |
| Lỗi tạm, mất mạng | Về `queued`, thử lại mỗi 5 giây, khi mở lại app và khi realtime nối lại | `chat_local_state_test.dart:82-115` | `chat_screen.dart:253-256,443-445,704` | Hẹn giờ tắt trong demo (`chat_screen.dart:442`) |
| Server không bao giờ xác nhận | Request hết giờ sau 30 giây, bị coi là lỗi tạm; tin “Đang gửi” mãi, thử lại không giới hạn, không có nút hủy | Thiếu | `mobile/lib/api.dart:114-116,559-566`, `chat_local_state.dart:278-290` | Thiếu thời hạn, nhãn “chưa xác nhận”, lối thoát và test |
| Chống trùng phía server | Khóa theo (`user_id`, `client_id`) kèm dấu vân tay; khác nội dung trả 409 | — | `backend/cmd/chat/main.go:1211-1215,1281-1290` | Đạt |
| Chuyển tiếp tin | Gửi thẳng, không qua hàng chờ; `clientId` theo thời gian | Thiếu | `chat_screen.dart:2594-2603` | Không lưu offline, không thử lại an toàn |
| Đính kèm: tải lên | Tải ngay khi chọn file; chỉ có vòng quay, không có phần trăm; lỗi chỉ hiện toast và file không được thêm | Thiếu cho đang tải và tải lỗi | `chat_screen.dart:2162-2206`, `api.dart:644-700` | Không hàng chờ tải lên offline, không thử lại từng file |
| Đính kèm: trong ô soạn | Tối đa 10 file, lưu vào bản nháp, xóa từng file | `composer_pending_attachments_figcraft_test.dart` | `chat_screen.dart:7209-7245` | Link ký sẵn hết hạn sau khi mở lại app: CHƯA XÁC MINH |
| Tin thoại: ghi âm | Bắt đầu, dừng, nghe thử, đính kèm, ghi lại, hủy; tối đa 120 giây; chỉ xin quyền mic khi bấm Bắt đầu | `voice_recorder_controls_test.dart:19,64-130` (chỉ widget) | `mobile/lib/presentation/chat_rich_media.dart:590-660` | Thiếu fixture cả luồng ghi, tải, gửi |
| Tin thoại: gửi và phát | Thành file `voice.wav` gửi như đính kèm; phát có Phát/Tạm dừng, không có thanh tiến độ hay thời lượng | `chat_audio_attachment_figcraft_test.dart:7-110` | `chat_screen.dart:7153-7157`, `chat_rich_media.dart:737-790` | Kế thừa khoảng trống của đính kèm |
| Gọi đi (demo) | Màn giả, tự “kết nối” sau 1,2 giây rồi đếm giờ | `mobile/lib/demo.dart` | `call_surface.dart:21-58` | Không có đổ chuông, bận, thất bại |
| Cuộc gọi đến | Không có giao diện | Thiếu | grep `lib` | Thiếu hoàn toàn |
| Lịch sử cuộc gọi | Gọi `/api/calls/history`; phân loại gọi nhỡ, đã từ chối, đã gọi, đã nhận, không kết nối | `call_history_figcraft_test.dart:14-30` (gọi nhỡ) | `mobile/lib/call_history_screen.dart:45-105`, `backend/cmd/call/main.go:415` | Thiếu fixture “đã từ chối”, “không kết nối”; nhãn và chip lọc viết cứng tiếng Việt (`call_history_screen.dart:91-96,479-480`), trái chính sách i18n 5 ngôn ngữ |

Ghi chú thêm (ĐÃ XÁC MINH): `mobile/lib/demo/preview_hub_main.dart:806-818` gọi camera thật khi mở cảnh gọi (không mở trong lần rà này), và có chuỗi lỗi mã hóa ký tự ở dòng 129, 462, 490, 494. Trên main, phần lớn test FigCraft về chờ gửi, âm thanh, lịch sử gọi không còn; chỉ còn `message_screen_parity_test.dart` và `chat_local_state_test.dart`.

## SOCCO-286: Lối vào phiên dịch

Phiên dịch trực tiếp, chế độ đối diện và lịch sử đều vào được từ app thật, qua mục Phiên dịch của Quanh đây; phụ đề trong cuộc gọi thì không có ở cả app thật lẫn fixture. Không thêm route nào.

| Màn | Đường bấm trong app thật | Điểm vào fixture | Dữ liệu | Bằng chứng (ĐÃ XÁC MINH) |
| --- | --- | --- | --- | --- |
| Phiên dịch trực tiếp: Tự động hai chiều (mặc định), Thủ công, Lắng nghe | (a) FAB dịch ở các tab trừ Cá nhân và khi đang mở hội thoại → Quanh đây, mục Phiên dịch; (b) nút la bàn ở header → chip Phiên dịch | Nút Demo ở màn đăng nhập, `preview_main`, `qa_preview_main`, test widget | Thật: Tự động dùng `POST /api/calls/interpretation/session` rồi WebSocket `/api/calls/interpretation/stream`; Thủ công và Lắng nghe dùng `speech_to_text` + `POST /api/translate` + TTS. Demo: bản dịch mẫu, chế độ Tự động sẽ lỗi vì DemoApi không xử lý `interpretation/session` (`mobile/lib/demo.dart:1511`) | `mobile/lib/home_shell.dart:1276-1294`, `mobile/lib/explore_screen.dart:918-928`, `mobile/lib/features/interpretation/data/ambient_live.dart:46-96` |
| Đối diện (“Đối mặt”) | Trong màn trên → nút Đối mặt, mở dialog toàn màn hình; bị tắt ở chế độ Lắng nghe | Như trên | Dùng chung dữ liệu của phiên | `mobile/lib/features/interpretation/presentation/interpretation_screen.dart:1275,2138-2142` |
| Lịch sử phiên dịch | Trong màn trên → nút Lịch sử; chỉ ghi khi bấm Lưu | Như trên | Chỉ trên máy, 10 bản ghi, khác với lịch sử cuộc gọi | `interpretation_screen.dart:537-646,2225-2235` |
| Cài đặt dịch cuộc gọi | Tab Bạn bè → menu Thêm → Dịch AI | `call_translation_settings_figcraft_test` | Danh mục ngôn ngữ từ `GET /api/calls/translation/languages`; 3 lựa chọn chỉ lưu trên máy và không nơi nào đọc lại | `mobile/lib/contacts_screen.dart:641-650,985-988`, `mobile/lib/call_translation_settings_screen.dart:29-33,82` |
| Phụ đề trong cuộc gọi | Không có | Dialog gọi demo, không có phụ đề | — | `mobile/lib/call_surface.dart:15-26` |

**Khác biệt với main (ĐÃ XÁC MINH):** main mở phiên dịch bằng dialog toàn màn hình phủ lên trang hiện tại (`showLiveInterpretation`, `features/interpretation/presentation/live_interpretation.dart:4-29`), còn Quanh đây ở main để trống phần nội dung mục này (`explore_screen.dart:900`). Hai nhánh có hai mô hình lối vào khác nhau, khi gộp phải chọn một.

**Khoảng trống:** AI-002 ghi push-to-talk nhưng code chỉ có bấm để nói từng lượt (nút Bạn và Đối phương). Từ chối mic ở chế độ Tự động chỉ báo lỗi chung `calls.ambientAutoError` (`ambient_live.dart:64-66`). Nút Demo trong bản production cho phép vào dữ liệu fixture.

## SOCCO-287: Kiểm kê Travel, Passport, hành trình, offline

Ở c8dd8a2c, mobile chưa có màn Travel, Passport hay hành trình nào; các màn này chỉ có trên main (PR #536, 20/12) và đều lấy dữ liệu thật từ API. Travel Mode, companion, offline pack không có ở cả hai nhánh (grep `travel.?mode|offline.?pack|companion` trong `mobile/lib`: 0 kết quả). Không bật Travel Mode hay vị trí.

Backend: 6 route travel ở c8dd8a2c (`backend/cmd/feed/travel_routes.go:21-26`); khoảng 41 route ở main (`travel_routes.go:22-62`), gồm journal, recap, thành viên, lời mời, memories, wishes, check-in, tổng kết năm, collections, stages. Tất cả cần đăng nhập.

| Màn | c8dd8a2c | main | Nguồn dữ liệu | Mất mạng | Bằng chứng (ĐÃ XÁC MINH, @main nếu không ghi khác) |
| --- | --- | --- | --- | --- | --- |
| Lối vào “Hành trình du lịch” trong cài đặt hồ sơ | Không | Có | — | — | `profile_screen.dart:1288-1304`; mở `TravelScreen` không truyền `onCheckIn` nên nút check-in bị ẩn |
| JourneyPage, 10 tab (Tổng quan, Bản đồ, Chuyến đi, Bộ sưu tập, Kỷ niệm, Nhật ký, Huy hiệu, Năm, Lời mời, Thẻ) | Không | Có | THẬT: passport, bài của tôi, memories, journal, annual, trips, catalog | Không cache; lỗi thì rỗng | `features/profile/presentation/journey_page.dart:10-21,68-95`, `journey_data.dart:138-186` |
| Chế độ hiển thị Passport | Không | Có | THẬT `PUT me/settings` | Không | `journey_page.dart:113-135` |
| Bản đồ hành trình | Không | Có | THẬT: tọa độ từ check-in trong bài, không gọi GPS; nền OSM | Nền bản đồ cần mạng | `journey_visuals.dart:209-230` |
| Danh sách, tạo, sửa chuyến đi | Không | Có | THẬT `passports/{u}/trips`, `PUT me/trips/{id}` | Bản nháp tạo chuyến lưu trên máy; danh sách không cache | `travel_screen.dart:56-64,104-152,746-775` |
| Chi tiết chuyến, chặng, thành viên, chia sẻ | Không | Có | THẬT | Không | `travel_trip_views.dart:633-701,1205-1245` |
| Ảnh bìa chuyến | Không | Có | Ảnh mẫu đóng gói trong app, hoặc ảnh tải lên | Ảnh mẫu dùng được offline | `trip_cover_art.dart:7,564` |
| Bộ sưu tập | Không | Có | THẬT | Có cache tối đa 100 dòng, chỉ dùng khi lỗi mạng, hiện nhãn offline | `travel_screen.dart:192-257,514` |
| Check-in khi đăng bài | Có | Có | THẬT, lưu trong bài; xin GPS khi người dùng chọn | — | `mobile/lib/post_map_picker.dart:49-57` (c8dd8a2c) |
| Bản đồ Khám phá | Có | Có | Ghim trên bản đồ là MOCK, chỉ hiện trong demo; tài khoản thật không có ghim | Nền bản đồ cần mạng | `mobile/lib/soco_map_view.dart:88-107,160-167` (c8dd8a2c) |
| Địa điểm gần đây | Có | Có | API công khai Overpass; demo dùng `demoNearbyPlaces` | Không | `mobile/lib/nearby_places.dart:87-88` |
| Hành trình giao hàng của Chợ | Có | Có | CHƯA RÕ, nhiều khả năng là mock: chuỗi cố định “Shipper cách bạn 1,2 km” | — | `mobile/lib/market_screen.dart:1100-1104` |

**Fixture:** DemoApi trên main không có dữ liệu travel, các đường dẫn travel rơi vào lỗi “cần đăng nhập tài khoản thật”, nên QA bằng preview không xem được màn Travel. Fixture duy nhất là `_JourneyApi` trong `mobile/test/journey_page_test.dart` (@main).

**Khoảng trống:** lối vào Travel đang nằm trong cài đặt hồ sơ, chưa phải Travel Mode (TRV-001, UX-001); offline (TRV-017) chỉ có cho Bộ sưu tập; companion, saved places, chi phí, an toàn (TRV-007, 011, 013, 015) chưa có ở client lẫn backend; độ phủ 5 ngôn ngữ cho nhãn 10 tab CHƯA XÁC MINH.

## SOCCO-288: Ranh giới module Flutter

Khoảng 65% code mobile (40.878 / 62.567 dòng, 39 file) vẫn nằm ở gốc `mobile/lib/`, và ở mức module có năm vòng phụ thuộc; công cụ kiểm tra kiến trúc hiện có không bắt được các vòng này. Chưa refactor gì. Số liệu đo bằng script phân tích `import`/`export`/`part` trên 138 file ở c8dd8a2c (481 cạnh).

### Module hiện có (ĐÃ XÁC MINH)

| Module | File | Dòng | Ghi chú |
| --- | --- | --- | --- |
| Gốc `lib/*.dart` | 39 | 40.878 | `chat_screen.dart` 7.447, `feed_screen.dart` 3.182, `market_screen.dart` 2.780, `contacts_screen.dart` 2.268 |
| `presentation/` | 29 | 7.738 | Widget của nhiều feature trộn chung |
| `features/interpretation` | 5 | 3.546 | `data/`, `presentation/` |
| `models/` | 12 | 2.098 |  |
| `features/chat` | 18 | 1.997 |  |
| `features/feed` | 10 | 1.782 |  |
| `demo/` | 3 | 1.168 |  |
| `core/` | 12 | 1.039 | Chỉ có `i18n`, `theme`, `widgets` |
| `data/` | 3 | 872 |  |
| `features/search`, `settings`, `profile`, `media` | 6 | 1.030 |  |
| `state/` | 1 | 422 | `app_providers.dart` |

Không feature nào có tầng `domain/`. Riverpod có ở 12 file, `StatefulWidget` ở 52 file, nên ARC-002 và ARC-003 mới làm một phần nhỏ. `FLUTTER_STRUCTURE.md` §6.3 còn ghi `chat_screen.dart` 6.127 dòng, đã cũ.

### Phụ thuộc chéo vi phạm (ĐÃ XÁC MINH)

Đồ thị phụ thuộc đầy đủ dạng Mermaid: [SO_DO.md, mục SOCCO-288](SO_DO.md#socco-288-phụ-thuộc-giữa-module).

Mỗi nhãn ghi số cạnh import theo chiều trái sang phải rồi chiều ngược lại (với cặp dưới: hạ tầng → core 3, core → hạ tầng 5); bảng dưới đây liệt kê các vi phạm còn lại.

| Vi phạm | Số cạnh | Ví dụ |
| --- | --- | --- |
| `core/` import ngược lên gốc (core phải là tầng đáy) | 5 | `mobile/lib/core/theme/dark_mode.dart:3` → `api.dart`; `core/widgets/profile_trust_shop_strip.dart:3-4` → `localization.dart`, `theme.dart` |
| Feature import màn ở gốc, trong khi gốc import feature 32 lần | 3 | `features/search/presentation/global_search_screen.dart:7` → `market_screen.dart`; `features/feed/presentation/widgets/feed_post_media.dart:7` → `media_viewer.dart` |
| Vòng `presentation/` ↔ features | 5 + 4 | `presentation/chat_information_sheet.dart:9` → `features/chat`; `features/chat/presentation/widgets/chat_wallpaper_sheet.dart:5` → `presentation/` |
| Vòng `presentation/` ↔ màn gốc | 4 + 28 | `presentation/contact_friend_profile_sheet.dart:4` → `call_surface.dart` |
| Xuyên feature không qua barrel | 1 | `features/profile/presentation/widgets/profile_masthead.dart:4` → file nội bộ của feed |
| UI gọi API trực tiếp, không qua repository | 62 file import `api.dart` | `chat_screen.dart` có khoảng 57 lần `widget.api.request`; `data/chatnet_repositories.dart` chỉ được `state/app_providers.dart` dùng |
| Model phụ thuộc HTTP client | 3 | `models/email_challenge.dart:1` → `api.dart` (kéo theo dio, http, secure storage) |
| Hạ tầng gọi ngược lên data/state | 2 | `api.dart:10` → `data/feed_create_queue.dart`; `widgets.dart:10` → `state/app_providers.dart` |
| Code demo nằm trên đường chạy production | 1 | `app.dart:14` import `demo.dart`, `app.dart:150` dùng `DemoApi()` |

Ở mức file không có vòng (Tarjan SCC không ra thành phần lớn hơn 1 file); các vòng trên chỉ xuất hiện khi gộp theo module. Ngoài ra có 51 cạnh từ features vào `theme`, `widgets`, `localization`, `api` ở gốc, là nợ chuyển tiếp vì các file này chưa xuống `core/`.

### Khoảng trống test kiến trúc (ĐÃ XÁC MINH)

| Hạng mục | Hiện trạng |
| --- | --- |
| `mobile/analysis_options.yaml` | Chỉ `flutter_lints`, không có luật import hay tầng |
| CI | Không chạy `flutter analyze` hay `flutter test`; `flutter-web-ci.yml` chỉ build Docker và smoke test nginx |
| `scripts/mobile-policy-check.mjs` | Chỉ báo lỗi mới so với base; chỉ chạy trên PR/push vào `main`, `dev` (`mobile-policy-ci.yml:4-7`) |
| Rule `presentation-api` | Chỉ bắt `core/api/`, trong khi client thật là `api.dart` ở gốc; quét cả cây ra 0 lỗi, rule không bao giờ báo |
| Rule `core-feature` | Chỉ kiểm core → features, bỏ qua core → gốc (5 cạnh trên không bị báo) |
| Rule `cross-feature`, `model-ui` | Chỉ áp cho file trong `features/`; gốc, `presentation/`, `models/`, `data/`, `state/` không được kiểm |
| `part` / `part of` | Script không đọc (`scripts/mobile-policy-check.mjs:35`); trên `refactor/solid` có 19 `part` nên ranh giới feature chỉ trên danh nghĩa |
| Vòng giữa module, giới hạn kích thước file, demo trong production | Không có kiểm tra nào |

| Nhánh | File | Cạnh | `part` | features → gốc | core → ngoài core |
| --- | --- | --- | --- | --- | --- |
| c8dd8a2c | 138 | 481 | 0 | 51 | 5 |
| refactor/solid `1709fa48` | 168 | 551 | 19 | 62 | 8 |
| main `fc932eb` | 146 | 512 | 2 | 63 | 8 |

**ĐỀ XUẤT (chưa làm):** coi `api.dart` tương đương `core/api` trong script và thêm rule chặn core → gốc; đọc thêm `part`; áp rule cho `presentation/` và gốc; đếm cả cây theo cơ chế chỉ được giảm; thêm `flutter analyze` và `flutter test` vào CI; viết một test kiến trúc bằng Dart thuần, không cần package mới. Sơ đồ phụ thuộc đầy đủ dạng Mermaid nằm trong [SO_DO.md](SO_DO.md#socco-288-phụ-thuộc-giữa-module).

## Quyết định cần chủ sản phẩm chốt

Tám quyết định dưới đây chặn nhiều issue cùng lúc; các câu hỏi nhỏ hơn nằm trong từng mục.

| # | Quyết định | Issue | Ai quyết |
| --- | --- | --- | --- |
| 1 | Thanh tab chuẩn là bản trong code (có Chợ) hay IA-001 (có Khám phá); “điều hướng hiện tại” của PD-003 là bản nào | 272, 280 | Chủ sản phẩm |
| 2 | PD-004 (chỉ mobile, figCraft) so với SRS và AGENTS.md (Phase 1 là Web/PWA, Penpot là chuẩn); phát hành store hay thiết kế trước | 280, 267 | Chủ sản phẩm |
| 3 | Ngưỡng tuổi, phạm vi companion, xóa và xuất tài khoản, thời hạn giữ vị trí, cách hiện vị trí của bài công khai | 256 | Sản phẩm cùng pháp chế |
| 4 | Có thêm header phiên bản client và `client-config` vào backend không; ngưỡng ngừng hỗ trợ; Electron có cần auto-update | 255 | Sản phẩm, kỹ thuật |
| 5 | Dựng QA/staging thật hay dùng Railway dev; có đổi mặc định API\_URL khỏi host production cho bản build dev | 267 | Kỹ thuật, sản phẩm |
| 6 | Duyệt hay không từng package ứng viên (router, lưu cục bộ, LiveKit, crash reporting) và ai giữ ADR dependency | 253 | Chủ repo |
| 7 | Tin không được xác nhận: giới hạn thời gian hoặc số lần thử, nhãn “chưa xác nhận”, cho hủy; phạm vi gọi điện thật trên mobile | 284 | Sản phẩm |
| 8 | Mô hình lối vào phiên dịch: hiển thị trong Quanh đây (nhánh FigCraft) hay dialog phủ (main); giữ hay ẩn nút Demo và màn cài đặt dịch cuộc gọi chưa có nơi dùng | 286, 272 | Sản phẩm |

NOT RUN trong lần rà này: `flutter analyze`, `flutter test`, `node --test scripts/mobile-policy-check.test.mjs`, mọi hành vi trên máy thật, và mọi cấu hình nằm trên Railway.
