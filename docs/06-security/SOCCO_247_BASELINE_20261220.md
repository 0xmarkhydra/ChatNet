# SOCCO-247 — Kết quả quét bảo mật

Ngày 2026-12-20. Quét snapshot source, không quét lịch sử Git hoặc hệ thống đang chạy.

| Nhánh | SHA |
| --- | --- |
| origin/main | `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9` |
| refactor/solid | `d8e320826ed0369a6acca854f179d37e73104465` |

| Công cụ | main | solid |
| --- | --- | --- |
| Gitleaks 8.24.3 | 7 dấu hiệu | 7 dấu hiệu |
| govulncheck 1.10.0 | 12 ID có trace hàm | 12 ID có trace hàm |
| OSV Critical | 14 | 14 |
| OSV High | 38 | 38 |
| OSV chưa có điểm | 27 | 27 |
| gosec 2.30.0 HIGH | 13 | 12 |
| Semgrep 1.190.0 | 35 phát hiện, 21 lỗi quét | 31 phát hiện, 25 lỗi quét |

OSV quét manifest Go, npm và Flutter. Cảnh báo chưa xác nhận khả năng khai thác. Semgrep dùng bộ quy tắc `p/default`; lỗi quét gồm timeout hoặc phân tích một phần.

Chi tiết và việc phân loại được lưu trong SOCCO-247 trên Plane. Cần xử lý cảnh báo Critical/High và quét lại.
