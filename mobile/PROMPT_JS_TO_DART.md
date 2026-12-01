# ChatNet — Chỉ thị thực thi JS/TS → Dart/Flutter

## 1. Vai trò và kích hoạt
AI Agent đọc tài liệu này phải áp dụng trực tiếp các quy tắc sau khi được giao đồng bộ hoặc chuyển đổi tính năng PWA sang Flutter. Không yêu cầu người dùng sao chép prompt, điền mẫu, cung cấp đường dẫn đã có thể tìm trong repo hoặc mô tả lại yêu cầu đã rõ. Tự suy ra phạm vi từ yêu cầu hiện tại, lịch sử nhiệm vụ và mã nguồn. Nếu chỉ được yêu cầu đọc tài liệu mà chưa có tính năng cụ thể, không tự ý chuyển toàn bộ ứng dụng; xác định phạm vi trước khi sửa. Chỉ hỏi khi thiếu quyết định nghiệp vụ quan trọng không thể suy ra an toàn.

Mục tiêu là tương đương hành vi và giao diện quan sát được, không phải dịch từng dòng. PWA mobile đang chạy là chuẩn đối chiếu; mã React/TypeScript, CSS, hợp đồng backend và test là bằng chứng. Không tuyên bố giống 100% khi chưa kiểm chứng.

## 2. Khởi tạo và bảo vệ workspace
- Đọc AGENTS.md và quy định lồng nhau nếu tồn tại. Kiểm tra git status, branch, worktree, commit nguồn và đích. Dùng đúng worktree được giao; không ghi đè thay đổi song song, reset, stash hoặc đổi nhánh ngoài phạm vi.
- Nếu được yêu cầu lấy main mới nhất, fetch/pull theo chính sách repo và tạo nhánh riêng; không tự ý cập nhật nhánh đang làm việc.
- Tìm điểm vào thực tế trong frontend/src/, lần theo route, component, hook, store, API, model, CSS, asset, i18n và test. Tìm đích tương ứng trong mobile/lib/ và mobile/test/. Kiểm tra đường dẫn thực tế trước khi dùng.
- Lập bản đồ nguồn → đích, danh sách hành vi, trạng thái, phụ thuộc, tiêu chí nghiệm thu và baseline. Tự thực hiện kế hoạch, không dừng ở đề xuất.
- Tuân theo docs/engineering/AGENT_FILE_OWNERSHIP.md: mỗi file chỉ một người ghi. Trước khi sửa, kiểm tra worktree và PR đang mở có chạm cùng file không, đặc biệt với file lớn như mobile/lib/chat_screen.dart.

### Môi trường chạy (bắt buộc trước BASELINE)
**Mặc định không phải môi trường test.** Flutter không có `--dart-define=API_URL` sẽ gọi API production (`https://api-chat.codelocal.cloud`). docker-compose.yml cũng build PWA trỏ vào production khi `VITE_API_URL` trống. Không đăng nhập, chạy thử hoặc thao tác ghi dữ liệu trước khi đã trỏ cả hai bên về local hoặc môi trường test được phép.

Ví dụ chạy local (PowerShell, bắt đầu từ gốc repo, mỗi lệnh một terminal):

```powershell
# PWA tại http://localhost:8080, proxy /api về backend local
$env:VITE_API_URL = 'http://localhost:8080'; docker compose up --build

# Flutter web
cd mobile; flutter run -d chrome --dart-define=API_URL=http://localhost:8080 --dart-define=WEB_URL=http://localhost:8080
```

- Trước khi đăng nhập, xác nhận cả hai bên được cấu hình tới đúng host; ngay ở request đầu tiên, kiểm tra tab Network. Biến trong shell hoặc file env có thể ghi đè cấu hình.
- Flutter chỉ chấp nhận `http` với localhost, 127.0.0.1 và 10.0.2.2 (Android emulator); host khác phải dùng HTTPS.
- Cấu hình thêm: docs/08-operations/LOCAL_DEVELOPMENT.md. Không chạy `make reset` hoặc `docker compose down -v` nếu chưa được đồng ý vì sẽ xóa dữ liệu local.

