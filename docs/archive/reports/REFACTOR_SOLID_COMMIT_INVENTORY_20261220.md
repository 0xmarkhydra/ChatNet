# Kiểm kê commit của refactor/solid theo khu vực (SOCCO-216)

- **Ngày lập:** 20/12/2026
- **Nhánh:** `refactor/solid` tại `f925e5eb` (đã gộp main `fc932eb0`).
- **Phạm vi:** 122 commit không phải merge, có trên `refactor/solid` mà không có trên `main` và cũng không đến từ các nhánh đã gộp vào (`task/sovo-mobile-figcraft-20261219`, `task/sovo-mobile-integration-20261219`, `toan-nguyen-dev`, `codex/socco-252`, `codex/socco-262`, `claude/project-thread-xl5w01`). Đây là phần việc làm riêng cho refactor; con số 99 trong tiêu đề issue là số lúc mở issue, sau đó nhánh có thêm commit.
- **Cách lấy số liệu:** `git log --no-merges refactor/solid ^main ^<các nhánh trên>`, mỗi commit xếp vào khu vực theo đường dẫn tệp nó sửa. 12 commit chạm nhiều khu vực nên được đếm ở mỗi khu vực liên quan.

## Tổng quan

| Khu vực | Số commit |
|---|---|
| Web/PWA (frontend) | 44 |
| Flutter (mobile) | 37 |
| Tài liệu | 16 |
| Backend: chat | 13 |
| Backend: feed | 9 |
| Backend: translate | 4 |
| Backend: call | 4 |
| Backend: chung (internal, pkg) | 4 |
| Backend: auth | 4 |
| CI, build, script | 4 |
| Khác | 3 |
| Desktop | 2 |

Theo loại commit: test 33, fix 29, refactor 27, perf 15, docs 9, feat 5, build 2, ci 1, style 1. Người tạo: kidounguyen25 104, Nguyễn Đức Toàn (cùng tài khoản KidouNguyen25, email noreply) 18.

Không có commit riêng nào của refactor/solid thêm hoặc sửa migration. Các migration trên nhánh đều đến từ main.

## Nội dung chính từng khu vực

- **Web/PWA:** tách logic khỏi component lớn (feed realtime, contacts, notifications, post detail), bỏ `!important` và dùng token Tailwind, sửa phiên đăng nhập cũ ở tab khác, PWA install prompt, focus bàn phím; nhiều test đặc tả và tối ưu render (định dạng ngày, gom nhóm tin).
- **Flutter:** chặn phiên bị thu hồi và cách ly dữ liệu chờ gửi, khôi phục phiên Flutter cũ, tách `chat_screen.dart` (7.843 → ~4.100 dòng, 17 mixin), dùng thiết kế chat FigCraft, ổn định bộ test (606 → 771 test, tất cả đạt).
- **Backend:** tách `main.go` của auth, call, chat, feed theo trách nhiệm; tách use case translate; xoay vòng JWT và OTP pepper có hạn chuyển tiếp (`JWT_SECRET_PREVIOUS`, `OTP_PEPPER_PREVIOUS` cùng `*_UNTIL`); test đặc tả fanout tin nhắn, presence, SSE; gofmt.
- **CI:** runner CI cục bộ giai đoạn 1, Dockerfile toolchain, chạy test nâng cấp phiên và test đặc tả trong workflow web/PWA.
- **Desktop:** chụp thông tin màn hình chính một lần và test vòng đời listener.
- **Tài liệu:** rebaseline trạng thái tính năng, hướng dẫn runner, ghi chú tương thích.

## Rủi ro cần biết trước khi gộp về main

