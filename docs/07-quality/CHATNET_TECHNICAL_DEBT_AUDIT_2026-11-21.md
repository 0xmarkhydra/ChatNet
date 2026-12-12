# ChatNet — Technical Debt và Production Readiness Audit

- Ngày: 2026-11-21
- Phạm vi: Web/PWA, Go backend, PostgreSQL, Redis, Electron, Flutter, Docker, CI/CD, security, test, performance, operations.
- Chế độ: read-only. Audit không sửa code, không commit, không push.
- Giả định: production nhiều user đồng thời, SSE dài hạn, upload media, chat realtime và cuộc gọi.

## 1. Kết luận

**NO-GO production.**

Nền tảng có điểm tốt:

- Session DB-backed, có revoke và cache.
- Migration có advisory lock.
- Nhiều endpoint đã giới hạn request body.
- Electron có sandbox.
- Architecture check từng PASS trên 592 files.
- CI Web/backend/Docker đã có nhiều lane.

Blocker:

- Secret mặc định nguy hiểm.
- Token có thể lộ qua URL/log và localStorage.
- Rate limit có thể bị giả IP.
- Translation API thiếu quota.
- UI có lỗi P1 ở auth và notification overlay.
- Android release dùng debug signing.
- Desktop CI không bảo vệ đầy đủ branch chính.
- CI có script mismatch và Docker infrastructure failure.
- Native Electron, Flutter, Go test chưa có evidence hiện tại.
- Clean-code debt lớn.
- Thiếu coverage gate, SLO, backup restore và observability evidence.

Đánh giá theo OWASP, WCAG 2.2, 12-factor, Go/React maintainability. Đây là audit kỹ thuật, không phải chứng nhận compliance.

## 2. Evidence snapshot

- Local HEAD: 05a3caa.
- origin/toan-nguyen-dev: 0211e0b.
- Local branch behind remote: 164 commits.
- Working tree dirty: 13 files, gồm quality docs, frontend baseline/script và Flutter generated files.
- git diff --check: PASS; chỉ có cảnh báo LF/CRLF.
- go test ./...: NOT RUN; máy không có go trong PATH.
- Architecture check: PASS, 592 files.
- CI run cũ: Web/backend/Docker lanes PASS.
- CI run mới: Docker unexpected EOF; Android FAIL; Desktop/Go/Flutter NOT RUN.
- Windows Electron native: NOT RUN, thiếu desktop/node_modules/electron.
- Local lint/unit/build: BLOCKED hoặc timeout trong các lượt audit.
- Không đọc .env.

## 3. Must fix trước release

### 3.1 P0 — Secret mặc định cho JWT và OTP

