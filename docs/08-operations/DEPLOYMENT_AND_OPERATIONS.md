---
document_id: OPS-DEPLOY-001
title: Triển khai và vận hành ChatNet
version: 1.1.0
status: Draft
owner: Platform Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Triển khai và vận hành ChatNet

## Cấu trúc khai báo

Local dùng Compose với Nginx, backend, PostgreSQL và Redis. [Dockerfile backend](../../Dockerfile.backend) đóng gói Gateway cùng năm dịch vụ Auth, Chat, Feed, Translate và Call. [Backend runner](../../backend-run.sh) thoát khi một tiến trình con dừng. Việc tự khởi động lại phụ thuộc môi trường.

[Template Nginx](../../frontend-nginx.conf.template) chuyển `/api/` tới upstream, hỗ trợ WebSocket upgrade và tắt buffering cho luồng realtime. Default upstream trong image tham chiếu mạng riêng Railway, không chứng minh deployment đang chạy. Xem [sơ đồ triển khai](../02-architecture/DEPLOYMENT_ARCHITECTURE.md).

## Runbook

| Tín hiệu | Khoanh vùng | Xác nhận khôi phục |
|---|---|---|
| Web lỗi hoặc health không đạt | Đối chiếu release ID, log Nginx và Gateway, health từng service và dependency | Health và một luồng người dùng đại diện hoạt động |
| Chat không cập nhật | Đối chiếu ghi/ack với trạng thái tải lại, kiểm SSE reconnect, Redis và proxy | Hai phiên QA về cùng trạng thái server, không lặp tin |
| Media, gọi hoặc dịch lỗi | Kiểm tra network, provider và quyền bằng tài khoản QA. Lọc URL ký khỏi log | Luồng hợp lệ thành công, luồng không có quyền bị từ chối |
| Migration lỗi | Dừng rollout tiếp theo, lưu log đã lọc, kiểm tương thích schema | Phương án sửa hoặc rollback kiểm được trên staging |
| Cần khôi phục dữ liệu | Khôi phục bản backup trong môi trường cách ly, kiểm integrity và đo thời gian | Biên bản restore được owner xác nhận |

Hồ sơ rollout ghi SHA, build ID, migration, health, smoke và rollback. Chưa xác minh production, SLO, RPO, RTO hoặc on-call trong đợt docs.

## Phân biệt ảnh React và Flutter Web

- React/PWA dùng [Dockerfile.frontend](../../Dockerfile.frontend). Compose dùng API frontend mặc định hướng đến API đã cấu hình cho bản preview online, dù Nginx vẫn có upstream nội bộ `backend:8080`. Vì vậy truy cập trang local không chứng minh dữ liệu đang ở DB local. Xác minh origin API trước khi dùng dữ liệu thử nghiệm; xem [chạy local](LOCAL_DEVELOPMENT.md) và [cấu hình](ENVIRONMENT_CONFIGURATION.md).
- Flutter Web dùng [mobile/Dockerfile](../../mobile/Dockerfile) tại build context `mobile/`, SDK 3.50.0, WASM/assets tự lưu trữ, API/Web URL ở build time. [Nginx Flutter](../../mobile/nginx.conf.template) lấy `PORT`, phục vụ `/health`, SPA fallback cho route giao diện và 404 cho asset không tồn tại; bundle được revalidate. Đây là client khác, không tạo API hoặc DB mới.
- [Kiểm tra image Flutter](../../.github/workflows/flutter-web-ci.yml) tạo container và smoke test, không deploy. [Hướng dẫn Railway](../../mobile/RAILWAY.md) mô tả preview và điều kiện promotion; không dùng lịch sử preview để suy ra production đang chạy tại SHA này.
- [Gateway health](../../backend/cmd/gateway/main.go) trả 200 nếu năm URL health đều trả thành công, 503 nếu có dịch vụ degraded. [Runner](../../backend-run.sh) quản lý tiến trình; health tổng hợp không xác nhận end-to-end OTP, phát SSE, LiveKit, provider dịch hay quyền truy cập storage. Chạy smoke bằng tài khoản QA sau khi kiểm môi trường.
- [Dockerfile backend](../../Dockerfile.backend) không chạy SQL bằng cách quét thư mục legacy. Runner khởi động service, còn [bộ migration Go](../../backend/internal/database/migrate.go) nhúng và đăng ký migration của runtime, gồm `028_travel_passport.sql`; kiểm thay đổi dữ liệu trên staging trước rollout.

## Lịch sử thay đổi

- 1.0.0 (2026-11-19) — Bản nháp đầu tiên theo baseline.

- 1.1.0 (2026-12-15) — Phân biệt React/PWA với Flutter Web, proxy/health và migration khi triển khai.