1. **Merge 8dad2c6f (15/12) bỏ 38 tệp** từ commit 23/11, gồm 2 migration bị trùng số 021/022. Migration chạy lại dạng SQL idempotent mỗi lần khởi động (không có bảng phiên bản), nên trùng số không lỗi, nhưng DB tạo từ `toan-nguyen-dev` còn bảng `story_media_cleanup` không dùng. Chưa có xác nhận việc bỏ tệp là cố ý.
2. **Hai bản chuyển FigCraft cùng tồn tại trong lịch sử:** `task/sovo-mobile-figcraft-20261219` (tương tác FigCraft: ghim inline, sheet hành động tin nhắn) và `task/sovo-mobile-integration-20261219` (giữ tương tác của main: sheet ghim, menu ngữ cảnh). refactor/solid giữ tương tác FigCraft theo quyết định ngày 19/12, lấy phần sửa lỗi và bản dịch của integration. `PinnedMessagesSheet` và `MessageContextMenu` đã bị bỏ.
3. **Xoay vòng bí mật:** khi deploy phải đặt `JWT_SECRET_PREVIOUS`/`OTP_PEPPER_PREVIOUS` kèm `*_UNTIL` (RFC 3339) nếu đổi khóa; thiếu một trong hai thì dịch vụ dừng lúc khởi động (cố ý).
4. **`mobile/lib/demo/preview_hub_main.dart` không có trên refactor/solid:** tệp xem trước chỉ dùng khi debug; thêm vào sẽ tạo 53 lỗi mobile policy mới, nên chưa đưa vào.
5. **`check:design-debt` của web** vẫn báo các mục từ giao diện journey/travel mới của main (không phải do refactor). Baseline không bị nâng.
6. **Khối lượng lớn:** so với main, nhánh khác nhau hàng trăm tệp. Nên gộp về main theo từng đợt (backend, web, Flutter) thay vì một PR.

## Danh sách commit theo khu vực

### Web/PWA (frontend) (44)

- `ac76a9d5` 2026-11-24 fix(auth): preserve validation with Tailwind utilities
- `3dcb0755` 2026-11-24 test(solid): characterize translate and feed text behavior
- `f743320d` 2026-12-16 test(realtime): replay shared SSE wire fixtures
- `51eb3b6b` 2026-12-16 test(marketplace): exercise both checkout journal stores
- `86e18337` 2026-12-16 refactor(feed): own realtime notification dispatch
- `835a6a78` 2026-12-16 refactor(auth): simplify validation styling utilities
- `20595504` 2026-12-16 test(feed): split image reply composer scenarios
- `0576e1e8` 2026-12-16 test(calls): control interim preview debounce
- `25216308` 2026-12-16 test(calls): cover call history duration rules
- `90904017` 2026-12-16 refactor(contacts): isolate conversation row selection
- `98466212` 2026-12-16 refactor(notifications): count unread from source rows
- `89bcd64b` 2026-12-16 refactor(feed): simplify story grouping lookups
- `c0ed60a2` 2026-12-16 perf(calls): reuse the date formatter within a render
- `5dcb1973` 2026-12-16 test(chat): navigate to inbox before offline checks
- `dc064940` 2026-12-16 perf(i18n): reuse locale formatters within translators
- `7f4373b1` 2026-12-16 test(discover): isolate nearby map worker fixtures
- `f147694f` 2026-12-16 test(feed): isolate the post map worker fixture
- `179b7f34` 2026-12-16 perf(architecture): cache import resolution per scan
- `1c98293d` 2026-12-16 perf(chat): precompute group activity marker placement
- `0116ebbe` 2026-12-16 perf(feed): count direct replies during grouping
- `d590b208` 2026-12-16 perf(chat): compute message burst adjacency once
- `d89536ce` 2026-12-16 refactor(ui): use existing sidebar design tokens
- `2922c2d3` 2026-12-16 fix(calls): honor supported language variants
- `0251eafc` 2026-12-16 fix(feed): preserve search cursor after local edits
- `e34272d8` 2026-12-16 fix(media): recover fullscreen previews after source changes
- `94cbf1fc` 2026-12-16 fix(calls): ignore stale initial language defaults
- `8296f4b1` 2026-12-16 fix(pwa): consume each browser install prompt once
- `732f77a3` 2026-12-16 fix(pwa): suppress instructions while install is pending
- `4a98f02a` 2026-12-16 fix(notifications): make filter tabs keyboard navigable
- `52ab444a` 2026-12-16 fix(search): restore focus after clearing the field
- `055b4d9c` 2026-12-16 refactor(feed): separate post detail route decisions
- `cb69a98f` 2026-12-16 fix(reactions): keep focus inside the participants dialog
- `1d138e2d` 2026-12-16 refactor(auth): remove important modifiers from validation styles
- `2496674b` 2026-12-16 refactor(profile): use map typography tokens
- `5f794910` 2026-12-16 refactor(profile): reuse typography in travel preview
- `68ea8eda` 2026-12-16 fix(auth): renew saved web sessions before legacy tokens are checked
- `f5d5b874` 2026-12-16 refactor(ui): use Tailwind tokens for navigation and travel layouts
- `0ad36d1d` 2026-12-16 refactor(feed): share the community column width
- `665d2074` 2026-12-18 test(web): wait for Vite cold start in chat rail and desktop notification gates
- `20cf9c23` 2026-12-18 fix(ci): add check:desktop-notifications script used by the Desktop workflow
- `780d8695` 2026-12-18 test(web): give the architecture baseline scan a 30 s timeout
- `a4443ddb` 2026-12-19 fix(web): keep the sign-in panel scrollable and stop stale call language defaults
- `4b2aec22` 2026-12-19 fix(web): adopt a legacy session upgrade finished in another tab
- `f8f28500` 2026-12-19 fix(web): teach cn the design font-size tokens so they survive class merging

