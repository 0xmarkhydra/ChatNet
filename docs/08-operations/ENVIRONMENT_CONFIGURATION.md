---
document_id: OPS-ENV-001
title: Cấu hình môi trường ChatNet
version: 1.1.0
status: Draft
owner: Platform Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-15
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Cấu hình môi trường ChatNet

| Nhóm | Biến hoặc nguồn | Khi nào cần |
|---|---|---|
| Auth và dữ liệu | `JWT_SECRET`, `OTP_PEPPER`, `DATABASE_URL`, `REDIS_URL` | Runtime backend. Mỗi môi trường dùng cấu hình riêng, không dùng mặc định demo cho production |
| Xoay vòng khóa | `JWT_SECRET_PREVIOUS`, `JWT_SECRET_PREVIOUS_UNTIL`, `OTP_PEPPER_PREVIOUS`, `OTP_PEPPER_PREVIOUS_UNTIL` | Chỉ khi đổi khóa: khóa cũ chỉ dùng để xác minh đến hạn RFC 3339; mọi dịch vụ backend phải nhận cùng giá trị. Xem [xác thực và phiên](../04-backend/AUTHENTICATION_AND_SESSIONS.md) |
| Xác thực hai lớp (TOTP) | `CHATNET_TOTP_ENCRYPTION_KEY` | Khóa riêng của backend, Base64 chuẩn của 32 byte ngẫu nhiên. Compose mặc định rỗng; thiếu khóa thì không cho thiết lập TOTP. Chỉ cung cấp từ kho bí mật của môi trường. |
| Email | `RESEND_API_KEY`, `RESEND_API_BASE_URL`, `CHATNET_EMAIL_FROM` | OTP thật cần nhà cung cấp và sender hợp lệ |
| Dịch văn bản | `AI_PROVIDER`, `AI_API_KEY`, `AI_BASE_URL`, `AI_MODEL`, `AI_API_STYLE`, `AI_AUTH_HEADER`, `AI_AUTH_SCHEME` | [Translate service](../../backend/cmd/translate/main.go) |
| Gọi và dịch thoại | `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `GEMINI_API_KEY` | Compose ở baseline truyền ba biến LiveKit nhưng không truyền `GEMINI_API_KEY`. Để kiểm dịch thoại trên môi trường QA, cần tiêm biến này riêng vào tiến trình/container backend. Chỉ đặt biến trong shell hoặc `.env` không tự làm Compose truyền vào container |
| Media | `S3_ENDPOINT`, `S3_REGION`, `S3_BUCKET`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY`, `S3_FORCE_PATH_STYLE`, `MEDIA_PUBLIC_ORIGIN` | Dùng bucket thử nghiệm cho QA |
| Push | `ONESIGNAL_APP_ID`, `ONESIGNAL_REST_API_KEY`, `CHATNET_WEB_URL` | Provider push và liên kết mở ứng dụng |
| Gateway | `AUTH_URL`, `CHAT_URL`, `FEED_URL`, `TRANSLATE_URL`, `CALL_URL`, `PORT` | [Backend runner](../../backend-run.sh) đặt các upstream URL của Gateway trỏ về loopback trong cùng container. Không phải cấu hình bind của các dịch vụ |
| Web | `VITE_API_URL`, `VITE_API_PROXY`, `BACKEND_URL`, `PORT` | Hai biến Vite dành cho build/dev, có thể xuất hiện trong bundle. Hai biến còn lại dành cho Nginx |
| Desktop | [Main](../../desktop/src/main.cjs), [package](../../desktop/package.json) | Main chọn API origin theo mode. Chứng chỉ và khóa ký nằm ngoài repo |

Đối chiếu [Compose](../../docker-compose.yml) và nơi thực sự đọc biến. Khi thay đổi, ghi owner, môi trường, nơi tiêm biến và cách xác minh. Không lưu giá trị bí mật trong docs hoặc log.

## Runtime: phần bổ sung và ranh giới triển khai

