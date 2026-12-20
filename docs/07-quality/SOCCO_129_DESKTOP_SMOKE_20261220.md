# SOCCO-129 — Kiểm tra gói Desktop

Ngày 2026-12-20. SHA source ứng dụng `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`.
Các commit sau chỉ thay đổi test và tài liệu.

- **PASS** `npm test` tại Desktop, 85 test đạt và 1 skip sau khi bổ sung test IPC.
- **PASS** `npm ci --no-audit --no-fund` và `npm run build` trên Windows.
  Bản `win-unpacked` có `Sovo.exe`, `app.asar` và helper chụp màn hình.
  Build không ký và không xuất bản.
- **BLOCKED** chạy smoke ứng dụng đóng gói. Bộ kiểm tra phê duyệt tự động từ chối lệnh mở ứng dụng với thông báo `blocked by policy`.
  Lệnh dùng hồ sơ mới và proxy cục bộ để tránh kết nối backend thật.
- **NOT RUN** macOS. Cần máy macOS để xác minh gói và smoke.

Giữ In Progress cho đến khi smoke Windows chạy được trong môi trường cho phép.