### Flutter (mobile) (37)

- `735e0ca9` 2026-12-16 test(mobile): characterize SSE transport lifecycle
- `0f413ce8` 2026-12-16 fix(mobile): restore the first valid outbox entry
- `083f32d7` 2026-12-16 fix(mobile): preserve email contact search queries
- `32cdd68b` 2026-12-16 perf(mobile): count translation payload bytes directly
- `2d3d52dd` 2026-12-16 perf(mobile): skip unchanged feed journal writes
- `3ebadbcf` 2026-12-16 fix(mobile): retry failed feed images with refreshed URLs
- `f6c9b39c` 2026-12-16 test(mobile): verify feed recovery discard confirmation
- `2c199aa0` 2026-12-16 fix(mobile): invalidate edited QR profile links
- `aa2529a4` 2026-12-16 test(mobile): characterize SSE token refresh after 401
- `f7a90bdb` 2026-12-16 test(mobile): await Contacts fixture before checking tabs
- `7c94a704` 2026-12-16 test(mobile): assert canonical feed attachment defaults
- `cec12b64` 2026-12-16 test(mobile): render the reply composer before sending
- `12e119fc` 2026-12-16 test(mobile): opt story drag fixture into motion
- `0f908497` 2026-12-16 test(mobile): start pin motion when the fixture mounts
- `899ad54c` 2026-12-16 test(mobile): isolate scroll dock animation timing
- `537d65cb` 2026-12-16 feat(mobile): detect the session revocation SSE frame
- `b112d198` 2026-12-16 fix(mobile): wrap rich media tabs on narrow screens
- `834d8538` 2026-12-16 fix(mobile): fence revoked sessions and quarantine pending data
- `9ea2fc53` 2026-12-16 test(realtime): verify approved Flutter session revocation
- `a3216e83` 2026-12-16 fix(mobile): skip comment layout animation in reduced motion
- `98e3e36f` 2026-12-16 refactor(chat): isolate Flutter inbox paging reads
- `afc1d091` 2026-12-16 fix(auth): bind legacy Flutter sessions before scoped use
- `68d92249` 2026-12-16 fix(auth): preserve the legacy refresh credential
- `a0070d98` 2026-12-16 fix(mobile): rebind chat storage after legacy session upgrade
- `9fa20d85` 2026-12-16 fix(mobile): restore Discover tile ink feedback
- `33043bbb` 2026-12-16 test(mobile): advance demo clocks in feed fixtures
- `75966926` 2026-12-16 test(mobile): exercise compact Explore navigation
- `58da6392` 2026-12-16 test(mobile): wait for populated contact fixtures
- `d8e32082` 2026-12-16 test(mobile): settle demo shell requests
- `38d6c824` 2026-12-19 fix(mobile): finish local logout cleanup when the revocation frame arrives first
- `f4ff5cca` 2026-12-19 feat(mobile): integrate the FigCraft mobile redesign from task/sovo-mobile-figcraft-20261219
- `3443a2ac` 2026-12-19 refactor(mobile): split chat screen logic into responsibility mixins
- `e5cf9787` 2026-12-19 fix(mobile): skip the zero-length composer tools animation under reduced motion
- `e3c62c06` 2026-12-19 feat(mobile): bring in the latest FigCraft localization and chat fixes
- `30404316` 2026-12-19 feat(mobile): use the FigCraft chat design for pins, message actions, reactions and the composer
- `988f8130` 2026-12-19 fix(mobile): keep contact subpage search, fit the composer menu above the keyboard and keep channel dialog controllers alive
- `1709fa48` 2026-12-19 test(mobile): align Flutter tests with the current Sovo and FigCraft UI

