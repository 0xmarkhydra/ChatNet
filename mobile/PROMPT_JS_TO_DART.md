# ChatNet — Chỉ thị thực thi JS/TS → Dart/Flutter

## 1. Vai trò và kích hoạt
AI Agent đọc tài liệu này phải áp dụng trực tiếp các quy tắc sau khi được giao đồng bộ hoặc chuyển đổi tính năng PWA sang Flutter. Không yêu cầu người dùng sao chép prompt, điền mẫu, cung cấp đường dẫn đã có thể tìm trong repo hoặc mô tả lại yêu cầu đã rõ. Tự suy ra phạm vi từ yêu cầu hiện tại, lịch sử nhiệm vụ và mã nguồn. Nếu chỉ được yêu cầu đọc tài liệu mà chưa có tính năng cụ thể, không tự ý chuyển toàn bộ ứng dụng; xác định phạm vi trước khi sửa. Chỉ hỏi khi thiếu quyết định nghiệp vụ quan trọng không thể suy ra an toàn.

Mục tiêu là tương đương hành vi và giao diện quan sát được, không phải dịch từng dòng. PWA mobile đang chạy là chuẩn đối chiếu; mã React/TypeScript, CSS, hợp đồng backend và test là bằng chứng. Không tuyên bố giống 100% khi chưa kiểm chứng.

## 2. Khởi tạo và bảo vệ workspace
- Đọc AGENTS.md và quy định lồng nhau nếu tồn tại. Kiểm tra git status, branch, worktree, commit nguồn và đích. Dùng đúng worktree được giao; không ghi đè thay đổi song song, reset, stash hoặc đổi nhánh ngoài phạm vi.
- Nếu được yêu cầu lấy main mới nhất, fetch/pull theo chính sách repo và tạo nhánh riêng; không tự ý cập nhật nhánh đang làm việc.
- Tìm điểm vào thực tế trong frontend/src/, lần theo route, component, hook, store, API, model, CSS, asset, i18n và test. Tìm đích tương ứng trong mobile/lib/ và mobile/test/. Kiểm tra đường dẫn thực tế trước khi dùng.
- Lập bản đồ nguồn → đích, danh sách hành vi, trạng thái, phụ thuộc, tiêu chí nghiệm thu và baseline. Tự thực hiện kế hoạch, không dừng ở đề xuất.

## 3. Quy trình chuyển đổi bắt buộc
1. TRACE: đọc caller, callee, dữ liệu vào/ra, tác dụng phụ, điều kiện render, vòng đời và hợp đồng API. Phân biệt code đang chạy với code chết.
2. BASELINE: tái hiện PWA và Flutter trước sửa bằng cùng fixture, viewport, theme, locale, trạng thái phiên và thao tác; ghi nhận khác biệt. Nếu không chạy được, ghi blocker và tiếp tục phân tích tĩnh.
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

## 6. CSS → Flutter: tương đương hình ảnh
Đọc computed style ở breakpoint mobile, cascade, specificity, media query, CSS variable, pseudo-state và token. Không đoán giá trị từ ảnh nếu có mã nguồn. Ghi bảng giá trị CSS hiệu lực → widget/property Dart.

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

Đối chiếu font thật, kích thước logic, DPR, icon/asset, màu, opacity, gradient, bóng, khoảng cách, safe area, bàn phím, orientation, cuộn, touch target, focus, accessibility semantics và gesture. Không dùng kích thước vật lý pixel thay cho logical pixel. Không hardcode theo một ảnh. Kiểm tra light/dark và locale vi/en/zh giản thể/ja/ko theo hỗ trợ thực tế. Chụp PWA và Flutter cùng dữ liệu, viewport, DPR, theme, locale, scroll và trạng thái; ghi sai lệch đo được. Nếu có công cụ, dùng screenshot diff và golden test, không đặt ngưỡng tùy tiện để làm test pass.