Evidence: docker-compose.yml:35-36, backend-run.sh:4-5, backend/cmd/*/main.go.

Thiếu biến môi trường vẫn cho service khởi động bằng secret fallback đoán được. OTP pepper còn dùng chung JWT secret.

Tác động: có thể giả mạo JWT và chiếm session.

Xử lý:

- Production fail-fast khi thiếu secret.
- JWT secret và OTP pepper độc lập.
- Secret đủ entropy, có rotation.
- Chỉ cho phép default trong development rõ ràng.

### 3.2 P1 — Rate limit nhận IP giả

Evidence: backend/cmd/auth/main.go:673-687; Nginx dùng $proxy_add_x_forwarded_for.

Backend tin X-Forwarded-For. Client có thể tự gửi header và đổi IP qua từng request.

Tác động: bypass login, signup và OTP rate limit.

Xử lý: trusted proxy allowlist, ingress strip/overwrite header, test spoof header.

### 3.3 P1 — Bearer token nằm trong URL SSE

Evidence: frontend/src/app/hooks/useAppRealtime.ts và frontend/src/features/calls/components/CallManager.tsx.

Client mở /api/events?token=....

Tác động: token có thể đi vào access log, proxy log, telemetry hoặc referrer.

Xử lý: one-time SSE ticket ngắn hạn hoặc HttpOnly cookie; redact query token trong log.

### 3.4 P1 — Refresh token lưu trong localStorage

Evidence: frontend/src/features/auth/lib/session.ts và frontend/src/app/hooks/useAppSession.ts.

JavaScript cùng origin có thể đọc refresh token sau reload.

Tác động: XSS hoặc dependency bị nhiễm có thể chiếm phiên dài hạn.

Xử lý: HttpOnly, Secure, SameSite refresh cookie; access token chỉ ở memory.

### 3.5 P1 — Nhiều JSON endpoint không giới hạn body

Evidence:

- backend/cmd/translate/main.go:187
- backend/cmd/feed/main.go:308
- backend/cmd/chat/main.go:290,317,546,785,1274,1503,1612
- backend/cmd/chat/groups.go:105,200,331

Một số handler dùng json.NewDecoder(r.Body) trực tiếp.

Tác động: request lớn làm tăng memory/CPU và gây DoS khi chạy đồng thời.

Xử lý: middleware http.MaxBytesReader và Nginx client_max_body_size.

### 3.6 P1 — Translation API thiếu quota

Evidence: backend/cmd/translate/main.go:179-278.

User có thể gửi nhiều nội dung mới; cache không chặn request mới.

Tác động: cạn quota AI, tăng chi phí, chiếm worker.

Xử lý: rate limit, quota ngày/tháng, concurrency cap, timeout, queue và circuit breaker.

### 3.7 P1 — Story xóa row nhưng không xóa object storage

Evidence: backend/cmd/feed/main.go:402-403.

Xóa row stories nhưng file S3/object storage vẫn tồn tại.

Tác động: tăng chi phí và vi phạm retention.

Xử lý: outbox hoặc cleanup job có retry, lifecycle policy và audit kết quả xóa.

### 3.8 P1 — Auth form bị cắt ở height 580px

Evidence: frontend/src/features/auth/styles/auth-screen.css.

Tái hiện: Desktop 1024x580 hoặc 1280x580. Card cao hơn viewport; overflow:hidden chặn cuộn.

Tác động: nút submit, Google hoặc register nằm ngoài viewport.

Xử lý: cho form scroll, sửa vertical centering, test 1024x580 và 1280x580.

### 3.9 P1 — Notification backdrop nằm dưới sidebar

Evidence: frontend/src/styles/app-shell.css.

Overlay z-index khoảng 90; sidebar Desktop khoảng 180.

Tác động: sidebar che backdrop hoặc vẫn nhận click.

Xử lý: portal overlay ở root hoặc dùng z-index scale thống nhất.

### 3.10 P1 — Android release dùng debug signing

Evidence: mobile/android/app/build.gradle.kts:32-35.

Release build dùng signingConfigs.debug.

Tác động: không thể phát hành Play Store artifact với identity tin cậy.

Xử lý: release keystore trong CI secret manager; kiểm tra signature, rotation và revoke plan.

### 3.11 P1 — Desktop CI gọi script không tồn tại

Evidence: .github/workflows/desktop-foundation-ci.yml:64 gọi check:desktop-notifications; script không có trong frontend/package.json.

Xử lý: đổi workflow sang script thật hoặc thêm script được duyệt; thêm contract check giữa workflow và package scripts.

### 3.12 P1 — Desktop CI không bảo vệ branch chính

Evidence: .github/workflows/desktop-foundation-ci.yml:4-8.

Native gate không chạy đầy đủ cho mọi merge vào main và toan-nguyen-dev.

Xử lý: thêm branch trigger và required checks.

### 3.13 P1 — E2EE mới là pilot

Chưa có đầy đủ group rekey, device recovery, key transparency, encrypted attachments và independent crypto review.

Xử lý: giữ feature flag; không quảng bá production E2EE trước security review và multi-device acceptance.

### 3.14 P1 — Call translation consent chưa kiểm tra đủ sát

Consent được kiểm tra theo tick, không chắc mỗi frame xử lý đều re-check.

Xử lý: kiểm tra consent tại boundary xử lý từng frame hoặc ghi risk acceptance rõ ràng; thêm acceptance test.

## 4. Should fix

### 4.1 P2 — Auth breakpoint sai ở 880-1023px

Evidence: frontend/src/features/auth/styles/auth-screen.css:1171; desktop/src/window-state.cjs:16-17.

Electron min width là 880px, CSS chuyển mobile tại 1023px. Tạo narrow-desktop layout hoặc đồng bộ breakpoint.

### 4.2 P2 — Hero text bị ảnh che ở 1024-1100px

Hai cột và ảnh absolute gây overlap khoảng 51px tại 1024px. Đổi grid ratio, thu nhỏ ảnh hoặc chuyển single-column sớm hơn.

### 4.3 P2 — Menu focus lifecycle chưa hoàn chỉnh

Quick-create, composer popover và group/community menus còn thiếu focus trap hoặc focus restore.

Dùng dialog/menu primitive thống nhất; thêm aria-modal, focus trap, Escape, restore focus và keyboard tests.

### 4.4 P2 — Unread count thiếu announcement

Một số count chưa có aria-live runtime nhất quán. Thêm live region và screen-reader tests.

### 4.5 P2 — Email cũ giữ lại khi Login chuyển Register

Evidence: AuthScreen.tsx:41-44, useAuthFlow.ts:206-213.

Reset email khi đổi mode hoặc hiển thị email hiện tại và yêu cầu xác nhận.

### 4.6 P2 — Login validation thiếu aria-invalid

Lỗi hiển thị chung; email/password thiếu aria-invalid và aria-describedby. Gắn lỗi theo field, focus field lỗi.

### 4.7 P2 — CORS wildcard

Evidence: backend/internal/httpx/httpx.go:20-21, backend/cmd/gateway/main.go:147-148.

Access-Control-Allow-Origin: * mở cho mọi origin. Dùng production allowlist, Vary: Origin và preflight tests.

### 4.8 P2 — HTTP timeout và graceful shutdown thiếu

Auth, Chat, Feed, Translate dùng http.ListenAndServe trực tiếp. Gateway chỉ có ReadHeaderTimeout.

Dùng http.Server với read/write/idle/response-header timeout và signal-aware Server.Shutdown. Giữ ngoại lệ rõ cho SSE.

### 4.9 P2 — Conversation query gần như không giới hạn

Evidence: backend/cmd/chat/main.go:592,638-710.

Default limit gần số nguyên tối đa; query có nhiều correlated subquery.

Dùng max limit, cursor pagination, query projection và EXPLAIN ANALYZE.

### 4.10 P2 — Migration quản lý thủ công

Evidence: backend/internal/database/migrate.go.

Có hard-code order, duplicate numeric prefix, không có version/checksum/down migration.

Dùng migration job riêng, bảng version/checksum, immutable migration và forward-only policy.

### 4.11 P2 — API contract chưa đầy đủ

Nhiều route thiếu request schema, response schema, status matrix và auth requirement.

Duy trì OpenAPI đầy đủ; thêm contract tests cho route, error và realtime event payload.

### 4.12 P2 — Coverage gate chưa có

Workflow chạy test nhưng chưa có coverage threshold. Auth/session/realtime/PWA dễ lọt regression.

Thêm coverage report và threshold theo package.

### 4.13 P2 — Makefile test tạo false green

Target chỉ chạy Go test và frontend build; bỏ frontend unit, lint, architecture, desktop security và Flutter.

Mở rộng gate hoặc đổi tên target.

### 4.14 P2 — React Hook baseline còn 80 lỗi

frontend/lint-baseline.json:

- exhaustive-deps: 50
- set-state-in-effect: 29
- refs: 1

Giảm baseline theo nhóm auth, session, realtime, call. CI ratchet, không tăng baseline.

### 4.15 P2 — Module quá lớn

Ví dụ:

- frontend/src/app/AuthedApp.tsx: khoảng 3.500 dòng.
- ChatSection.tsx: khoảng 1.200 dòng.
- backend/cmd/chat/main.go: khoảng 2.000 dòng.
- Flutter chat screen: khoảng 3.800 dòng.

Tách theo route, domain hook, API module, query helper và feature component.

### 4.16 P2 — UI gọi API trực tiếp trong component

Còn thấy ở AuthedApp, FeedDiscussion, MessageForwardPicker, ProfileQr.

Đưa request vào features/*/api; component dùng typed action/hook.