### Tài liệu (16)

- `146623a4` 2026-12-15 docs(product): rebaseline feature status
- `6cbbdfb9` 2026-12-15 docs(architecture): align system and deployment views
- `d4282d66` 2026-12-15 docs(interfaces): reconcile source contracts and inventory
- `13946688` 2026-12-15 docs(backend): document services and migration paths
- `1e516996` 2026-12-15 docs(clients): align platform feature references
- `ab96601a` 2026-12-15 docs(security): clarify privacy and trust boundaries
- `6daa01ff` 2026-12-15 docs(quality): update CI gates and verification evidence
- `96b89a93` 2026-12-15 docs(operations): align environment and deployment guidance
- `cb468839` 2026-12-15 docs(interfaces): fix SSE payload validation rules
- `f743320d` 2026-12-16 test(realtime): replay shared SSE wire fixtures
- `9ea2fc53` 2026-12-16 test(realtime): verify approved Flutter session revocation
- `20cf9c23` 2026-12-18 fix(ci): add check:desktop-notifications script used by the Desktop workflow
- `219d2149` 2026-12-18 build(ci): add CI toolchain image Dockerfile and runner guide
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline
- `f4ff5cca` 2026-12-19 feat(mobile): integrate the FigCraft mobile redesign from task/sovo-mobile-figcraft-20261219
- `3443a2ac` 2026-12-19 refactor(mobile): split chat screen logic into responsibility mixins

### Backend: chat (13)

- `41da8290` 2026-12-16 test(chat): characterize scheduled message request decoding
- `650f5fd6` 2026-12-16 refactor(chat): remove duplicate media ticket signing
- `9b6645be` 2026-12-16 refactor(http): reuse strict JSON decoding for chat settings
- `d009df2e` 2026-12-16 test(chat): characterize friend presence list queries
- `a00effb2` 2026-12-16 test(chat): support a disposable Redis fixture for presence leases
- `0814d380` 2026-12-16 perf(chat): bound rune work when clipping link previews
- `00a34b1d` 2026-12-16 refactor(chat): make reminder validation clock explicit
- `8413b77f` 2026-12-16 perf(chat): validate reaction emoji in one pass
- `908879ed` 2026-12-16 test(chat): characterize message fanout and publish failures
- `3a480e1a` 2026-12-16 perf(chat): batch presence reads for friend lists
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline
- `c56fa515` 2026-12-19 style(backend): apply gofmt to drifted Go files
- `59297d20` 2026-12-19 refactor(chat): split conversations, messages, push, search and realtime out of main

### Backend: feed (9)