## 3. Quy trình chuyển đổi bắt buộc
1. TRACE: đọc caller, callee, dữ liệu vào/ra, tác dụng phụ, điều kiện render, vòng đời và hợp đồng API. Phân biệt code đang chạy với code chết.
2. BASELINE: tái hiện PWA và Flutter trước sửa bằng cùng dữ liệu (cùng backend local/test và cùng tài khoản test), viewport, locale, trạng thái phiên và thao tác; ghi nhận khác biệt. DemoApi (mobile/lib/demo.dart) là dữ liệu in-memory cho widget test, không phải dữ liệu đối chiếu với PWA. Nếu không chạy được, ghi blocker và tiếp tục phân tích tĩnh.
3. MAP: ánh xạ từng hành vi sang kiến trúc Flutter hiện có; tái sử dụng model, API client, state, router, theme, i18n, widget chung. Không tạo hệ thống song song vô lý.
4. IMPLEMENT: sửa trực tiếp Dart và test liên quan. Tích hợp qua điểm vào thật; không dùng mock hoặc placeholder trong production. Không thay đổi backend/PWA để che sai lệch Flutter. Giữ diff tập trung.
5. VERIFY: chạy kiểm tra ở mục 9; đối chiếu từng tiêu chí với nguồn. Sửa sai lệch rồi chạy lại kiểm tra bị ảnh hưởng.
6. REPORT: ghi bằng chứng, kết quả, sai lệch và blocker. Không commit/push/merge nếu chưa được yêu cầu hoặc chưa được phê duyệt theo chính sách công cụ.

## 4. Ánh xạ ngữ nghĩa JavaScript/TypeScript
| Nguồn | Quy tắc Dart bắt buộc |
|---|---|
| undefined, null, optional property | Phân biệt thiếu khóa với null bằng containsKey khi hợp đồng yêu cầu; không tự đổi giá trị mặc định. |
| truthiness, ||, ??, ?. | Dùng kiểm tra tường minh cho false, 0, chuỗi rỗng, NaN; ?? chỉ thay null. |
| object, interface, union | Model typed, enum/sealed class khi phù hợp; bảo toàn discriminator, field và giá trị unknown theo nguồn. |
| number, BigInt, ID | Bảo toàn precision và kiểu wire; ID chuỗi không ép sang số; kiểm tra giới hạn Flutter web. |
| ===, Object.is, reference equality | Kiểm tra semantics equality, NaN, identity và collection; không mặc định Dart == tương đương. |
| Array.map/filter/reduce/sort | Bảo toàn thứ tự, mutation, comparator, dedup và empty behavior; materialize iterable khi cần. |
| Promise, async/await, Promise.all | Future, Future.wait theo đúng thứ tự, lỗi và concurrency; không giả định Future có thể hủy. |
| event, subscription, timer | Stream/listener/Timer; quản lý đăng ký, hủy và dispose; chống stale response. |
| Date, Intl, JSON | Bảo toàn timezone, epoch seconds/ms, locale, format, absent/null và kiểu serialize. |
| throw, catch, finally | Giữ lỗi nghiệp vụ, cleanup, retry và trạng thái UI; không nuốt lỗi. |
| browser storage, DOM, Web API | Dùng abstraction/plugin hiện có; kiểm tra Android/iOS/web, permission và fallback; không import dart:html vào code đa nền tảng. |

Dùng null safety; hạn chế dynamic, ép kiểu và toán tử ! không có chứng minh. Đối chiếu fixture gồm dữ liệu thiếu, null, rỗng, false, 0, dữ liệu cũ, Unicode và lỗi nếu thuộc hợp đồng. Với JSON tham khảo mobile/lib/models/json_readers.dart nếu còn tồn tại.