## 7. API, dữ liệu, bảo mật và nền tảng
- Giữ endpoint, method, query, header cần thiết, body, content type, status, error mapping, cursor, pagination và thứ tự cập nhật. Dùng API client hiện có; không hardcode token/secret/URL môi trường.
- Giữ session, refresh, logout, auth guard, deep link, retry và idempotency theo hợp đồng. Không gửi lại request ghi dữ liệu nếu nguồn không cho phép.
- Realtime: kiểm tra subscribe/unsubscribe, reconnect, ordering, duplicate event, stale data, unread count và optimistic rollback.
- Storage: bảo toàn key/schema/migration và phạm vi phiên; dùng secure storage phù hợp cho bí mật; không log dữ liệu nhạy cảm.
- Kiểm tra permission, file upload, camera, notification, background và browser limitation nếu liên quan. Không tự xin quyền rộng hoặc thêm dependency khi có giải pháp hiện hữu.
- Không chạy test gây thay đổi dữ liệu production; dùng fixture hoặc môi trường được phép.

## 8. Điểm bắt đầu theo tính năng
Các đường dẫn sau là gợi ý khám phá, phải xác minh tại commit đang dùng.
- Auth: frontend/src/features/auth/components/AuthScreen.tsx, hook useAuthFlow và auth-screen.css; mobile/lib/auth_screen.dart, mobile/test/auth_screen_parity_test.dart. Kiểm tra chuyển chế độ, focus, bàn phím, validation, submit lặp, lỗi, session và điều hướng.
- Bottom navigation: frontend/src/styles/mobile-nav.css, bottom-nav-glass.css; mobile/lib/presentation/soco_bottom_navigation.dart. Đọc cascade và lớp blur/alpha thực tế; thử nội dung tương phản cao phía sau, tab active, safe area, scroll cuối danh sách và hit target.
- Model: tìm type, caller, fixture và JSON reader; mobile/test/data_models_test.dart nếu có. So sánh tập khóa, kiểu và giá trị payload.
- Chat/feed/profile: tự lần route, store, API, event, widget và test tương ứng; kiểm tra pagination, realtime, gesture, optimistic update và lỗi theo phạm vi được giao.

## 9. Kiểm thử và cổng chất lượng
Chạy lệnh từ đúng worktree, thư mục mobile cho Flutter. Chọn file/test thực tế đã sửa; không sao chép tên ví dụ một cách máy móc.
- dart format cho file Dart thay đổi; flutter analyze; flutter test với test liên quan. Với widget/service chung, chạy toàn bộ suite nếu khả thi.
- Thêm unit test cho semantics và serialization, widget test cho state/interaction, integration/golden test khi phù hợp. Test phải kiểm tra hành vi chứ không chỉ tồn tại widget.
- Với UI, chạy PWA và Flutter web cùng viewport; Android/iOS nếu có thiết bị và thuộc phạm vi. Kiểm tra i18n bằng npm --prefix frontend run check:i18n nếu script tồn tại và thay đổi liên quan.
- Kiểm tra git diff --check, git status, file ngoài phạm vi, regression và dependency mới. Không sửa lỗi không liên quan chỉ để làm xanh toàn bộ suite; phân biệt lỗi baseline bằng bằng chứng.
- Nếu kiểm tra thất bại, tìm nguyên nhân, sửa trong phạm vi và chạy lại. Nếu môi trường thiếu SDK, thiết bị, quyền hoặc dữ liệu, ghi BLOCKED; nếu chưa chạy ghi NOT RUN. Không đánh dấu PASS khi chưa chạy.

## 10. Điều kiện hoàn thành và báo cáo
Chỉ coi tiêu chí đã đạt khi có bằng chứng phù hợp. Mỗi tiêu chí phải có nguồn PWA, đích Flutter, bước tái hiện/fixture, kết quả mong đợi, kết quả thực tế và trạng thái PASS/FAIL/BLOCKED/NOT RUN. Phân biệt parity logic, visual và platform. Báo branch/worktree, commit nguồn, file sửa, lệnh thực tế và kết quả, ảnh đối chiếu nếu có, sai lệch còn lại, quyết định tự chọn và giới hạn kiểm chứng. Không tuyên bố hoàn thành toàn bộ nếu còn tiêu chí bắt buộc chưa xác minh. Không chỉ trả lời bằng kế hoạch hoặc prompt: thực thi nhiệm vụ được giao đến mức công cụ và quyền cho phép.