- `de0792ec` 2026-12-16 refactor(realtime): reuse the shared user channel name
- `16aacbde` 2026-12-16 test(feed): benchmark in-memory travel geography resolution
- `801ae240` 2026-12-16 perf(feed): parse only the mention header lines
- `ea3a10fe` 2026-12-16 perf(feed): avoid token slices for story reference IDs
- `48ab64ca` 2026-12-16 refactor(feed): isolate comment page pagination presentation
- `116b727b` 2026-12-16 refactor(feed): isolate post destination normalization
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline
- `c56fa515` 2026-12-19 style(backend): apply gofmt to drifted Go files
- `355583a8` 2026-12-19 refactor(feed): split posts, comments and stories out of main

### Backend: translate (4)

- `3dcb0755` 2026-11-24 test(solid): characterize translate and feed text behavior
- `92252151` 2026-12-16 refactor(translate): isolate provider HTTP adapter
- `aa3c5b9e` 2026-12-16 refactor(translate): isolate the translation use case
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline

### Backend: call (4)

- `de0792ec` 2026-12-16 refactor(realtime): reuse the shared user channel name
- `7e0e6704` 2026-12-16 perf(calls): avoid splitting interpretation language tags
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline
- `1514dcc1` 2026-12-19 refactor(call): split lifecycle, queries, expiry, E2EE, events and LiveKit out of main

### Backend: chung (internal, pkg) (4)

- `9b6645be` 2026-12-16 refactor(http): reuse strict JSON decoding for chat settings
- `f0c3cea1` 2026-12-16 perf(media): reuse private MIME lookup tables
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline
- `c56fa515` 2026-12-19 style(backend): apply gofmt to drifted Go files

### Backend: auth (4)

- `84ae86e8` 2026-12-16 test(auth): verify legacy session upgrade on migration
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline
- `87daaf39` 2026-12-19 ci(backend): run legacy session upgrade and characterization tests against service fixtures
- `72d72762` 2026-12-19 refactor(auth): split signup, OTP storage, login and validation out of main

### CI, build, script (4)

- `c9ed100d` 2026-12-18 build(ci): add stage 1 local CI runner
- `219d2149` 2026-12-18 build(ci): add CI toolchain image Dockerfile and runner guide
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline
- `87daaf39` 2026-12-19 ci(backend): run legacy session upgrade and characterization tests against service fixtures

### Khác (3)

- `f743320d` 2026-12-16 test(realtime): replay shared SSE wire fixtures
- `9ea2fc53` 2026-12-16 test(realtime): verify approved Flutter session revocation
- `30e1f2fb` 2026-12-19 feat(auth): accept retired JWT and OTP secrets until a handover deadline

### Desktop (2)

- `b9693ae9` 2026-12-16 refactor(desktop): snapshot the primary display once
- `6a6bc40c` 2026-12-16 test(desktop): cover display lifecycle and listener cleanup

## Delta đến `a5ff260a` (SOCCO-216)

Phạm vi bổ sung là `f925e5eb..a5ff260a`, gồm 44 commit không merge và 3 commit merge. Phạm vi này tính mọi commit trong khoảng, kể cả nhánh được merge sau mốc cũ. Không cộng trực tiếp vào bảng 122 vì cách loại trừ nhánh khác nhau. Mỗi commit có thể thuộc nhiều khu vực.

| Khu vực | Commit trong delta | Người rà |
| --- | ---: | --- |
| Backend auth | 3 | Chưa xác nhận |
| Backend call | 2 | Chưa xác nhận |
| Backend chat | 2 | Chưa xác nhận |
| Backend chung | 7 | Chưa xác nhận |
| Backend feed | 4 | Chưa xác nhận |
| Backend translate | 3 | Chưa xác nhận |
| CI/build | 8 | Chưa xác nhận |
| Flutter | 16 | Chưa xác nhận |
| Khác | 2 | Chưa xác nhận |
| Tài liệu | 7 | Chưa xác nhận |
| Web/PWA | 5 | Chưa xác nhận |

