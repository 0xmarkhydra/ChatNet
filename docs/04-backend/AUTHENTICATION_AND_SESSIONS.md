---
document_id: BE-AUTH-001
title: Authentication and Session Management
version: 1.2.0
status: Draft
owner: Identity and Backend Engineering
baseline_commit: 16071abb866ca2483818fd154038063e6f3d56fd
last_updated: 2026-12-19
normative_basis: "ISO/IEC/IEEE 12207:2026"
---

# Authentication and Session Management

## Tóm tắt

Auth quản lý đăng nhập, OTP và phiên. Đối chiếu middleware theo route: xác thực chữ ký JWT và kiểm trạng thái phiên trên server là hai mức khác nhau.

## 1. Service ownership

Authentication is implemented in backend/cmd/auth and shared backend/internal/authx. Auth service initializes PostgreSQL, Redis, JWT configuration, OTP pepper and the configured email provider.

## 2. Registration and verification

The Auth service exposes registration start, verification and resend operations, with equivalent email-prefixed aliases. The source defines a 10-minute signup verification TTL.

The source also applies rate limits:
- registration start: per-email and per-IP windows;
- verification: per-token and per-IP windows;
- resend: per-token and per-IP windows;
- login: per-email and per-IP windows.

The exact numeric limits are implementation details and must be rechecked against auth/main.go before tuning or documenting an external SLA.

## 3. Login and session lifecycle

The service exposes login, refresh, logout, current-user, session-status and managed-session operations. Session records are stored in PostgreSQL in auth_sessions. Shared middleware validates authenticated context for protected operations and includes cached session checks backed by Redis.

Clients must treat the server response as authoritative. Ở route dùng middleware kiểm phiên, local state và JWT còn hạn không thay thế kiểm trạng thái phiên. Những route chỉ dùng middleware xác thực JWT, ví dụ [Marketplace](../../backend/cmd/feed/marketplace.go), không được mô tả là kiểm thu hồi phiên giống các route dùng `CachedSessionMiddleware`.

## 4. E2EE device endpoints

Auth also exposes:
- challenge creation;
- device registration and revocation;
- device listing;
- user device listing;
- KeyPackage publication and claim.

These routes support the experimental E2EE/MLS workstream. Their presence does not establish production key transparency, device recovery or full group rekey behavior. See [E2EE/MLS status](../06-security/E2EE_MLS_STATUS.md).

## 5. Security requirements

1. JWT signing secrets and OTP pepper MUST be provided through secure environment configuration.
2. Email-provider credentials MUST remain server-side.
3. Verification tokens and login inputs MUST be rate-limited.
4. Quyền dựa trên phiên đã thu hồi phải bị từ chối ở route dùng middleware kiểm phiên. Điểm chưa bao phủ của JWT-only phải được ghi và xác minh riêng.
5. Session identifiers and tokens MUST NOT be written to application logs.
6. Desktop credentials MUST use the native vault flow and must not be copied into renderer-managed persistent storage without a reviewed design.
7. A client must not treat local session restoration as proof that a session remains active.

## 6. Environment variables

| Variable | Purpose |
|---|---|
| DATABASE_URL | PostgreSQL connection |
| REDIS_URL or REDIS_ADDR | Redis connection, according to service configuration |
| JWT_SECRET | JWT signing/verification secret |
| OTP_PEPPER | Additional secret used for OTP-related hashing |
| JWT_SECRET_PREVIOUS, JWT_SECRET_PREVIOUS_UNTIL | Retired JWT secrets (comma-separated) still accepted for verification until the RFC 3339 deadline |
| OTP_PEPPER_PREVIOUS, OTP_PEPPER_PREVIOUS_UNTIL | Retired OTP peppers still accepted until the deadline; without `OTP_PEPPER`, the JWT rotation applies |
| RESEND_API_KEY | Email provider credential |
| RESEND_API_BASE_URL | Email provider base URL |
| CHATNET_EMAIL_FROM | Sender identity |

The exact fallback behavior is implementation-specific. Do not rely on development defaults in production.

### Secret rotation and handover

Rotating `JWT_SECRET` or `OTP_PEPPER` must not sign out existing users. Set the new value as the current secret, move the old one to `*_PREVIOUS` and choose `*_PREVIOUS_UNTIL`:

- New access tokens, media tickets, media relay tokens and OTP hashes are always created with the current secret.
- Until the deadline, [JWT handling](../../backend/internal/authx/jwt.go) and the media ticket checks also accept the retired secrets ([rotation](../../backend/internal/authx/rotation.go)). Every service that verifies JWTs installs the same rotation at start-up and refuses to start when a retired secret has no valid deadline or equals the current secret.
- Refresh tokens are stored as hashes in `auth_sessions` and do not depend on `JWT_SECRET`, so a client holding an old access token simply refreshes and receives a token signed with the new secret.
- A deadline of at least 25 hours covers the 24-hour access token lifetime; one hour covers media tickets, 10 minutes covers OTPs. After the deadline, remove the `*_PREVIOUS` variables.
- Passwords use bcrypt without a pepper and are unaffected by either rotation.

## 7. Verification

Relevant tests include Auth service tests, frontend session checks and Desktop session/auth tests. The current documentation task did not execute these tests.

See [Test catalog](../07-quality/TEST_CATALOG.md) and [Environment configuration](../08-operations/ENVIRONMENT_CONFIGURATION.md).

## Status probe and development defaults

The [Auth entry point](../../backend/cmd/auth/main.go) registers `GET /api/auth/session/status` under `CachedSessionMiddleware`; it is intended to check validity without refreshing tokens or loading the current-user profile. Revocation behavior depends on the middleware at the route, not on the presence of an Authorization header. Inspect [shared session handling](../../backend/internal/authx/session.go) and [JWT handling](../../backend/internal/authx/jwt.go). Auth has a development JWT fallback and uses its configured JWT secret as the fallback for `OTP_PEPPER`; neither development fallback is an acceptable production configuration. [Environment helper](../../backend/internal/config/config.go).

## Lịch sử thay đổi

- 1.0.0 (2026-11-19) — Chuẩn hóa nội dung và đối chiếu baseline.
- 1.1.0 (2026-12-15) — Reconciled implementation and scope against 16071abb.
- 1.2.0 (2026-12-19) — Thêm xoay vòng JWT_SECRET và OTP_PEPPER có hạn chuyển giao.
