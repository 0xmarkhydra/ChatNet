# SOCCO-243 — Hồi quy bản tích hợp

Ngày chạy 2026-12-20. SHA nguồn `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`.
Các kết quả ban đầu dưới đây được chạy trước các thay đổi kiểm thử trên nhánh xử lý.

| Phần | Kết quả | Bằng chứng |
| --- | --- | --- |
| Web | FAIL | `npm run test:unit -- --reporter=dot`: 414/422 file đạt, 15 test lỗi, 6 lỗi môi trường Vitest. Có timeout và lỗi assertion tại Marketplace. |
| Go | PASS đơn vị, BLOCKED tích hợp | `go test ./...` đạt. Chạy `go test -count=1 -v ./cmd/chat ./cmd/feed ./internal/database -run Integration` có 57 test skip vì thiếu PostgreSQL/Redis thử nghiệm. Docker trả HTTP 500 khi gọi API. |
| Flutter | FAIL, chưa hoàn tất | `flutter pub get --offline --enforce-lockfile` báo thiếu quyền symlink trên Windows. `flutter test --no-pub` chạy được một phần nhưng có lỗi và dừng lâu tại test nhóm trong `mobile_parity_test.dart`. Lần chạy lại với 4 tiến trình và timeout 30 giây cũng chưa hoàn tất. |
| Desktop | PASS | `npm test`: 83 đạt, 1 skip trên SHA nguồn. Sau khi thêm test IPC, chạy lại đạt 85, 1 skip. |

Các lần Flutter bị dừng thủ công sau khi tiến độ đứng lâu ở cùng test. Chưa có kết quả đầy đủ.
Chưa có bằng chứng chạy PostgreSQL/Redis trong môi trường thử nghiệm hoặc CI trên SHA này.
Giữ SOCCO-243 ở In Progress cho đến khi xử lý lỗi và hoàn tất các phần còn thiếu.


## Lần đối chiếu bổ sung

SHA `5deb2efe61101904b64c6aa1c6dea490b0d8512c` của refactor/solid, worktree riêng.

| Phần | Kết quả | Bằng chứng |
| --- | --- | --- |
| Web | PASS | Vitest, 1.746 test đạt, 0 lỗi. |
| Go | PASS đơn vị, BLOCKED tích hợp | `go test -json -count=1 -p 1 ./...`: 520 đạt, 75 skip gồm subtest. Chưa có PostgreSQL/Redis riêng. |
| Flutter | PASS test, BLOCKED cài plugin | `flutter test --no-pub --concurrency=2 --timeout=30s --reporter=json`: 776 test hiển thị đạt. `flutter pub get --offline --enforce-lockfile` thoát 1 vì Windows thiếu quyền symlink. |
| Desktop | PASS | `node --test --test-reporter=tap test/*.test.cjs`: 86 đạt, 1 skip. |

Các kết quả trên chỉ áp dụng SHA solid đã ghi. Chưa xác minh test Go tích hợp với PostgreSQL/Redis. Không dùng kết quả này thay cho SHA main.
