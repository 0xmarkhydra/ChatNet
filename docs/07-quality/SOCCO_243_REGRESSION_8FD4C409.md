# SOCCO-243 — Hồi quy tại 8fd4c409

SHA nguồn sạch: `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`. Các phần chạy độc lập trên cùng checkout. Báo cáo này không xác nhận SHA main hoặc bản triển khai.

| Phần | Kết quả | Bằng chứng |
| --- | --- | --- |
| Web | FAIL | `npm --prefix frontend run -s test:unit`: 1.743 đạt, 7 lỗi trên 1.750 test. Sáu timeout, một assertion tại ProfilePage. i18n, lint, architecture, Tailwind policy và build đều PASS khi chạy trực tiếp. Runner Windows BLOCKED ở lệnh npm do spawn trả ENOENT. |
| Go | PASS đơn vị, BLOCKED tích hợp | `go test -json -count=1 -p 1 ./...`: 542 test/subtest đạt, 0 lỗi, 84 skip. Không có PostgreSQL/Redis thử nghiệm riêng. Không cung cấp địa chỉ dịch vụ thật. |
| Flutter | PASS test, BLOCKED cài plugin | `flutter test --no-pub --concurrency=2 --timeout=30s --reporter=expanded`: 789/789 đạt. `flutter pub get --offline --enforce-lockfile` thoát 1 do Windows thiếu quyền symlink. |
| Desktop | PASS | `npm --prefix desktop test`: 86 đạt, 1 skip, 0 lỗi. |

Không kết luận toàn bộ hồi quy PASS. Cần xử lý 7 lỗi Web và chạy Go với PostgreSQL/Redis riêng để xác minh tích hợp. Chưa xác minh cài plugin Flutter trên Windows.