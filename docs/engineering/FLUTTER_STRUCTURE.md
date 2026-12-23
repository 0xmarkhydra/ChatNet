# Cấu trúc Flutter (mobile/)

Tài liệu này mô tả cấu trúc **đích** của `mobile/lib`. Hiện repo chưa đạt cấu trúc này: nhiều file vẫn nằm ở `lib/` gốc. Quy tắc là: code mới đi đúng cấu trúc đích; file cũ chỉ được di chuyển khi đụng tới và phải theo luật ở mục 6.

Đọc tài liệu này trước khi sửa bất kỳ file nào trong `mobile/`. Cũng đọc [FLUTTER_UI_STANDARDS.md](FLUTTER_UI_STANDARDS.md) (bắt buộc cho UI Flutter) và [AGENT_FILE_OWNERSHIP.md](AGENT_FILE_OWNERSHIP.md). Khi chuyển Web/PWA sang Flutter, tuân theo [PROMPT_JS_TO_DART.md](../../mobile/PROMPT_JS_TO_DART.md) cùng quy chuẩn UI.

## 1. Cây thư mục đích

```
lib/
  main.dart                  # bootstrap, không có logic
  app.dart                   # ghép provider, theme, locale, route gốc
  core/                      # dùng chung, không biết về feature nào
    api/                     # client HTTP, lỗi, endpoint
    config/                  # API_URL, WEB_URL
    storage/                 # lưu session an toàn
    theme/                   # theme
    i18n/                    # localization, chọn ngôn ngữ
    widgets/                 # widget dùng chung
    platform/                # conditional import (web/native)
    utils/                   # mime, định dạng, helper nhỏ dùng chung
  features/
    auth/
    chat/
    contacts/
    discover/
    feed/
    profile/
    calls/
    notifications/
    groups/
  demo/                      # dữ liệu demo in-memory, chỉ dev/test
```

Mỗi feature có cùng một khung:

```
features/<feature>/
  <feature>.dart             # barrel: file duy nhất feature khác được import
  presentation/
    screens/                 # *_screen.dart
    widgets/                 # *_sheet.dart, *_card.dart, widget con
  state/                     # Riverpod provider: *_providers.dart
  data/                      # *_repository.dart, lưu trạng thái cục bộ
  models/                    # *_models.dart, chỉ model của feature này
  src/                       # phần nội bộ, không export ra ngoài
```

Thư mục không cần thì bỏ qua, không tạo thư mục rỗng.

## 2. Luật phụ thuộc

```
presentation  →  state  →  data  →  core/api
      ↓
core/widgets, core/theme (được phép dùng)
```

- Màn hình và widget **không import `core/api/` trực tiếp**. Chỉ `data/` gọi API.
- `models/` không import `flutter/material.dart` và không import `presentation/`.
- Feature **không import file bên trong feature khác**. Chỉ import barrel `features/<tên>/<tên>.dart`. Code dùng chung đưa xuống `core/`.
- `core/` không import `features/`.
- Import trong cùng feature dùng đường dẫn tương đối.

Dart không tự kiểm các luật này. Khi review, kiểm bằng grep, ví dụ:

```powershell
Get-ChildItem mobile/lib/features -Recurse -Filter *.dart | Select-String -Pattern "core/api/" | Where-Object { $_.Path -match "presentation" }
```

Kết quả nằm trong `presentation/` là vi phạm, trừ khi được ghi lý do trong PR.

## 3. Đặt tên và kích thước

- File và thư mục dùng `snake_case`.
- Hậu tố thống nhất: `_screen.dart`, `_sheet.dart`, `_card.dart`, `_providers.dart`, `_repository.dart`, `_models.dart`.
- Mỗi file có một widget công khai chính.
- Một màn hình nên dưới khoảng 500–800 dòng. Vượt ngưỡng thì tách widget con sang `widgets/`.
- Không tạo `utils/` hoặc `helpers/` bên trong feature. Helper chỉ dùng ở một chỗ thì đặt gần chỗ dùng.
- Class private (`_Foo`) không đưa ra barrel.

## 4. Ánh xạ file hiện tại sang cấu trúc đích

