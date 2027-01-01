---
document_id: OPS-ENV-001
title: Environment Configuration
version: 1.2.1
status: Draft
owner: Platform Engineering
baseline_commit: a868c2c7182a1fbb1321e57047820b256cd67005
last_updated: 2026-12-31
normative_basis: "ISO/IEC/IEEE 12207:2026, ISO/IEC/IEEE 15289:2019"
---

# Environment Configuration

## Summary

Separate build-time settings, runtime configuration, test fixtures and credentials. Keep secret values out of documentation and evidence.

## 1. Scope and audience

Operators, service owners and release engineers. See [Compose](../../docker-compose.yml#L1).

## 2. Configuration groups

| Group | Variables or source | Use |
|---|---|---|
| Identity and data | `JWT_SECRET`, `OTP_PEPPER`, `DATABASE_URL`, `REDIS_URL` | Use separate runtime values per environment. Never rely on demo defaults in production. |
| Rotation | `JWT_SECRET_PREVIOUS`, `JWT_SECRET_PREVIOUS_UNTIL`, `OTP_PEPPER_PREVIOUS`, `OTP_PEPPER_PREVIOUS_UNTIL` | Old values are verification-only until the RFC 3339 cutoff. Coordinate all services. See [session handling](../04-backend/AUTHENTICATION_AND_SESSIONS.md). |
| TOTP | `CHATNET_TOTP_ENCRYPTION_KEY` | Use a separate server-side key supplied by the secret manager. Supply 32 random bytes in standard Base64. Missing configuration disables setup. |
| Email | `RESEND_API_KEY`, `RESEND_API_BASE_URL`, `CHATNET_EMAIL_FROM` | Real OTP delivery requires an authorized sender and provider. |
| Text translation | `AI_PROVIDER`, `AI_API_KEY`, `AI_BASE_URL`, `AI_MODEL`, `AI_API_STYLE`, `AI_AUTH_HEADER`, `AI_AUTH_SCHEME` | Configure the server adapter and provider. Keep credentials out of client builds. |
| Calls and speech | `LIVEKIT_URL`, `LIVEKIT_API_KEY`, `LIVEKIT_API_SECRET`, `GEMINI_API_KEY` | Verify LiveKit and interpretation settings independently. Default Compose wiring does not prove provider readiness. |
| Media | `S3_ENDPOINT`, `S3_REGION`, `S3_BUCKET`, `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY`, `S3_FORCE_PATH_STYLE`, `MEDIA_PUBLIC_ORIGIN` | Confirm account, bucket, region and addressing mode on a disposable object store before testing. |
| Push | `ONESIGNAL_APP_ID`, `ONESIGNAL_REST_API_KEY`, `CHATNET_WEB_URL` | Verify notification delivery and the destination origin separately. |
| Gateway | `AUTH_URL`, `CHAT_URL`, `FEED_URL`, `TRANSLATE_URL`, `CALL_URL`, `PORT` | The [process launcher](../../backend-run.sh) and individual services must agree on addresses and ports. |
| Web | `VITE_API_URL`, `VITE_API_PROXY`, `BACKEND_URL`, `PORT` | Build-time Vite settings can reach the client bundle. The runtime reverse proxy has separate settings. |
| Desktop | [Main](../../desktop/src/main.cjs), [package](../../desktop/package.json) | Confirm the origin selected by the packaged main process before signing in. |

## 3. Runtime boundaries

- [Redis](../../backend/internal/redisx/redis.go) can use REDIS_ADDR when REDIS_URL is absent. Compose supplies REDIS_URL.
- RAILWAY_ENVIRONMENT, RAILWAY_PROJECT_ID or DATABASE_URL prevent [local mail fallback](../../backend/cmd/auth/local_mail_env.go). Permitted fallback reads only email settings.
- [Gateway](../../backend/cmd/gateway/main.go) can use STATIC_DIR for an SPA. The separate frontend image uses Nginx.
- [Interpretation](../../backend/cmd/call/interpretation.go) uses GEMINI_API_KEY with optional GEMINI_INTERPRETATION_MODEL. Verify service configuration separately from Compose.
- [Travel geography](../../backend/cmd/feed/traveldata/README.md) defaults to the embedded snapshot. TRAVEL_BOUNDARIES_PATH accepts a normalized read-only JSON or JSON.gz override. An invalid override can disable statistics.
- [Orphan cleanup](../../backend/cmd/chat/media_cleanup.go) requires object storage and MEDIA_ORPHAN_CLEANUP_ENABLED=true. REMOVE_BG_API_KEY belongs to the [sticker service](../../backend/cmd/chat/sticker_ai.go).
- CHATNET_E2EE_EXPERIMENTAL and CHATNET_E2EE_AUTO_DEFAULT must both be 1 for automatic pilot defaults. Check [Auth](../../backend/cmd/auth/e2ee_devices.go) and [Chat](../../backend/cmd/chat/e2ee_mls.go) before changing either flag.

## 4. Client build and proxy

[Client configuration](../../frontend/src/shared/lib/config.ts) prioritizes VITE_API_URL. When empty, VITE_API_PROXY=1 selects same-origin requests. CHATNET_API_PROXY_TARGET controls the [development proxy](../../frontend/vite.config.ts). [Compose](../../docker-compose.yml#L78) defaults to a cloud API even when the local proxy targets backend:8080. Verify the actual browser request origin before any write.

VITE_GIPHY_API_KEY, VITE_JAMENDO_CLIENT_ID and VITE_STORY_REPLY_REFERENCE affect media integration. Never put server credentials in VITE_* settings. Flutter has its own [build configuration](../05-clients/MOBILE_FLUTTER.md#3-api-configuration).

**Feed create recovery release gate:** Web `VITE_FEED_CREATE_IDEMPOTENCY`, `VITE_FEED_CREATE_PERSISTENCE` and `VITE_FEED_CREATE_REPLAY` are separate build flags and default to disabled when unset. Flutter equivalents are `FEED_CREATE_IDEMPOTENCY`, `FEED_CREATE_PERSISTENCE` and `FEED_CREATE_REPLAY` (`bool.fromEnvironment`, false by default). Keep all three disabled in production until the owner separately approves rollout after verifying receipt migrations, API compatibility, lost-acknowledgement and session-isolation tests, recovery UX and storage/privacy review in an isolated environment. Local synthetic tests may opt in for their own process only. Do not infer deployed flag values from source defaults or let a receipt migration automatically enable a client flag. See [Feed contract](../04-backend/SOCIAL_FEED.md#topics-and-new-write-contracts).

## 5. Go environment inventory

Each row links one static reference. Dynamic names, deployment secrets, indirect configuration and build variables require separate checks. The table deliberately omits values.

| Name | Source |
|---|---|
| `AI_API_KEY` | [backend/cmd/translate/main.go:55](../../backend/cmd/translate/main.go#L55) |
| `AI_API_STYLE` | [backend/cmd/translate/main.go:58](../../backend/cmd/translate/main.go#L58) |
| `AI_AUTH_HEADER` | [backend/cmd/translate/main.go:60](../../backend/cmd/translate/main.go#L60) |
| `AI_AUTH_SCHEME` | [backend/cmd/translate/main.go:61](../../backend/cmd/translate/main.go#L61) |
| `AI_BASE_URL` | [backend/cmd/translate/main.go:56](../../backend/cmd/translate/main.go#L56) |
| `AI_MODEL` | [backend/cmd/translate/main.go:57](../../backend/cmd/translate/main.go#L57) |
| `AI_PROVIDER` | [backend/cmd/translate/main.go:59](../../backend/cmd/translate/main.go#L59) |
| `AUTH_TRUSTED_PROXY_CIDRS` | [backend/cmd/auth/main.go:56](../../backend/cmd/auth/main.go#L56) |
| `AUTH_URL` | [backend/cmd/gateway/main.go:27](../../backend/cmd/gateway/main.go#L27) |
| `CALL_URL` | [backend/cmd/gateway/main.go:31](../../backend/cmd/gateway/main.go#L31) |
| `CHATNET_E2EE_AUTO_DEFAULT` | [backend/cmd/chat/e2ee_mls.go:157](../../backend/cmd/chat/e2ee_mls.go#L157) |
| `CHATNET_E2EE_EXPERIMENTAL` | [backend/cmd/auth/e2ee_devices.go:47](../../backend/cmd/auth/e2ee_devices.go#L47) |
| `CHATNET_EMAIL_FROM` | [backend/cmd/auth/local_mail_env.go:30](../../backend/cmd/auth/local_mail_env.go#L30) |
| `CHATNET_SAMPLE_PASSWORD` | [backend/cmd/sample-data/main.go:401](../../backend/cmd/sample-data/main.go#L401) |
| `CHATNET_TEST_DATABASE_URL` | [backend/internal/routecontract/credentials.go:56](../../backend/internal/routecontract/credentials.go#L56) |
| `CHATNET_TEST_REDIS_ADDR` | [backend/internal/routecontract/credentials.go:56](../../backend/internal/routecontract/credentials.go#L56) |
| `CHATNET_TOTP_ENCRYPTION_KEY` | [backend/cmd/auth/main.go:83](../../backend/cmd/auth/main.go#L83) |
| `CHATNET_WEB_URL` | [backend/cmd/call/main.go:79](../../backend/cmd/call/main.go#L79) |
| `CHAT_LOCK_PEPPER` | [backend/cmd/chat/chat_lock.go:38](../../backend/cmd/chat/chat_lock.go#L38) |
| `CHAT_URL` | [backend/cmd/call/main.go:80](../../backend/cmd/call/main.go#L80) |
| `DATABASE_URL` | [backend/cmd/auth/local_mail_env.go:55](../../backend/cmd/auth/local_mail_env.go#L55) |
| `FEED_URL` | [backend/cmd/gateway/main.go:29](../../backend/cmd/gateway/main.go#L29) |
| `GEMINI_API_KEY` | [backend/cmd/call/interpretation.go:68](../../backend/cmd/call/interpretation.go#L68) |
| `GEMINI_INTERPRETATION_MODEL` | [backend/cmd/call/interpretation.go:109](../../backend/cmd/call/interpretation.go#L109) |
| `JWT_SECRET` | [backend/cmd/auth/main.go:76](../../backend/cmd/auth/main.go#L76) |
| `LIVEKIT_API_KEY` | [backend/cmd/call/main.go:77](../../backend/cmd/call/main.go#L77) |
| `LIVEKIT_API_SECRET` | [backend/cmd/call/main.go:78](../../backend/cmd/call/main.go#L78) |
| `LIVEKIT_URL` | [backend/cmd/call/main.go:76](../../backend/cmd/call/main.go#L76) |
| `MEDIA_ORPHAN_CLEANUP_ENABLED` | [backend/cmd/chat/media_cleanup.go:21](../../backend/cmd/chat/media_cleanup.go#L21) |
| `MEDIA_PUBLIC_ORIGIN` | [backend/cmd/chat/media_access.go:45](../../backend/cmd/chat/media_access.go#L45) |
| `ONESIGNAL_APP_ID` | [backend/cmd/auth/main.go:89](../../backend/cmd/auth/main.go#L89) |
| `ONESIGNAL_REST_API_KEY` | [backend/cmd/auth/main.go:89](../../backend/cmd/auth/main.go#L89) |
| `ONESIGNAL_SILENT_ANDROID_CHANNEL_ID` | [backend/internal/onesignalx/client.go:41](../../backend/internal/onesignalx/client.go#L41) |
| `OTP_PEPPER` | [backend/cmd/auth/main.go:84](../../backend/cmd/auth/main.go#L84) |
| `PORT` | [backend/cmd/auth/main.go:104](../../backend/cmd/auth/main.go#L104) |
| `RAILWAY_ENVIRONMENT` | [backend/cmd/auth/local_mail_env.go:56](../../backend/cmd/auth/local_mail_env.go#L56) |
| `RAILWAY_PROJECT_ID` | [backend/cmd/auth/local_mail_env.go:57](../../backend/cmd/auth/local_mail_env.go#L57) |
| `CHATNET_CONTACTS_ENTITY_PILOT` | [backend/cmd/chat/entity_contacts.go](../../backend/cmd/chat/entity_contacts.go) |
| `REDIS_ADDR` | [backend/internal/redisx/redis.go:22](../../backend/internal/redisx/redis.go#L22) |
| `REDIS_URL` | [backend/internal/redisx/redis.go:16](../../backend/internal/redisx/redis.go#L16) |
| `REMOVE_BG_API_KEY` | [backend/cmd/chat/sticker_ai.go:84](../../backend/cmd/chat/sticker_ai.go#L84) |
| `RESEND_API_BASE_URL` | [backend/cmd/auth/local_mail_env.go:30](../../backend/cmd/auth/local_mail_env.go#L30) |
| `RESEND_API_KEY` | [backend/cmd/auth/local_mail_env.go:30](../../backend/cmd/auth/local_mail_env.go#L30) |
| `S3_ACCESS_KEY_ID` | [backend/internal/objectstore/s3.go:65](../../backend/internal/objectstore/s3.go#L65) |
| `S3_BUCKET` | [backend/internal/objectstore/s3.go:63](../../backend/internal/objectstore/s3.go#L63) |
| `S3_ENDPOINT` | [backend/internal/objectstore/s3.go:48](../../backend/internal/objectstore/s3.go#L48) |
| `S3_FORCE_PATH_STYLE` | [backend/internal/objectstore/s3.go:55](../../backend/internal/objectstore/s3.go#L55) |
| `S3_REGION` | [backend/internal/objectstore/s3.go:64](../../backend/internal/objectstore/s3.go#L64) |
| `S3_SECRET_ACCESS_KEY` | [backend/internal/objectstore/s3.go:66](../../backend/internal/objectstore/s3.go#L66) |
| `SEED_PASSWORD` | [backend/internal/devseed/seed/main.go:36](../../backend/internal/devseed/seed/main.go#L36) |
| `STATIC_DIR` | [backend/cmd/gateway/main.go:111](../../backend/cmd/gateway/main.go#L111) |
| `TESTFLIGHT_ISSUER_ID` | [backend/cmd/auth/testflight.go:32](../../backend/cmd/auth/testflight.go#L32) |
| `TESTFLIGHT_KEY_ID` | [backend/cmd/auth/testflight.go:32](../../backend/cmd/auth/testflight.go#L32) |
| `TESTFLIGHT_PRIVATE_KEY` | [backend/cmd/auth/testflight.go:33](../../backend/cmd/auth/testflight.go#L33) |
| `TRANSLATE_URL` | [backend/cmd/gateway/main.go:30](../../backend/cmd/gateway/main.go#L30) |
| `TRAVEL_BOUNDARIES_PATH` | [backend/cmd/feed/main.go:61](../../backend/cmd/feed/main.go#L61) |

## Verification and limitations

Run `node docs/03-interfaces/verify-inventory.cjs` from the repository root. Confirm the deployed configuration through authorized redacted records. Production settings: NOT RUN.

## Change history

- 1.2.1 (2026-12-31) — Clarified existing Feed recovery build defaults and rollout gate; no deployed configuration or approval changed.

- 1.2.0 (2026-12-30) — Updated the English specification, source references and verification boundaries for a868c2c7.
- 1.0.0 (2026-11-19) — Initial baseline draft.
- 1.1.0 (2026-12-15) — Expanded server variables, feature flags, client build settings and Compose boundaries.