## 5. React → Flutter: state và vòng đời
- useState → state owner hiện có; useReducer/store → cơ chế quản lý state hiện có. Không tự thêm framework.
- useEffect → initState/didUpdateWidget/dispose hoặc cơ chế tương ứng; bảo toàn dependency, thời điểm effect, cleanup. Không thực hiện request trong build.
- useMemo/useCallback → chỉ tối ưu khi cần, giữ dependency và identity quan trọng.
- Context/provider → dependency injection hiện có; không tạo singleton giữ dữ liệu phiên ngoài ý muốn.
- controlled input → controller, focus node, validation và dispose; giữ selection, IME, bàn phím, submit và lỗi.
- key/list reconciliation → stable key theo ID; giữ state khi reorder, pagination và chuyển tab.
- Kiểm tra mounted sau await trước khi cập nhật UI; bảo vệ request trùng, race, debounce, throttle, optimistic update, rollback và listener sau logout.
- Giữ đầy đủ loading, empty, success, error, retry, disabled, offline và permission states thực sự có trong nguồn.
- Điều hướng: PWA dùng react-router-dom; Flutter hiện dùng Navigator và state của shell (mobile/lib/home_shell.dart, mobile/lib/presentation/mobile_shell_state.dart). Lập bảng route PWA → màn/state Flutter, gồm tham số URL, Back/Forward của trình duyệt, nút Back hệ thống và deep link. Phần Flutter chưa hỗ trợ thì ghi là sai lệch; không tự thêm package router khi chưa được đồng ý.

## 6. CSS → Flutter: tương đương hình ảnh
Đọc computed style ở breakpoint mobile, cascade, specificity, media query, CSS variable, pseudo-state và token. Không đoán giá trị từ ảnh nếu có mã nguồn. Ghi bảng giá trị CSS hiệu lực → widget/property Dart.

Style của PWA đến từ nhiều lớp, phải xét đủ:
- Utility Tailwind v4 trong className của TSX; token ánh xạ ở frontend/src/styles/tailwind.css (Preflight tắt).
- Token SocCo trong frontend/src/styles/soco-theme.css; quy tắc dùng ở docs/engineering/DESIGN_SYSTEM.md. Phía Flutter đối chiếu mobile/lib/theme.dart.
- CSS cũ trải trên nhiều file. Tìm class/selector trên toàn frontend/src và xét thứ tự import trong frontend/src/main.tsx (cùng specificity và layer thì file nạp sau thắng), kể cả CSS được import từ component.
- Style và animation đặt bằng JavaScript (style.setProperty, classList, đo getBoundingClientRect).

Viewport đối chiếu mobile: 390px, kiểm thêm tối thiểu 320px và màn hình thấp. Khi đọc mã tĩnh chưa chắc chắn, lấy computed style trên trình duyệt làm giá trị quyết định.

| CSS | Flutter |
|---|---|
| flex, gap, align, justify | Row/Column/Flex, SizedBox, alignment; kiểm tra constraints, wrap và shrink |
| grid, responsive | GridView/LayoutBuilder/Wrap theo hành vi thực tế |
| padding, margin, box-sizing | Padding, SizedBox, constraints; tính cả border |
| font, line-height, letter-spacing | TextStyle, font asset, height theo tỷ lệ, kiểm tra baseline và fallback |
| background, alpha, border, radius, shadow | BoxDecoration, Color, Border, BorderRadius, BoxShadow; đối chiếu compositing |
| backdrop-filter: blur | Clip + BackdropFilter/ImageFilter.blur; giữ thứ tự lớp, alpha và phạm vi clip; CSS radius không mặc định bằng sigma Flutter |
| position fixed/sticky, z-index | Stack/Positioned/Overlay/sliver; kiểm tra hit test, scroll và safe area |
| overflow, ellipsis, scroll | Clip, TextOverflow, ScrollView, controller; giữ scroll restoration |
| transition, transform | AnimationController/AnimatedWidget/Transform; giữ duration, curve và reduced-motion nếu có |