### 4.17 P2 — Search không scale

Evidence: feed dùng LIKE '%query%'; chat dùng strpos.

Dùng PostgreSQL trigram hoặc full-text index. Đo EXPLAIN ANALYZE trên dữ liệu lớn.

### 4.18 P2 — Một backend image chạy sáu binary

Dockerfile.backend và backend-run.sh chạy Auth, Chat, Feed, Translate, Call, Gateway cùng container.

Không scale độc lập; process lỗi có thể restart toàn bộ.

Tách image/process khi scale tăng hoặc thêm supervisor, readiness và resource limits.

### 4.19 P2 — Healthcheck chưa kiểm tra dependency

Một số /health chỉ trả 200 ok, chưa phản ánh PostgreSQL, Redis hoặc provider readiness.

Tách liveness/readiness; dependency check có timeout và trạng thái rõ.

### 4.20 P2 — Observability và recovery evidence thiếu

Chưa đủ SLO, metrics, tracing, backup restore, RPO/RTO, rollback drill và on-call.

Thêm request/SSE/DB/Redis metrics, alert, runbook, restore drill và RPO/RTO.

### 4.21 P2 — Desktop draft persistence chưa đủ

Attachment, reply target và channel draft chưa persist đầy đủ sau restart.

Persist metadata an toàn; không lưu raw URL/token; hoặc hiển thị giới hạn rõ ràng.