| Hiện tại | Đích |
|---|---|
| `api.dart` | `core/api/` |
| `widgets.dart` | `core/widgets/` |
| `theme.dart` | `core/theme/` |
| `localization.dart`, `language_picker.dart` | `core/i18n/` |
| `demo.dart` | `demo/` |
| `chat_screen.dart`, `chat_*.dart`, `presentation/chat_*`, `data/chat_local_state.dart` | `features/chat/` |
| `contacts_screen.dart`, `presentation/contact_*`, `presentation/friend_list_presenter.dart` | `features/contacts/` |
| `discover_screen.dart`, `explore_*.dart`, `presentation/explore_*` | `features/discover/` |
| `feed_*.dart`, `presentation/feed_*`, `presentation/profile_timeline.dart` (liên quan bài đăng) | `features/feed/` |
| `profile_*.dart`, `presentation/profile_*` | `features/profile/` |
| `call_*.dart`, `presentation/call_*` | `features/calls/` |
| `notification_*.dart`, `presentation/notification_*` | `features/notifications/` |
| `group_tools.dart` | `features/groups/` |
| `auth_screen.dart`, `auth_copy.dart` | `features/auth/` |
| `state/app_providers.dart` | chia về `features/*/state/` và `core/` |
| `data/chatnet_repositories.dart` | chia về `features/*/data/` |
| `presentation/soco_bottom_navigation.dart`, `navigation_glass_*.dart` | `core/platform/` hoặc `core/widgets/` (quyết định khi chuyển) |
| `main.dart`, `app.dart` | giữ nguyên ở `lib/` |

Bảng này là gợi ý. Khi chuyển một file, kiểm tra lại import thực tế trước.

## 5. Quy tắc cho agent

1. Đọc tài liệu này, `FLUTTER_UI_STANDARDS.md` và `AGENT_FILE_OWNERSHIP.md` trước khi sửa `mobile/`.
2. Mỗi feature có một owner. Chỉ sửa file trong feature được giao. Nếu cần sửa file của feature khác hoặc `core/`, dừng lại và hỏi.
3. Code mới đặt đúng vị trí trong cây đích. Không thêm file mới vào `lib/` gốc.
4. Không di chuyển file không liên quan đến nhiệm vụ.
5. Di chuyển file (`git mv`) tách thành PR hoặc commit riêng, và không đổi hành vi.
6. Không thêm package, state manager hay router mới khi chưa được duyệt.
7. Trước khi báo xong, chạy `flutter analyze` và test của feature. Báo kết quả PASS/FAIL/NOT RUN thật.
8. Không commit hay push khi chưa được yêu cầu.

## 6. Cách chuyển dần

1. Tạo thư mục đích và barrel tối thiểu cho feature đang làm. Chưa chuyển file hàng loạt.
2. Mỗi feature chuyển trong một PR riêng, chỉ gồm di chuyển và sửa import. Sau đó mới làm thay đổi hành vi, trong PR khác.
3. Ưu tiên `chat` vì `chat_screen.dart` có 6.127 dòng và rủi ro cao nhất. Tách thành widget và state trước, rồi mới chuyển vị trí.
4. Khi chuyển xong một feature, cập nhật bảng ở mục 4 và `docs/05-clients/MOBILE_FLUTTER.md`.
5. `demo/` tách khỏi đường production khi có thời điểm phù hợp. Không làm trong cùng PR với việc chuyển feature.

## 7. Trạng thái

- Tài liệu viết ngày 2026-12-01 từ phân tích tĩnh `mobile/lib`. Chưa kiểm chứng bằng build.
- Cấu trúc này là đích. Không coi là mô tả code hiện tại.
- 2026-12-19: `chat_screen.dart` đã tách phần logic thành các mixin theo trách nhiệm trong `lib/features/chat/presentation/screens/chat_screen_*.dart` (khai báo `part`). Mọi mixin `on _ChatScreenBase`; `chat_screen_base.dart` liệt kê các thành viên dùng chung giữa các mixin. Phần dựng UI còn icon `Icons.*` và chuỗi chưa dịch vẫn nằm trong `chat_screen.dart`; chuyển chúng sau khi đã đổi sang `AppIcon` và i18n, để không tạo vi phạm mới.