| Commit | Khu vực | Nội dung |
| --- | --- | --- |
| `a5ff260a` | Backend call | refactor(call): move revocation queue SQL behind a store and unit test the worker |
| `edad019c` | Flutter | refactor(mobile): move inbox header into a part and localize its menu |
| `1ee1b067` | Flutter | refactor(mobile): move explore person row builders into a part |
| `25d6cab9` | Flutter | refactor(mobile): move interpreter transcript model and pure helpers into a part |
| `0d08e8b8` | Flutter | refactor(mobile): move profile settings building blocks into a mixin part |
| `6efde89c` | Flutter | refactor(mobile): move story viewer side widgets out and localize their copy |
| `5e66c3ce` | Flutter | refactor(mobile): move leaf widgets out of auth, contacts and post detail screens |
| `336e42d2` | Flutter | refactor(mobile): move chat choice sheet widgets into the chat feature |
| `c8050b9d` | Flutter | refactor(mobile): build demo sessions from one list |
| `db921213` | Backend chung, Khác | chore: remove a stray Go build output and ignore backend binaries |
| `c6d98046` | Flutter | refactor(mobile): move the shared content sheet into the chat feature |
| `39760878` | Flutter | refactor(mobile): move feed-create journal and media transfer out of api.dart |
| `2e4c2b93` | Flutter | refactor(mobile): split translation catalogues into per-locale files under core/i18n |
| `d42fd604` | Web/PWA | refactor(feed): move comment thread grouping and ordering into a tested util |
| `b488dc0c` | Backend chung, Backend feed, CI/build | style(backend): gofmt files from main and check gofmt in the Go lane |
| `82d023e1` | Backend chung | test(database): fail when a migration file is not embedded or not applied |
| `647378d3` | Web/PWA | fix(chat): release local previews when a multi-file upload fails |
| `c252f17a` | Backend chung, Tài liệu | test(database): declare table owners and fail on undeclared cross-service access |
| `49f7e5bf` | Backend auth | refactor(auth): move account and session SQL behind repository interfaces |
| `71a0ddcf` | Backend auth | test(auth): characterize password and session HTTP flows |
| `53223e90` | Backend chung | feat(backend): add idempotent local seed data command |
| `75a10643` | Backend chung, CI/build | ci: check client API paths against backend routes |
| `8ad3677c` | Backend translate | feat(translate): cap provider calls per user and answer 429 with Retry-After |
| `601a3521` | CI/build | ci: align the CI image Flutter pin with mobile/pubspec.lock (3.50.0) |
| `18f415de` | Backend auth, Backend call, Backend chat, Backend chung, Backend feed, Backend translate | test(backend): reject missing, forged, expired and revoked sessions on every route |
| `d3955929` | Backend feed | fix(feed): check the live session on marketplace routes |
| `766f1db3` | Backend translate | refactor(translate): move route wiring into server.routes |
| `45409cc6` | CI/build | ci: wire all six lanes into the stage 1 runner |
| `93391917` | CI/build | ci: add secret and dependency security scan |
| `d7fc5e55` | Web/PWA | fix(deps): bump vite to 7.3.8 for GHSA-p4f5-76q4-ffq7 |
| `f4c715f7` | CI/build | ci: add source size check that blocks new oversized files |
| `b979d49d` | Backend chat, Backend feed, CI/build | ci(backend): run every Go test with disposable PostgreSQL and Redis |
| `b3f36621` | CI/build, Tài liệu | chore: remove trailing blank lines flagged by git diff --check |
| `868e3d7c` | Flutter | refactor(mobile): move marketplace detail, shop, order tracking and card widgets into their own files |
| `c836577e` | Flutter | refactor(mobile): split feed screen loading, publishing, interactions and stories into mixins |
| `4d2e1908` | Tài liệu | docs(mobile): prepare Sovo Mobile master spec for review |
| `acb33b1a` | Khác, Tài liệu | docs: rename SocCO to Sovo in active documentation |
| `64efebd7` | Tài liệu | docs(reports): reconcile task branches before cleanup |
| `a1e7b34b` | Tài liệu | docs(reports): inventory refactor/solid commits by area |
| `0dde2556` | Flutter | fix(mobile): keep channel editor alive through dialog close |
| `65480f13` | Flutter | test(mobile): retain best location after transient failures |
| `24d99134` | Flutter | fix(mobile): keep FigCraft suggestion retries consistent |
| `84e21250` | Web/PWA | chore(wip): save travel passport page preview work |
| `c66e703a` | Tài liệu, Web/PWA | chore(wip): save profile travel prompt and local helpers |