### 4.22 P2 — CSP còn rộng

Evidence: frontend-nginx-security-headers.conf:7.

connect-src https:, img-src https:, media-src https: và style-src unsafe-inline mở rộng hơn nhu cầu rõ ràng.

Chốt allowlist provider thật, chạy browser matrix và kiểm CSP console.

### 4.23 P2 — Mobile README dùng biến môi trường sai

README dùng SocCO_API_BASE_URL; source đọc API_URL.

Đồng bộ README với source; thêm lệnh verify.

## 5. Nice to have

### 5.1 P3 — Dead code

frontend/src/features/notifications/components/NotificationsPanel.tsx không có runtime import. Xóa hoặc nối route/test rõ ràng.

### 5.2 P3 — Fixed-window rate limit burst

backend/internal/ratelimit/ratelimit.go dùng bucket theo Unix()/window. Có thể burst tại biên hai bucket. Dùng sliding window/token bucket khi cần.

### 5.3 P3 — Clipboard proxy hardcode S3 host

backend/internal/mediax/clipboard_proxy.go chỉ chấp nhận một S3 host. Dùng endpoint cấu hình.

### 5.4 P3 — Migration path cũ gây drift

backend/migrations/001_init.sql tồn tại song song với backend/internal/database/migrate.go. Xác định source of truth.

## 6. Đánh giá theo domain

| Domain | Mức | Nhận xét |
|---|---:|---|
| Architecture | C | Boundary check tốt; app shell và Chat service quá lớn |
| Clean code | C | Có cấu trúc; Hook baseline và direct API calls còn nhiều |
| Security | D | Secret fail-open, token exposure, proxy trust và CORS wildcard |
| Backend/API | C | Authorization khá tốt; body, quota, timeout, contract còn thiếu |
| Frontend/UI | C | Có test; còn lỗi P1 layout và accessibility |
| Desktop | D | Chưa đủ native runtime, signing, updater, UAT |
| Mobile | D | Debug signing; parity và physical-device evidence thiếu |
| CI/CD | C- | Có workflow; branch coverage, script mismatch và Docker flaky |
| Operations | D | Thiếu SLO, metrics, restore drill, RPO/RTO |
| Release readiness | D | Chưa đạt production gate |

## 7. Remediation roadmap

### Phase 1 — Security block

1. Bỏ secret fallback production.
2. Sửa trusted proxy và rate limit.
3. Loại token khỏi URL/log.
4. Di chuyển refresh token khỏi localStorage.
5. Thêm body limit toàn bộ JSON endpoint.
6. Thêm translation quota và provider budget.

### Phase 2 — Release gate

1. Sửa script CI mismatch.
2. Bắt buộc desktop gate trên main và toan-nguyen-dev.
3. Sửa Android release signing.
4. Chốt E2EE pilot status và consent enforcement.
5. Tạo checkout sạch theo commit xác định.
6. Chạy lại CI đầy đủ.

### Phase 3 — P1 UI

1. Sửa auth clipping.
2. Sửa notification stacking.
3. Sửa breakpoint 880-1023px.
4. Sửa hero overlap.
5. Sửa focus trap/restore.
6. Sửa inline validation và unread announcement.

### Phase 4 — Reliability và maintainability

1. HTTP timeout và graceful shutdown.
2. Conversation pagination.
3. Migration ledger/checksum.
4. API contract/OpenAPI.
5. Coverage threshold.
6. Giảm Hook baseline.
7. Tách module lớn.
8. Thêm observability, SLO và restore drill.

## 8. Not checked

