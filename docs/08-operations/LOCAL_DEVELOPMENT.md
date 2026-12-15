---
document_id: OPS-DEV-001
title: Chạy ChatNet trên máy phát triển
version: 1.1.0
status: Draft
owner: Platform Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Chạy ChatNet trên máy phát triển

## Stack Docker Compose

Từ thư mục gốc repository, chạy `docker compose up --build`, mở `http://localhost:8080`, kiểm `/api/health` và xem `docker compose logs --tail=100 backend frontend` nếu lỗi. Cần Git, Docker Engine hoặc Desktop có Compose và cổng host 8080 chưa bị chiếm. Cấu hình các tích hợp thử nghiệm theo [Environment](ENVIRONMENT_CONFIGURATION.md). Health không xác nhận OTP, push, LiveKit hoặc dịch AI hoạt động.

Dừng bằng `docker compose down` để giữ volume. **`make reset` và `docker compose down -v` xóa dữ liệu volume local.** Không cần reset volume để áp dụng [migration](../04-backend/DATABASE_MIGRATIONS.md).

## Chạy từng thành phần

| Thành phần | Lệnh và điều kiện |
|---|---|
| Go | Trong `backend/`, chạy `go test ./...`. Các ca integration cần PostgreSQL/Redis riêng, xem [CI](../07-quality/CI_QUALITY_GATES.md) |
| React | Trong `frontend/`, chạy `npm ci`, `npm run dev`, `npm run lint`, `npm run check:architecture`, `npm run test:unit`, `npm run build`. CI chọn Node 24 |
| Electron | Cài dependencies ở cả `frontend/` và `desktop/`. Trong `desktop/`, chạy `npm run dev:web` rồi `npm run dev` ở cửa sổ riêng. Dùng `npm test` hoặc `npm run check` để kiểm |
| Flutter | Trong `mobile/`, chạy `flutter pub get`, `flutter analyze`, `flutter test`. Chọn SDK theo [pubspec](../../mobile/pubspec.yaml) |

Nguồn đối chiếu gồm [Compose](../../docker-compose.yml), [Makefile](../../Makefile) và package scripts. Đây là hướng dẫn, không phải nhật ký đã chạy.

## Xác nhận backend đích trước khi thử

Mặc định [Compose](../../docker-compose.yml) build app React với `VITE_API_PROXY=0` và một API URL online. Bản UI trên `localhost:8080` vì vậy có thể gửi API trực tiếp tới origin đó, dù `http://localhost:8080/api/health` được Nginx chuyển đến backend trong Compose. Dùng Browser Network để kiểm origin trước khi đăng nhập hay thử thao tác ghi. Khi cần React dùng API local qua Nginx, đặt build args `VITE_API_URL` rỗng và `VITE_API_PROXY=1` trong Compose override riêng, rồi rebuild image và xác minh request cùng origin; chỉ bỏ biến trong shell không đủ để thay giá trị mặc định Compose. [Client config](../../frontend/src/shared/lib/config.ts), [Nginx](../../frontend-nginx.conf.template).

Flutter Web là build riêng từ `mobile/`; image pin Flutter 3.50.0 và có smoke test định tuyến riêng. Xem [Dockerfile](../../mobile/Dockerfile), [runbook Flutter](../../mobile/RAILWAY.md) và [CI](../../.github/workflows/flutter-web-ci.yml). Không chạy các bước Railway khi chỉ xác minh local.

## Lịch sử thay đổi

- 1.0.0 (2026-11-19) — Bản nháp đầu tiên theo baseline.

- 1.1.0 (2026-12-15) — Làm rõ origin API React trong Compose và cách phân biệt Flutter Web.