Commit merge trong delta: `5deb2efe`, `d174f250`, `0a3d88cf`.

Cần xác nhận người rà từng khu vực và owner duyệt bảng. Chưa có bằng chứng duyệt.

## Delta đến `8fd4c409` (SOCCO-216)

`a5ff260a..8fd4c409` gồm 9 commit không merge, 0 merge. Đối chiếu từng commit với danh sách tệp thay đổi.

| Commit | Khu vực | Nội dung |
| --- | --- | --- |
| `d18ad775` | Backend call | Tách SQL vòng đời cuộc gọi vào store và bổ sung test. |
| `89e99c2c` | Backend chat | Tách SQL yêu cầu kết bạn vào friend store. |
| `1b70ef72` | Backend feed | Tách SQL lưu bài, bình luận và báo cáo vào engagement store. |
| `1a037512` | Flutter | Test quy tắc lưu ảnh nhóm/kênh. |
| `b8405601` | Flutter | Test ACK đọc tin và unread badge. |
| `470d98b1` | Flutter | Chuyển ACK đọc tin qua chat repository. |
| `6831feab` | Flutter, Tài liệu | Chuyển gửi chuyển tiếp qua chat repository, cập nhật báo cáo trách nhiệm màn chat. |
| `431a04dc` | Tài liệu | Ghi trách nhiệm chat_screen.dart sau khi tách. |
| `8fd4c409` | Web/PWA | Chuyển lưu bài qua session mutation engine. |

Tại ngày kiểm tra, `origin/main` là `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`, `origin/refactor/solid` là `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`, merge-base là `fc932eb0`. Phạm vi **toàn bộ** `origin/main..origin/refactor/solid` gồm 578 commit (554 không merge, 24 merge), bao gồm các nhánh đã đưa vào refactor/solid. Khác với danh sách 122 commit đã loại trừ các nhánh liên quan ở đầu báo cáo, nên không dùng phép cộng các bảng delta để tính 578.

Phân nhóm 554 commit không merge theo đường dẫn tệp, mỗi commit có thể có nhiều khu vực. Bảng dùng `git log --no-merges --name-only origin/main..origin/refactor/solid` và nhóm `backend/cmd/<service>`, `backend/` còn lại, `frontend/`, `mobile/`, `desktop/`, `docs/`, `scripts/` hoặc `.github/`, và các đường dẫn khác.

| Khu vực | Số commit | Người rà xác nhận |
| --- | ---: | --- |
| Flutter | 422 | Chưa xác nhận |
| Web/PWA | 55 | Chưa xác nhận |
| Tài liệu | 34 | Chưa xác nhận |
| Backend chat | 16 | Chưa xác nhận |
| Backend feed | 14 | Chưa xác nhận |
| Backend chung | 11 | Chưa xác nhận |
| CI/build | 11 | Chưa xác nhận |
| Backend auth | 7 | Chưa xác nhận |
| Backend call | 7 | Chưa xác nhận |
| Backend translate | 7 | Chưa xác nhận |
| Khác | 6 | Chưa xác nhận |
| Desktop | 2 | Chưa xác nhận |

Danh sách 9 commit mới và số lượng toàn phạm vi đã được đối chiếu. Chưa có xác nhận người rà theo khu vực hoặc phê duyệt của owner.
