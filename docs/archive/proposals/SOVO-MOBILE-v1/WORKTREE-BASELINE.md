# Baseline working tree cho audit mobile

Ảnh chụp trạng thái lúc 2026-12-20 17:08 +07:00. Working tree nguồn có
HEAD `8d9e20a7`. So sánh nội dung đã commit trong `mobile/` với
`293af19c` cho kết quả không khác biệt. Không có ảnh chụp working tree tại
thời điểm tạo `293af19c` để khôi phục trạng thái bẩn lịch sử.

## Thay đổi ngoài baseline

Các đường dẫn sau có trong commit baseline và có thay đổi chưa commit:

- `mobile/Dockerfile`
- `mobile/RAILWAY.md`
- `mobile/lib/api.dart`
- `mobile/lib/features/chat/presentation/widgets/contact_card_picker.dart`
- `mobile/lib/profile_screen.dart`
- `mobile/linux/flutter/generated_plugin_registrant.cc`
- `mobile/linux/flutter/generated_plugin_registrant.h`
- `mobile/linux/flutter/generated_plugins.cmake`
- `mobile/macos/Flutter/GeneratedPluginRegistrant.swift`
- `mobile/windows/flutter/generated_plugin_registrant.cc`
- `mobile/windows/flutter/generated_plugin_registrant.h`
- `mobile/windows/flutter/generated_plugins.cmake`

`mobile/android/build/` là thư mục chưa được theo dõi. Không đưa thư mục này
vào baseline. Các thay đổi ngoài `mobile/` không thuộc phạm vi audit mobile.

## Cách đọc bằng chứng S02

Đọc source bằng `git show 293af19c:<path>` hoặc worktree sạch tại commit đó.
Với các đường dẫn ở trên, nội dung trong working tree nguồn có thể khác
baseline. Ghi SHA và đường dẫn cho từng phát hiện. Nếu kiểm tra thay đổi chưa
commit, ghi rõ trạng thái đó và thời điểm đọc. Không suy ra hành vi runtime
từ bản build chưa xác minh.