| Biến | Nơi đọc và hành vi tại baseline |
|---|---|
| `REDIS_ADDR` | Fallback địa chỉ trong [redisx](../../backend/internal/redisx/redis.go) khi không có `REDIS_URL`. Compose cấp `REDIS_URL`. |
| `RAILWAY_ENVIRONMENT`, `RAILWAY_PROJECT_ID` | Cùng với `DATABASE_URL`, chặn fallback đọc file .env cục bộ của Auth. Khi fallback được phép, Auth chỉ đọc ba biến email đã liệt kê, không nhập URL database/Redis hoặc secret JWT từ file. [Nguồn](../../backend/cmd/auth/local_mail_env.go). |
| `STATIC_DIR` | Tùy chọn thư mục phục vụ SPA của [Gateway](../../backend/cmd/gateway/main.go); ảnh frontend riêng dùng Nginx. |
| `GEMINI_INTERPRETATION_MODEL` | Tùy chọn model cho interpretation; cần `GEMINI_API_KEY` khi sử dụng. Hai biến không được chuyển vào container backend bởi Compose mặc định. [Nguồn](../../backend/cmd/call/interpretation.go). |
| `TRAVEL_BOUNDARIES_PATH` | Feed dùng snapshot nhúng theo mặc định; override là JSON/JSON.gz đã chuẩn hóa, chỉ đọc. Override lỗi làm phần thống kê địa lý không khả dụng, không phải chỉ dẫn sửa dữ liệu Travel trong database. [Nguồn](../../backend/cmd/feed/main.go), [dữ liệu địa lý](../../backend/cmd/feed/traveldata/README.md). |
| `MEDIA_ORPHAN_CLEANUP_ENABLED` | Chat chỉ chạy bộ dọn media mồ côi khi bật rõ bằng giá trị `true` và có object store. [Nguồn](../../backend/cmd/chat/media_cleanup.go). |
| `REMOVE_BG_API_KEY` | Tích hợp gỡ nền sticker phía Chat; không thuộc cài đặt client. [Nguồn](../../backend/cmd/chat/sticker_ai.go). |
| `CHATNET_E2EE_EXPERIMENTAL`, `CHATNET_E2EE_AUTO_DEFAULT` | Cờ server của pilot MLS; auto-default cần cả hai bằng `1`. Đọc [Auth](../../backend/cmd/auth/e2ee_devices.go) và [Chat](../../backend/cmd/chat/e2ee_mls.go) trước khi đổi; không diễn giải thành E2EE toàn hệ thống. |

Không coi [.env.example](../../.env.example) là danh sách runtime đầy đủ hay hợp đồng truyền biến vào mọi container. Các biến server nêu trên phải được tiêm vào tiến trình cần chúng; kiểm danh sách `environment` thực tế trong [Compose](../../docker-compose.yml). Giá trị phát triển trong code/Compose không phải cấu hình an toàn cho production. Các mẫu cấu hình không xác nhận provider đã bật hoặc hoạt động.

## Client/build và proxy

- React/Vite: `VITE_API_URL` ưu tiên khi chọn API; nếu bỏ trống, `VITE_API_PROXY=1` chọn cùng origin, nếu không dùng mặc định của client. `CHATNET_API_PROXY_TARGET` cấu hình proxy dev của Vite. [Client config](../../frontend/src/shared/lib/config.ts), [Vite](../../frontend/vite.config.ts).
- `VITE_GIPHY_API_KEY`, `VITE_JAMENDO_CLIENT_ID` dùng cho nội dung tích hợp; `VITE_STORY_REPLY_REFERENCE` bật tham chiếu story có cấu trúc. Các cờ `VITE_FEED_CREATE_IDEMPOTENCY`, `VITE_FEED_CREATE_PERSISTENCE` và `VITE_FEED_CREATE_REPLAY` điều khiển các phần khác nhau của tạo bài và khôi phục. Chúng có thể xuất hiện trong bundle; không đưa secret của provider backend vào `VITE_*`. [Dockerfile](../../Dockerfile.frontend), [story](../../frontend/src/features/feed/hooks/useStoryActions.ts), [journal](../../frontend/src/shared/lib/feedCreateJournal.ts), [mutation engine](../../frontend/src/shared/lib/mutationEngine.ts).
- Flutter: `API_URL` và `WEB_URL` là `--dart-define`; bản web container yêu cầu API HTTPS tại build. `GIPHY_API_KEY` là define của picker, không phải biến server và không được Dockerfile này cấp. `PORT` chọn cổng Nginx runtime. [API client](../../mobile/lib/api.dart), [picker](../../mobile/lib/presentation/chat_rich_media.dart), [Dockerfile](../../mobile/Dockerfile).
### Vận hành khóa TOTP

- Giữ khóa ổn định và sao lưu an toàn. Đổi hoặc mất khóa làm mã TOTP của các tài khoản đã bật không dùng được nữa; chỉ mã dự phòng còn hiệu lực.
- Không ghi khóa thật vào repo, tài liệu hoặc log. Chỉ cho người dùng thật bật 2FA sau khi Web và mobile có màn nhập mã.

## Lịch sử thay đổi

- 1.0.0 (2026-11-19) — Bản nháp đầu tiên theo baseline.

- 1.1.0 (2026-12-15) — Bổ sung kiểm kê biến server, feature flag, client build và ranh giới Compose.
