# Kiểm thử gói Desktop Windows

SOCCO-129. Ngày 20/12/2026. Source ứng dụng tại `fc932eb0`.
Windows x64, Node 24.21.0, Electron 45.1.0.

| Kiểm tra | Kết quả |
| --- | --- |
| `npm test --prefix desktop` | PASS 83, FAIL 0, SKIP 1. Ca symlink bị bỏ qua. |
| `npm run build --prefix desktop` | PASS. Tạo ứng dụng đóng gói `win-unpacked`. |
| `npx electron-builder --win --x64 --publish never` trong `desktop/` | PASS. Tạo bộ cài NSIS nội bộ, chưa ký. |
| `node frontend/scripts/desktop-shell-smoke.mjs` | PASS trên ứng dụng đóng gói. |
| `npm run manifest:internal --prefix desktop` | PASS. Ghi SHA-256 của bộ cài. |

Smoke kiểm tra sandbox, IPC, kho khóa hệ điều hành, trạng thái cửa sổ và lưu
trữ qua lần khởi động lại. Dùng profile thử riêng. Lần chạy đầu hết thời gian
chờ do màn hình dùng ngôn ngữ hệ thống. Script hiện đặt tiếng Việt cho ca
kiểm tra nhãn hộp thoại.

Bộ cài `Sovo-0.1.0-win-x64.exe` có SHA-256
`864bd98bc84147f26b39d75211f09ff22ae9b3583b672dbeb1c47ea41cdf1531`.
Không lưu bộ cài trong Git.

Chưa chạy cài đặt từ NSIS, kiểm tra chữ ký, tài khoản thật, chat, gọi điện
hoặc thông báo hệ điều hành. macOS chưa chạy trên máy này.