- Full Go test trên máy hiện tại.
- Full frontend build/lint trên working tree dirty.
- Electron native runtime.
- Flutter analyze/test/build trên thiết bị thật.
- Penetration test.
- Production deployment.
- Backup restore thực tế.
- Real-device UAT.
- LiveKit Cloud strict JWT revoke.
- CVE scan ngoài workflow.

## Final verdict

ChatNet hiện phù hợp **internal beta**.

Chưa đủ bằng chứng cho production release hoặc quảng bá E2EE/security ở mức quốc tế. Ưu tiên xử lý P0/P1, tạo checkout sạch, chạy lại CI đầy đủ, sau đó Richter nghiệm thu lại trước merge hoặc deploy.



## 9. Vòng 2 — 2026-11-21

Audit lại trên HEAD 835138f. Không sửa code, không commit, không push.

### 9.1 Finding đã đóng

- Production secret đã fail-fast ngoài CHATNET_ENV=local.
- Refresh token đã loại khỏi localStorage.
- Translation quota và provider concurrency đã có cho /api/translate.
- Conversation limit đã giới hạn 1-100.
- HTTP read/write/idle timeout đã thêm.
- CORS wildcard đã đổi sang allowlist.
- JSON body limits đã thêm cho phần lớn endpoint.
- Readiness healthcheck đã kiểm tra dependency.
- check:desktop-notifications: PASS.
- Architecture check: PASS, 678 files.
- Lint: PASS dưới baseline hiện tại.
- Desktop notification fixture: PASS.
- Session/chat contract checks: PASS.

### 9.2 Finding còn mở

#### P1 — Unread accessibility regression và unit failure

Evidence:

- frontend/src/app/navigation/AppSidebar.tsx:117-119
- frontend/src/features/navigation/components/MessageNavigation.test.tsx:53

Button vẫn trả label Tin nhắn; aria-describedby trỏ tới ID không tồn tại. Test mong đợi Tin nhắn, 1 tin nhắn chưa đọc nhưng nhận Tin nhắn.

Verification: frontend unit full run có 1 failure trong 654 tests; một run khác ghi nhận 653 pass và 2 fail do timeout/isolation.

Fix: dùng aria-label động hoặc render hidden description đúng ID; cập nhật test.

#### P1 — Frontend build failure

Evidence: frontend/src/features/auth/lib/session.test.ts:34.

Fixture tạo Session thiếu sessionId bắt buộc.

Verification: npm run build fail tại tsc; Vitest vẫn có thể pass vì không typecheck test.

Fix: bổ sung sessionId vào fixture; chạy lại typecheck và build.

#### P1 — Trusted proxy/IP spoof chưa sửa

Evidence: backend/cmd/auth/main.go:727-741.

clientIP vẫn tin X-Forwarded-For/X-Real-IP. Nginx dùng $proxy_add_x_forwarded_for.

Fix: trusted-proxy allowlist, ingress overwrite header, fallback RemoteAddr, spoof test.

#### P1 — Translation bundle chưa có quota

Evidence: backend/cmd/translate/i18n.go:116-170.

Endpoint /api/i18n/bundle gọi AI nhưng không gọi allowTranslation. User có thể tạo nhiều bundle mới để bypass cache.

Fix: dùng chung user/IP quota, concurrency limit, timeout và provider budget.

#### P1 — Story object storage vẫn orphan

Evidence: backend/cmd/feed/main.go:660-661,794-812.

Expiry/delete xóa DB row nhưng không gọi objectstore.Delete. Cleanup hiện chỉ quét prefix chat.

Fix: outbox hoặc janitor cho prefix story, retry và retention policy.

#### P1 — Auth clipping chưa có runtime proof

CSS đã có compact rule, nhưng browser recheck chưa chạy ổn định. Finding 1024x580 và 1280x580 chưa đóng bằng evidence runtime.

Fix: chạy browser matrix sau khi dọn harness; giữ form scroll khi viewport thấp.

#### P1 — Notification overlay stacking chưa có runtime proof

Source còn overlay z-index 90 và sidebar z-index 180. Component notification cũ không có runtime import; cần xác định component runtime trước khi đóng finding.

#### P1 — Android release vẫn debug signing

Evidence: mobile/android/app/build.gradle.kts:33-35.

release vẫn dùng signingConfigs.debug.

