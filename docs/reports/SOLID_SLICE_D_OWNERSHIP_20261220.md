# SOLID Slice D: chat và shell, ranh giới và quyền sửa file (SOCCO-249)

Slice D là phần chat và khung điều hướng (shell). Đây là chỗ hay xung đột nhất giữa refactor SOLID và giao diện FigCraft (P0-2 trong `docs/proposals/SOVO-MOBILE-v1/MASTER.md`). Tài liệu này ghi ranh giới hiện tại trên refactor/solid (efbeaae6) để mỗi file chỉ có một người sửa cùng lúc, theo `docs/engineering/AGENT_FILE_OWNERSHIP.md`.

Cột "Người sửa" ghi vai trò, không ghi tên. Chủ dự án hoặc người điều phối gán tên khi giao việc.

## Flutter

| Lớp | File | Người sửa |
|---|---|---|
| Shell | `lib/home_shell.dart`, `features/chat/presentation/widgets/inbox_header.dart` | Mobile shell (một người, vì mọi tab đi qua đây) |
| Màn chat, trạng thái | `lib/chat_screen.dart` (2.017 dòng), `screens/chat_screen_base.dart` | Mobile chat, một người cho cả cặp này |
| Màn chat, phần đã tách | `screens/chat_screen_*.dart` (26 part) | Mobile chat; có thể chia theo nhóm: danh sách hội thoại (rail, inbox, folders, room_actions), khung hội thoại (pane, timeline, bubble, pinned_panel, pins), soạn tin (composer, composer_view, drafts, mentions), cài đặt (conversation_settings, topics, translation) |
| Widget chat dùng lại | `features/chat/presentation/widgets/*.dart` | Mobile chat; sửa API của widget phải báo người dùng widget |
| Dữ liệu | `lib/data/chatnet_repositories.dart` (`ChatRepository`) | Mobile data; đọc, ghim, tắt thông báo, chuyển tiếp đều đi qua đây |
| Chuỗi giao diện | `core/i18n/screen_messages/{vi,en,zh,ja,ko}.dart` | Ai thêm khóa thì thêm đủ 5 file trong cùng commit |

Quy tắc: part mới phải là extension hoặc mixin trên state của màn chat. Nếu cần đổi state hoặc vòng đời, sửa `chat_screen.dart` hoặc `chat_screen_base.dart`. Gọi API thì đi qua `ChatRepository`, không gọi `widget.api.request` mới trong part.

## Web

| Lớp | Thư mục | Người sửa |
|---|---|---|
| Shell | `src/app/AuthedApp.tsx`, router | Một người được gán rõ (file dùng chung quan trọng) |
| Chat | `src/features/chat/{components,hooks,lib,api}` | Web chat |
| Gửi tin, outbox | `features/chat/hooks/useMessageSender.ts`, `useOutboxDelivery.ts` | Web chat, cần review của người phụ trách E2EE nếu chạm phần mã hóa |

## Backend

| Lớp | File | Người sửa |
|---|---|---|
| Route | `backend/cmd/chat/main.go` (khai báo route) | Backend chat; đổi route thì chạy lại `api-contract-check` và test route contract |
| Store | `friend_store.go`, `scheduled_messages_store.go` | Backend chat |
| Bảng dữ liệu | Bảng của chat theo `DATABASE_OWNERSHIP_20261220.md` | Service khác chỉ đọc qua danh sách ngoại lệ trong `internal/database/ownership_test.go` |

## Thứ tự với FigCraft

Giao diện FigCraft đã gộp vào refactor/solid ngày 19–20/12. Từ giờ, thay đổi giao diện chat nên làm trên các part ở trên, không thêm lại vào `chat_screen.dart`. Nhánh Android `task/sovo-mobile-figcraft-20261219` vẫn đang được sửa riêng. Trước khi gộp nhánh đó, cần so lại các file trong bảng Flutter để tránh hai người cùng sửa một file.