Đối chiếu font thật, kích thước logic, DPR, icon/asset, màu, opacity, gradient, bóng, khoảng cách, safe area, bàn phím, orientation, cuộn, touch target, focus, accessibility semantics và gesture. Không dùng kích thước vật lý pixel thay cho logical pixel. Không hardcode theo một ảnh. Chỉ đối chiếu theme sáng (mobile/lib/theme.dart chưa có dark theme; không tự thêm). Kiểm tra locale theo mục 7.1. Chụp PWA và Flutter cùng dữ liệu, viewport, DPR, theme, locale, scroll và trạng thái; ghi sai lệch đo được. Nếu có công cụ, dùng screenshot diff và golden test, không đặt ngưỡng tùy tiện để làm test pass.

## 7. API, dữ liệu, bảo mật và nền tảng
- Giữ endpoint, method, query, header cần thiết, body, content type, status, error mapping, cursor, pagination và thứ tự cập nhật. Dùng API client hiện có; không hardcode token/secret/URL môi trường.
- Giữ session, refresh, logout, auth guard, deep link, retry và idempotency theo hợp đồng. Không gửi lại request ghi dữ liệu nếu nguồn không cho phép.
- Realtime: kiểm tra subscribe/unsubscribe, reconnect, ordering, duplicate event, stale data, unread count và optimistic rollback.
- Storage: bảo toàn key/schema/migration và phạm vi phiên; dùng secure storage phù hợp cho bí mật; không log dữ liệu nhạy cảm.
- Kiểm tra permission, file upload, camera, notification, background và browser limitation nếu liên quan. Không tự xin quyền rộng hoặc thêm dependency khi có giải pháp hiện hữu.
- Không chạy test gây thay đổi dữ liệu production; dùng fixture hoặc môi trường được phép.

### 7.1. Đa ngôn ngữ trên Flutter
Cơ chế hiện tại: chuỗi nguồn tiếng Việt nằm trong uiSourceMessages (mobile/lib/localization.dart), đọc bằng `tr(context, key)`. Người dùng đã đăng nhập nhận bản dịch qua `POST /api/i18n/bundle` (mobile/lib/app.dart). Nếu request lỗi, app giữ tiếng Việt mà không báo. Chế độ demo chỉ có thêm bản tiếng Anh.

- Chuỗi giao diện mới hoặc được sửa phải đi qua `tr()`; không viết cứng trong widget. Code cũ còn nhiều chuỗi viết cứng: không noi theo, không sửa hàng loạt ngoài phạm vi.
- Không đưa dữ liệu người dùng, tên riêng hoặc tên file vào bundle.
- **Giới hạn backend** (backend/cmd/translate/i18n.go): bundle tối đa 160 mục, mỗi key 100 byte, mỗi value 360 byte, tổng key + value 24000 byte, body 32 KB. Vượt giới hạn thì cả bundle bị từ chối và app về tiếng Việt. Đếm lại sau khi thêm chuỗi; nếu sắp vượt, dừng và hỏi, không tự đổi backend.
- Cache server tính theo locale, uiBundleVersion, key và nội dung chuỗi. Đổi uiBundleVersion khi đổi bundle để dễ truy vết; giá trị tối đa 40 byte.
- Kiểm tra đổi ngôn ngữ bằng backend local/test đã cấu hình AI dịch. Nếu chưa cấu hình, ghi BLOCKED; không coi việc hiện tiếng Việt là PASS.
- `npm --prefix frontend run check:i18n` không phải cổng kiểm tra cho code Dart.
- **Chờ chủ repo xác nhận:** AGENTS.md yêu cầu hỗ trợ vi/en/zh/ja/ko bằng catalogue dùng chung có kiểu; chưa rõ áp dụng thế nào cho cơ chế Flutter hiện tại. Không tự dựng hệ thống i18n mới; khi thay đổi có chuỗi giao diện, nêu điểm này trong báo cáo.