Fix: release keystore trong CI secret manager; kiểm tra signature.

#### P1 — Desktop/Web CI thiếu branch trigger

main và toan-nguyen-dev chưa được bảo vệ đầy đủ bởi Desktop và Web workflow. Merge có thể bỏ qua hosted gate.

Fix: thêm branch trigger và required checks.

#### P1 — API contract drift

node scripts/check-api-contract.mjs: FAIL.

Thiếu 8 route OpenAPI:

- 6 story like/highlight routes.
- /api/live.
- /api/ready.

Fix: cập nhật OpenAPI hoặc loại trừ health route có chủ đích; gọi checker trong CI.

#### P1 — E2EE và consent chưa production-ready

E2EE vẫn thiếu group rekey, recovery, key transparency, encrypted attachments và independent review. Call translation còn consent detection window.

Fix: giữ pilot flag; kiểm consent tại processing boundary; thêm acceptance evidence.

### 9.3 P2 còn mở

- Auth breakpoint 880-1023px vẫn rơi mobile layout.
- Hero overlap 1024-1100px chưa có runtime proof.
- Composer/group/channel menu chưa trap hoặc restore focus đầy đủ.
- Login/Register giữ email cũ.
- Field thiếu aria-invalid và aria-describedby.
- Migration vẫn hard-code, duplicate numeric prefix, chưa có version/checksum ledger.
- Graceful shutdown chưa có signal.Notify/Server.Shutdown.
- Draft attachment/channel/reply mất sau restart.
- Search còn strpos và LIKE '%query%'.
- API call còn trực tiếp trong UI component.
- Module lớn và React Hook baseline còn 80 lỗi.
- SLO, RPO/RTO, backup restore, on-call và observability chưa có evidence.
- Redis Expire error và push goroutine còn bị bỏ qua ở một số path.

### 9.4 Vòng 2 verification

- check:architecture: PASS, 678 files.
- npm run lint: PASS, 59 findings dưới baseline 80.
- Desktop tests: PASS, 83 pass, 1 skip.
- check:desktop-notifications: PASS.
- Session/auth/draft checks: PASS.
- Frontend unit: FAIL, unread accessibility assertion; ProfilePage timeout trong full suite nhưng chạy riêng PASS.
- Frontend build: FAIL, Session fixture thiếu sessionId.
- API contract checker: FAIL, thiếu 8 route.
- Go test: NOT RUN, host thiếu go.
- Electron/browser runtime: NOT RUN/BLOCKED.
- Hosted CI/Docker: chưa có run sạch mới.
- git diff --check: PASS.

### 9.5 Vòng 2 verdict

Nhiều finding security/configuration đã đóng. Dự án vẫn **NO-GO production**.

Ưu tiên mới:

1. Sửa unread accessibility và Session fixture để build/unit xanh.
2. Sửa trusted proxy và /api/i18n/bundle quota.
3. Dọn story object storage.
4. Sửa Android signing và branch CI gate.
5. Chạy browser matrix để đóng auth clipping, overlay stacking và focus findings.
6. Cập nhật API contract, migration ledger và operations evidence.




## 10. Final gate sau vòng xử lý

Richter nghiệm thu trên diff hiện tại.

### PASS

- Không conflict.
- Không staged, commit hoặc push.
- git diff --check.
- Docker Go go test ./....
- Frontend full: 174 files, 656 tests.
- Targeted notifications/auth/navigation: 11/11.
- tsc.
- Lint: 58 findings, dưới baseline 80.
- Architecture: 678 files.
- API contract: 190/190.
- Design system: 6/6.
- Desktop: 83 PASS, 1 SKIP.
- Notification overlay z-index: 300.
- Story cleanup outbox và migration 021_story_media_cleanup.sql.
- Trusted proxy, translation quota và body limits.
- Android :app:tasks, signingReport, assembleDebug.

### Expected fail

assembleRelease thiếu CI signing secrets. Release fail-closed đúng thiết kế.

### NO-GO production còn lại

- E2EE vẫn pilot, chưa independent crypto review.
- Browser/Electron runtime chưa chạy trên diff hiện tại.
- PostgreSQL/Redis integration chưa chạy trên diff hiện tại.
- GitHub branch protection required checks cần admin bật.
- Android AGP legacy DSL/Kotlin warnings còn tồn tại.
- mobile/android/build/ là generated untracked, không stage.

