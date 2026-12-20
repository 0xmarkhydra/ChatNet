# SOCCO-243 — Hồi quy tại 8fd4c409

SHA nguồn sạch: `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`. Các phần chạy độc lập trên cùng checkout. Báo cáo này không xác nhận SHA main hoặc bản triển khai.

| Phần | Kết quả | Bằng chứng |
| --- | --- | --- |
| Web | FAIL | `npm --prefix frontend run -s test:unit`: 1.743 đạt, 7 lỗi trên 1.750 test. Sáu timeout, một assertion tại ProfilePage. i18n, lint, architecture, Tailwind policy và build đều PASS khi chạy trực tiếp. Runner Windows BLOCKED ở lệnh npm do spawn trả ENOENT. |
| Go | PASS đơn vị, BLOCKED tích hợp | `go test -json -count=1 -p 1 ./...`: 542 test/subtest đạt, 0 lỗi, 84 skip. Không có PostgreSQL/Redis thử nghiệm riêng. Không cung cấp địa chỉ dịch vụ thật. |
| Flutter | PASS test, BLOCKED cài plugin | `flutter test --no-pub --concurrency=2 --timeout=30s --reporter=expanded`: 789/789 đạt. `flutter pub get --offline --enforce-lockfile` thoát 1 do Windows thiếu quyền symlink. |
| Desktop | PASS | `npm --prefix desktop test`: 86 đạt, 1 skip, 0 lỗi. |

## Lượt xác minh bổ sung cùng SHA

SOCCO-144 đã chạy lại Stage 1 lane Web ở đúng `8fd4c40916d707ccbd097bf1e4e0ba552aada2df` trên checkout sạch. Kết quả và cách chạy được ghi tại [b24a31d3](https://github.com/0xmarkhydra/ChatNet/commit/b24a31d3).

| Kiểm tra | Kết quả cập nhật |
| --- | --- |
| Web unit | PASS, 429 suite, 1750/1750 test với 2 worker. Kết quả FAIL lần trước vẫn giữ trong bảng lịch sử phía trên. |
| Stage 1 Web | PASS, 6/6 lệnh gồm i18n, lint, architecture, test Tailwind policy, unit và build. Adapter Windows gọi npm CLI qua Node; aggregate BLOCKED do chỉ chọn lane Web. |
| Gate Tailwind diff | FAIL, 40 dòng CSS mới so với `origin/main` tại `fc932eb0`. |
| Gate design-debt | FAIL, 37 cặp file/metric tăng so với baseline. |
| Go integration | BLOCKED. `docker info` trả HTTP 500 ở Linux engine API và WSL không khởi động (`Wsl/Service/0x8007274c`). Chưa có PostgreSQL/Redis thử nghiệm riêng. |

Không kết luận toàn bộ hồi quy PASS. Cần xử lý gate Web còn FAIL, chạy Go với PostgreSQL/Redis riêng và xác minh cài plugin Flutter trên Windows. Kết quả của các SHA khác không được dùng thay cho SHA này.