## 8. Điểm bắt đầu theo tính năng
Các đường dẫn sau là gợi ý khám phá, phải xác minh tại commit đang dùng.
- Auth: frontend/src/features/auth/components/AuthScreen.tsx, hook useAuthFlow và auth-screen.css; mobile/lib/auth_screen.dart, mobile/test/auth_screen_parity_test.dart. Kiểm tra chuyển chế độ, focus, bàn phím, validation, submit lặp, lỗi, session và điều hướng.
- Bottom navigation: frontend/src/app/navigation/BottomNavigation.tsx (gồm hiệu ứng ô tab trượt điều khiển bằng JavaScript); frontend/src/styles/mobile-nav.css, bottom-nav-glass.css và các file CSS khác có selector liên quan (tìm theo mục 6); mobile/lib/presentation/soco_bottom_navigation.dart. Đọc cascade và lớp blur/alpha thực tế; thử nội dung tương phản cao phía sau, tab active, safe area, scroll cuối danh sách và hit target.
- Model: tìm type, caller, fixture và JSON reader; mobile/test/data_models_test.dart nếu có. So sánh tập khóa, kiểu và giá trị payload.
- Chat/feed/profile: tự lần route, store, API, event, widget và test tương ứng; kiểm tra pagination, realtime, gesture, optimistic update và lỗi theo phạm vi được giao.

## 9. Kiểm thử và cổng chất lượng
Chạy lệnh từ đúng worktree, thư mục mobile cho Flutter. Chọn file/test thực tế đã sửa; không sao chép tên ví dụ một cách máy móc.
- dart format cho file Dart thay đổi; flutter analyze; flutter test với test liên quan. Với widget/service chung, chạy toàn bộ suite nếu khả thi.
- flutter build web --release.
- .github/workflows/flutter-web-ci.yml chỉ build image Docker và smoke-test Nginx; workflow và mobile/Dockerfile không chạy analyze hay test. CI xanh không chứng minh hai bước này đạt; phải tự chạy và báo kết quả.
- Ghi phiên bản `flutter --version` đã dùng và so với FLUTTER_VERSION trong mobile/Dockerfile; nếu khác, nêu trong báo cáo.
- Thêm unit test cho semantics và serialization, widget test cho state/interaction, integration/golden test khi phù hợp. Test phải kiểm tra hành vi chứ không chỉ tồn tại widget.
- Với UI, chạy PWA và Flutter web cùng viewport; Android/iOS nếu có thiết bị và thuộc phạm vi. Kiểm tra i18n Flutter theo mục 7.1.
- Kiểm tra git diff --check, git status, file ngoài phạm vi, regression và dependency mới. Không sửa lỗi không liên quan chỉ để làm xanh toàn bộ suite; phân biệt lỗi baseline bằng bằng chứng.
- Nếu kiểm tra thất bại, tìm nguyên nhân, sửa trong phạm vi và chạy lại. Nếu môi trường thiếu SDK, thiết bị, quyền hoặc dữ liệu, ghi BLOCKED; nếu chưa chạy ghi NOT RUN. Không đánh dấu PASS khi chưa chạy.

## 10. Điều kiện hoàn thành và báo cáo
Chỉ coi tiêu chí đã đạt khi có bằng chứng phù hợp. Mỗi tiêu chí phải có nguồn PWA, đích Flutter, bước tái hiện/fixture, kết quả mong đợi, kết quả thực tế và trạng thái PASS/FAIL/BLOCKED/NOT RUN. Phân biệt parity logic, visual và platform. Báo branch/worktree, commit nguồn, file sửa, lệnh thực tế và kết quả, ảnh đối chiếu nếu có, sai lệch còn lại, quyết định tự chọn và giới hạn kiểm chứng. Không tuyên bố hoàn thành toàn bộ nếu còn tiêu chí bắt buộc chưa xác minh. Không chỉ trả lời bằng kế hoạch hoặc prompt: thực thi nhiệm vụ được giao đến mức công cụ và quyền cho phép.