**Final verdict:** Code gate PASS. Release gate FAIL. Chưa deploy production.

## 11. Final implementation update — 2026-11-21

Đã xử lý thêm hai blocker code:

- SSE không còn nhận bearer token trong URL. Client gọi `POST /api/events/ticket`; server cấp ticket opaque dùng một lần, TTL 60 giây, Redis consume nguyên tử. EventSource reconnect lấy ticket mới.
- Call translation kiểm tra consent trước mỗi audio frame; Redis lỗi hoặc consent bị thu hồi thì fail closed và dừng stream.
- `session-browser-check.js` cập nhật theo chính sách không lưu refresh token trong `localStorage`.
- Browser fixture mock `POST /api/events/ticket`, giữ đường SSE `session-revoked` có thể kiểm thử khi chạy harness.
- Docker Compose mặc định `CHATNET_ENV=production` và yêu cầu `JWT_SECRET`/`OTP_PEPPER`; local phải set rõ biến.
- OpenAPI và API catalog thêm `POST /api/events/ticket`; contract checker PASS 191 route, 22 verified, 169 inventory.
- `POST /api/events/ticket` giới hạn 30 ticket/user/phút, fail closed khi limiter lỗi, trả `429` và `Retry-After`.

Verification sau update:

- Docker Go `go test ./...`: PASS.
- Redis-backed SSE ticket single-use test: PASS.
- Frontend unit: 174 files, 656 tests PASS.
- Realtime targeted: 3 files, 12 tests PASS.
- `tsc --noEmit`: PASS.
- `npm run lint`: PASS, 58 findings dưới baseline 80.
- Architecture: PASS, 679 files.
- API ticket rate limit: code path PASS trong Docker Go test.
- `git diff --check`: PASS.

Release gate vẫn **NO-GO production** vì browser/Electron và PostgreSQL/Redis integration chưa có evidence trên toàn diff, E2EE vẫn pilot chưa independent review, Android còn AGP legacy warnings, GitHub branch protection cần admin bật, migration ledger/SLO/backup restore chưa hoàn tất.

## 12. Runtime recheck — 2026-11-22

### Đã xác minh DONE

- Chrome smoke: app tải ở 4 viewport; không page error/request error; auth form cuộn được ở height 580px.
- PostgreSQL/Redis smoke: PostgreSQL healthy, Redis `PONG`; `/api/health` và `/api/ready` trả 200; 5 service ready.
- Electron source smoke: login render, không renderer error; packaged Electron chưa xác minh.
- Android Gradle 9.5.0 / AGP 9.3.1 và `assembleDebug`: PASS. Release build fail-closed nếu thiếu signing secrets.
- Code fixes và automated gates ở mục 11 vẫn PASS theo Richter; Docker daemon sau đó mất kết nối nên full Go Docker gate chưa chạy lại.
- Plane SOCCO-92 có comment checklist DONE và blocker; task vẫn In Progress.

### Còn mở

- **P1 deploy config:** `MEDIA_PUBLIC_ORIGIN` mặc định `http://localhost:8080`; thiếu `CHATNET_TRUSTED_PROXY_CIDRS`; PostgreSQL dùng credential `chatnet/chatnet` trong Compose production mode.
- **P1 governance:** GitHub `main` và `toan-nguyen-dev` chưa bật branch protection/ruleset.
- **P1 release security:** E2EE vẫn pilot; TOFU và call key relay chưa có identity verification/pinning hoặc independent crypto review.
- **P2 UX:** `GroupSettingsPanel` restore focus nhầm trigger; SSE ticket failure chưa retry ban đầu và retry chưa có backoff.
- **P2 packaging:** Electron packaged smoke BLOCKED; thiếu Electron 45.1.0 dependencies và packaged Windows artifact. Electron 44.7.0 source smoke không thay thế release runtime.
- **Verification:** DB/Redis health smoke PASS, nhưng full integration chưa chạy lại do Docker daemon pipe `dockerDesktopLinuxEngine` không tồn tại.
- **Build warning:** Android release validation pass theo cấu hình, nhưng AGP legacy DSL/Kotlin warnings còn.

**Verdict:** phần code đã xử lý được đánh dấu DONE trên Plane. Task tổng vẫn **In Progress / NO-GO production** đến khi deploy config, branch protection, E2EE review và packaged runtime blockers đóng.

