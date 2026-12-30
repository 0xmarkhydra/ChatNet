---
document_id: PRD-SOVO-MOB-001
title: Sovo Mobile — Master Specification
version: 1.0.0
status: Draft
owner: Product and Engineering
baseline_commit: 0a3d88cf (refactor/solid)
last_updated: 2026-12-20
---

# Sovo Mobile — Master Specification v1.0

Trạng thái: **Draft, đã trình duyệt** ngày 20/12/2026. Theo [Sổ duyệt](../../../00-governance/APPROVAL_REGISTER.md), tài liệu chỉ chuyển sang In Review hoặc Approved khi hàng của nó có tên người duyệt, ngày và quyết định. Yêu cầu cấp cao đã được chủ sản phẩm nêu; tài liệu chưa được duyệt và **chưa phê duyệt triển khai**. Người duyệt, ngày và quyết định ghi ở hàng PRD-SOVO-MOB-001 của sổ. Theo quy tắc của sổ, người duyệt là owner hoặc người được owner ủy quyền, tác giả không tự duyệt.

Baseline đối chiếu: `refactor/solid` tại `0a3d88cf` (đã gộp `main` `fc932eb0`, nhánh FigCraft `0dde2556` và nhánh integration `5e0d96a3`). Bản nháp trước dùng `toan-nguyen-dev` `293af19c` có working tree chưa commit, nên không còn dùng làm mốc. Các quyết định người duyệt cần chốt nằm ở mục [Quyết định cần chốt khi duyệt](#quyết-định-cần-chốt-khi-duyệt).

## Phạm vi và hình minh họa

![Wireframe mobile](assets/mobile-wireframes.svg)

![Kiến trúc mục tiêu](assets/architecture.svg)

Ảnh là wireframe đề xuất, không phải screenshot AS-IS hay thiết kế FigCraft đã duyệt. Màu/font minh họa không phải token chính thức.

## 1. Product Vision

- **PD-001** — Giao tiếp là trung tâm; kết hợp messaging, social, AI và travel.
- **PD-002** — Mọi người, ưu tiên người thường xuyên du lịch; phục vụ đời sống hàng ngày.
- **PD-003** — Nâng cấp toàn diện UI/UX, tính năng và kiến trúc; bảo toàn chức năng, dữ liệu và điều hướng hiện tại.
- **PD-004** — Bộ spec này chỉ thiết kế mobile iOS/Android, không thiết kế web/desktop; FigCraft thay Penpot cho Sovo Mobile. Ghi chú khi trình duyệt: PD-004 không thay phạm vi Phase 1 Web/PWA của SRS và `AGENTS.md`; phát hành lên store chưa được duyệt (xem quyết định D2). Penpot vẫn là chuẩn đối chiếu cho Web/PWA và màn hình mobile cũ chưa chuyển (`docs/engineering/FLUTTER_UI_STANDARDS.md`).

## 2. User Experience

- **UX-001** — Travel Mode thủ công và đề xuất thông minh; không tự kích hoạt khi chưa đồng ý.
- **UX-002** — Đăng ký thông tin cơ bản và ngôn ngữ; bắt buộc đăng nhập.
- **UX-003** — Theo dõi, kết bạn và yêu cầu nhắn tin độc lập; block/report.
- **UX-004** — Hồ sơ linh hoạt, tùy chọn thành phần hiển thị.
- **UX-005** — Dịch toàn app, cấu hình theo module và hội thoại; giữ nguyên văn.
- **UX-006** — Cá nhân hóa giao diện và lối tắt.
- **UX-007** — Đọc dữ liệu đã lưu và tự kết nối lại; mở rộng offline theo AI/Travel.

## 3. Navigation

- **IA-001** — Giữ năm tab Chat, Danh bạ, Khám phá, Bảng tin, Cá nhân đúng thứ tự và chức năng; thiết kế lại nội bộ. Ghi chú khi trình duyệt: thanh tab trong code hiện là Tin nhắn, Bạn bè, Bảng tin, Chợ, Cá nhân (`mobile/lib/presentation/soco_bottom_navigation.dart`), Quanh đây mở từ header; IA-001 và "giữ điều hướng hiện tại" của PD-003 cần chốt một bản (quyết định D1).
- **IA-002** — Header và thanh tab linh hoạt theo màn hình.
- **IA-003** — Compact mặc định, tùy chỉnh mật độ.
- **IA-004** — Tìm kiếm toàn cục và theo module.
- **IA-005** — AI và travel qua menu và Quick Actions.
- **IA-006** — Giữ scroll, filter, draft và navigation stack khi đổi tab.
- **IA-007** — Gesture nâng cao, haptic, có thao tác thay thế.
- **IA-008** — Cùng design system, thích ứng iOS/Android.
- **IA-009** — Bottom sheet, context menu, Quick Actions.
- **IA-010** — Animation nhanh mượt như Telegram, Reduce Motion.

Bảng [feature và tab](../../../proposals/SOVO-MOBILE-v1/FEATURE-TAB-MAP.md) ghi phương án theo IA-001. Chủ sản phẩm cần duyệt trước khi chốt S04.

## 4. Design System

- **DS-001** — Minimal chủ đạo, Travel Lifestyle cho nội dung du lịch.
- **DS-002** — Giữ màu chủ đạo, tinh chỉnh màu phụ.
- **DS-003** — Dùng Be Vietnam Pro trong thiết kế FigCraft. Với vi/en, ưu tiên font chính. Với zh/ja/ko hoặc ký tự thiếu glyph, dùng font hệ thống theo locale. Kiểm tra dấu tiếng Việt và độ rộng chữ trên từng nền tảng. Flutter hiện khai báo Be Vietnam Pro (`mobile/lib/theme.dart`) nhưng chưa đóng gói font trong `mobile/pubspec.yaml` (kiểm tra lại ngày 20/12).
- **DS-004** — Dùng Lucide outline. Trạng thái active có màu và nền chọn. Heart/Bookmark giữ glyph tô đặc hiện có. Chỉ dùng icon tô đặc mới khi có asset chung được duyệt.
- **DS-005** — Radius vừa phải theo component.
- **DS-006** — Phẳng, shadow nhẹ khi cần phân lớp.
- **DS-007** — Light, Dark, System.
- **DS-008** — Accent palette có sẵn.
- **DS-009** — Wallpaper có sẵn, ảnh cá nhân, tùy hội thoại.
- **DS-010** — Skeleton, progressive loading, phản hồi tức thời phù hợp.
- **DS-011** — Accessibility, screen reader, Reduce Motion, mục tiêu WCAG 2.2 AA phù hợp mobile.
- **DS-012** — FigCraft tokens, variants, interaction states, developer handoff.

### DS-005 — Thang radius theo component

Dùng logical px theo SocoTokens và Sovo Web tokens hiện có.

| Component | Token | Radius |
| --- | --- | --- |
| Chip, badge chữ | radiusSm | 8 |
| Button, input, menu item | radiusMd | 12 |
| Card, panel, dialog | radiusLg | 16 |
| Brand card | radiusXl | 22 |
| Avatar tròn | Hình tròn | 50% cạnh |

Giữ variant đã duyệt cho bubble và navigation. Ghi rõ ngoại lệ khi thiết kế cần radius khác thang trên.

## 5. Messaging & Calling

- **MSG-001** — Bộ lọc mặc định và thư mục hội thoại tùy chỉnh.
- **MSG-002** — Gom tin nhắn, giảm avatar/tên/thời gian lặp.
- **MSG-003** — Composer thông minh, AI, phiên dịch, attachment.
- **MSG-004** — Quản lý tin nhắn, nhắc lại, lưu cá nhân.
- **MSG-005** — Dịch theo cấu hình, mở/thu gọn nguyên văn.
- **MSG-006** — Voice waveform, tốc độ, transcription, dịch.
- **MSG-007** — Quản trị nhóm nâng cao, topics, polls, travel utilities.
- **MSG-008** — Thư viện media/tệp phân loại, tìm kiếm, quản lý dung lượng.
- **MSG-009** — Saved Messages cho ghi chú, tệp, địa điểm, bản dịch.
- **MSG-010** — Voice/video call redesign, minimize, PiP khi hỗ trợ.
- **MSG-011** — Phụ đề đa ngôn ngữ, phiên dịch giọng hai chiều tùy chọn.
- **MSG-012** — Lịch sử gọi tập trung từ Chat và hồ sơ liên hệ.
- **MSG-013** — Khóa hội thoại, tự hủy, kiểm soát nội dung thông báo.
- **MSG-014** — Vị trí có thời hạn, địa điểm, chuyến đi, phối hợp nhóm.

## 6. Social & Community

- **SOC-001** — Feed Bạn bè, Đang theo dõi, Dành cho bạn, Du lịch.
- **SOC-002** — Chuyển chronological/recommended.
- **SOC-003** — Text, ảnh, video, địa điểm, poll, link, nhật ký.
- **SOC-004** — Layout theo nội dung, tối giản khung, ưu tiên ảnh du lịch.
- **SOC-005** — Stories 24h, tương tác, dịch, địa điểm, Highlights.
- **SOC-006** — Video ngắn trong feed.
- **SOC-007** — Reaction, bình luận phân cấp, mention, share, collections.
- **SOC-008** — Dịch bài và bình luận, giữ nguyên văn, tùy ngữ cảnh.
- **SOC-009** — Community công khai/riêng tư theo chủ đề, địa điểm, quốc gia.
- **SOC-010** — Community có bài, topics, events, group chat liên kết.
- **SOC-011** — Audience, custom lists, quyền riêng từng bài.
- **SOC-012** — Composer đa phương tiện, AI viết/dịch/hashtag/location.
- **SOC-013** — Saved Posts, Collections, tích hợp Saved Messages khi phù hợp.
- **SOC-014** — Events công khai/riêng tư, đăng ký, liên kết chat.
- **SOC-015** — Kiểm duyệt nhiều lớp, AI spam/vi phạm, khiếu nại.
- **SOC-016** — Thống kê tương tác cơ bản, không Creator Analytics phức tạp.

## 7. AI & Interpretation

- **AI-001** — Assistant tập trung và AI theo ngữ cảnh.
- **AI-002** — Push-to-talk, tự động, đối diện.
- **AI-003** — Auto detect, chọn thủ công, nhớ theo ngữ cảnh.
- **AI-004** — Text, voice, captions, chữ lớn.
- **AI-005** — Dịch ảnh, gallery, live camera khi hỗ trợ.
- **AI-006** — Dịch, viết lại, tone, gợi ý trả lời.
- **AI-007** — Tóm tắt chat, unread, bài viết, community.
- **AI-008** — Travel Assistant theo chuyến đi, địa điểm, lịch trình, giao tiếp.
- **AI-009** — Lịch sử đồng bộ tùy chọn, search, favorite, delete, Saved Messages.
- **AI-010** — Phrasebook theo tình huống, câu cá nhân, tải offline.
- **AI-011** — Chọn giọng, tốc độ, phát âm theo hỗ trợ.
- **AI-012** — Chất lượng tự thích ứng, cho phép override.
- **AI-013** — Consent theo ngữ cảnh, kiểm soát dữ liệu và lịch sử.
- **AI-014** — Xem bản dịch đã lưu, phrasebook offline, thông báo giới hạn.
- **AI-015** — Xác nhận trước hành động có ảnh hưởng.
- **AI-016** — Minh bạch quota, usage, chi phí.

## 8. Travel Ecosystem

- **TRV-001** — Travel Mode thích ứng nội dung, Quick Actions, AI, gợi ý; giữ 5 tab.
- **TRV-002** — Passport bản đồ, quốc gia, thành phố, dấu mốc, journal, thống kê và privacy.
- **TRV-003** — Ghi nhận thủ công/check-in/đề xuất vị trí được cấp quyền, xác nhận.
- **TRV-004** — Map/list/filter/nearby/personalization.
- **TRV-005** — Du lịch, ăn uống, lưu trú, giao thông, dịch vụ thiết yếu.
- **TRV-006** — Review, ảnh thực tế, kinh nghiệm, dịch.
- **TRV-007** — Companion matching theo điểm đến, thời gian, ngôn ngữ, sở thích, phong cách.
- **TRV-008** — Opt-in, giới hạn thông tin/vị trí, yêu cầu kết nối.
- **TRV-009** — Trip cá nhân/nhóm, itinerary, places, notes, documents.
- **TRV-010** — Itinerary thủ công + AI, theo ngày, cộng tác.
- **TRV-011** — Saved Places cá nhân/nhóm, map, itinerary.
- **TRV-012** — Journal ảnh, địa điểm, timeline, tùy chọn share feed.
- **TRV-013** — Chi phí đa tiền tệ, ngân sách, chia nhóm, không thanh toán mới.
- **TRV-014** — Tiền tệ, múi giờ, thời tiết, đơn vị, thông tin địa phương.
- **TRV-015** — Trusted contacts, vị trí có thời hạn, thông tin khẩn cấp theo quốc gia.
- **TRV-016** — Marketplace tối ưu UI, khám phá dịch vụ, giữ nghiệp vụ giao dịch.
- **TRV-017** — Tải itinerary, places, notes, phrasebook, thông tin thiết yếu offline.
- **TRV-018** — Huy hiệu, dấu mốc, thành tựu cá nhân, không leaderboard.

## 9. Mobile Architecture

- **ARC-001** — Refactor từng module, bảo toàn chức năng/dữ liệu.
- **ARC-002** — Feature-first, Clean Architecture, SOLID, ranh giới rõ.
- **ARC-003** — Riverpod, UI/domain/server state tách biệt.
- **ARC-004** — Tokens tập trung, FigCraft/Flutter đồng bộ.
- **ARC-005** — Typed routes, nested navigation, deep links, restore tab.
- **ARC-006** — Local persistence thống nhất, repository cache/sync/lifecycle.
- **ARC-007** — Reconnect, retry, dedup, queue thao tác phù hợp.
- **ARC-008** — Realtime connection, ordering, dedup, sync.
- **ARC-009** — LiveKit, Call Service, lifecycle, AI interpretation.
- **ARC-010** — AI Gateway, adapters, context, quota, fallback.
- **ARC-011** — Defense-in-depth, secure storage, session, backend authorization, audit.
- **ARC-012** — E2EE riêng, giới hạn AI/search/sync rõ.
- **ARC-013** — Media pipeline, thumbnail, cache, resumable upload, storage.
- **ARC-014** — Performance budgets, 60 FPS khi phù hợp, thiết bị yếu/RAM/pin/mạng.
- **ARC-015** — Data/battery saver, adaptive media/background sync.
- **ARC-016** — Localization, pluralization, RTL, Unicode, locale formatting.
- **ARC-017** — Crash, metrics, tracing, structured logs, bảo vệ dữ liệu nhạy cảm.
- **ARC-018** — Unit/widget/golden/integration/E2E/accessibility/performance.
- **ARC-019** — Flags, cohort rollout, kill switch, rollback.
- **ARC-020** — Versioned contracts, tested migrations, backward compatibility.
- **ARC-021** — Backend refactor khi cần mobile, giữ nghiệp vụ/hợp đồng.
- **ARC-022** — ADR, dependency rules, architecture tests, CI gates, docs.

## 10. Release & Acceptance

- **REL-001** — Kiểm kê mọi màn hình, feature, state, flow, API, dependency.
- **REL-002** — FigCraft toàn bộ mobile, màn hình phụ, dialog, sheet, ngoại lệ.
- **REL-003** — Wireframe, high fidelity, design system, interactive prototype.
- **REL-004** — Light/dark đầy đủ.
- **REL-005** — Responsive phone nhỏ/vừa/lớn, safe area, landscape khi cần.
- **REL-006** — Prototype luồng chính/phụ, gesture, lỗi/ngoại lệ quan trọng.
- **REL-007** — Loading/empty/error/offline/permission/disabled/partial/recovery.
- **REL-008** — Duyệt foundations, shell, module, tích hợp.
- **REL-009** — Flutter sau khi design, nghiệp vụ, contract module được duyệt.
- **REL-010** — Roadmap dependency, flags, rollout từng đợt.
- **REL-011** — Feature parity đầy đủ, không loại bỏ khi chưa duyệt.
- **REL-012** — Đối chiếu FigCraft, tokens, golden, responsive, accessibility.
- **REL-013** — Baseline, budgets, thiết bị đại diện, mạng, regression.
- **REL-014** — Mọi locale hỗ trợ, RTL, scaling, nội dung dài, dịch ngữ cảnh.
- **REL-015** — Usability, beta, feedback, cải tiến theo dữ liệu.
- **REL-016** — Test migration, backup, compatibility, rollback/forward recovery.
- **REL-017** — Dev, QA, staging, alpha, beta, RC, controlled production.
- **REL-018** — Docs phân cấp, version control, ADR, traceability.
- **REL-019** — DoD spec/design/code/tests/security/performance/docs/acceptance.
- **REL-020** — Tự chủ trong phạm vi duyệt; xin xác nhận khi đổi nghiệp vụ, kiến trúc quan trọng hoặc rủi ro dữ liệu.
- **REL-021** — FigCraft thay Penpot xuyên suốt.

## Kế hoạch vận hành (đề xuất, chưa duyệt)
| Gate | Công việc | Bằng chứng để qua gate |
|---|---|---|
| S01 | Baseline spec, đối chiếu ADR hiện hành | Decision crosswalk, danh sách xung đột, Claude review (đã có: [tóm tắt](CLAUDE-REVIEW-SUMMARY.md), verdict APPROVE WITH CONDITIONS, chặn S06 trở đi tới khi xử lý P0) |
| S02 | Audit chỉ đọc toàn bộ mobile và API | Inventory có file:line, route, screenshot, quyền, state, dependency; đánh dấu NOT RUN nếu chưa chạy |
| S03 | Gap analysis | Feature parity từng chức năng; KEEP/IMPROVE/REFACTOR/EXTEND/NEW; không xóa nếu chưa duyệt |
| S04 | IA và flows | Route graph, entry/exit, back/deep link, lỗi/offline, permission |
| S05 | FigCraft capability spike + foundations | Kiểm chứng tokens, variants, export, prototype, handoff; nếu thiếu báo blocker |
| S06 | App shell | 5 tab, state restoration, safe areas, iOS/Android, light/dark, duyệt |
| S07 | Thiết kế từng module | Screen specs, high fidelity, states, accessibility, prototype, approval |
| S08 | Design QA tích hợp | Parity coverage, usability, RTL, scaling, review |
| S09 | Technical contracts theo module (song song S07) | ADR, API/data contracts, threat model, migration, test plan trước code |
| S10 | Incremental implementation | Module đã duyệt; flags, regression, không phá hợp đồng |
| S11 | Release | QA/staging/alpha/beta/RC, backup, rollout, rollback/forward recovery |

Không thay thế roadmap refactor SOLID hiện có; phải đối chiếu gate và ADR trước khi thực thi. Không bắt đầu code khi gate tương ứng chưa đạt.

## Screen inventory khởi tạo (không phải AS-IS đã xác minh)
- Auth: login, register, verification, onboarding, recovery, permissions.
- Chat: inbox, folders, search, conversation, composer, message actions, attachments, media library, saved messages, group topics/admin/polls, lock/E2EE, call history, voice/video, incoming/outgoing/minimized/PiP.
- Contacts: list, search, profile, requests, follow/friends, block/report, companion, trusted contacts.
- Discover: map/list, filters, place detail/reviews, saved places, marketplace, community discovery.
- Feed: filters, post detail/editor, comments, reactions, share, collections, stories/editor/highlights, short video, community, events, moderation/appeal.
- Profile: profile/editor, passport, trips, itinerary, expenses, documents, journal, achievements, settings, privacy, notification, storage, language, theme.
- AI: assistant, interpreter 3 modes, camera/gallery, history, phrasebook, quota, consent, translation controls.
- Travel: mode, trip create/edit/member permissions, shared itinerary, location expiry, safety, utilities, offline packs.
Mỗi screen: ID, feature, route, entry/exit, layout, components, gesture, business rules, permission, API/data, state, responsive, accessibility, localization, analytics, acceptance, FigCraft/code/test refs. Audit phải bổ sung toàn bộ màn hình thực tế.

## Luồng và quy tắc nghiệm thu
- Chat offline: draft → local pending (idempotency key) → reconnect/retry → server ACK → reconcile; không hiển thị sent trước ACK; lỗi vĩnh viễn có retry thủ công.
- AI: user intent → consent/context minimization → quota → provider adapter → response validation → preview → xác nhận nếu hành động có ảnh hưởng. Không log nội dung nhạy cảm; fallback chỉ provider được phép.
- E2EE: ADR/threat model riêng, không downgrade tự động; server AI không mặc định đọc plaintext; quản lý khóa/thiết bị/backup cần thiết kế và kiểm thử riêng.
- Travel: opt-in mode/companion; vị trí có thời hạn, thu hồi; không công khai tọa độ chính xác; check-in đề xuất phải xác nhận; không tự ghi nhận đã đến. Trip group permissions server-side; chi phí chỉ ghi chép, không thanh toán.
- Privacy: kiểm tra quyền backend cho từng đối tượng; block/report, xóa lịch sử, consent microphone/camera/location đúng ngữ cảnh; không thu âm ngoài phiên.
- Design: compact không giảm khả năng đọc/tap; hỗ trợ screen reader, text scaling, RTL, Reduce Motion; không chỉ dùng màu để biểu thị trạng thái.
- Offline: đọc cache và gói đã tải, chỉ queue thao tác phù hợp; hiển thị freshness, lỗi, retry, storage; không cam kết AI/map navigation offline.
- Performance đề xuất cần baseline: 60 FPS/16.67ms tại 60Hz, cold start ≤2.5s, warm ≤1s, cached tab ≤200ms, cached chat ≤300ms, local feedback ≤100ms, crash-free sessions ≥99.9%. Chưa phải SLA; chốt thiết bị, percentile, dữ liệu, mạng, RAM/pin trước nghiệm thu.

## Traceability và Definition of Done
Mỗi yêu cầu → feature ID → screen ID → FigCraft reference → API/ADR → code → test → evidence → approval. Trạng thái PASS/FAIL/BLOCKED/NOT RUN; không suy diễn PASS. DoD: spec, parity, design, tokens, code, tests, security, performance, accessibility, localization, migration nếu áp dụng, docs, acceptance. Không tự ý đổi nghiệp vụ, kiến trúc quan trọng, dữ liệu. Không deploy trong bước review.

## Các quyết định còn mở
AS-IS inventory; đối chiếu ADR/refactor; FigCraft capability; font/màu/token thực; provider AI/map và chi phí/quota; E2EE protocol/key management; supported locales; device matrix; performance baseline; API schema/migrations; rollout thresholds. Tất cả cần bằng chứng trước khi chốt triển khai.

## Quyết định cần chốt khi duyệt

Các mục dưới đây không được duyệt ngầm theo tài liệu. Người duyệt ghi quyết định cho từng mục ở cột ghi chú của sổ duyệt, hoặc ghi "giữ mở" kèm người chịu trách nhiệm. Nguồn: [rà soát SOCCO-253…288](../../../proposals/sovo-mobile-audit-20261220/README.md) và [Claude review](CLAUDE-REVIEW-SUMMARY.md).

| ID | Quyết định | Liên quan | Ai quyết |
| --- | --- | --- | --- |
| D1 | Thanh tab chuẩn: bản trong code (có Chợ, Quanh đây ở header) hay IA-001 (có Khám phá); "điều hướng hiện tại" của PD-003 là bản nào | IA-001, PD-003, [bảng feature và tab](../../../proposals/SOVO-MOBILE-v1/FEATURE-TAB-MAP.md) | Chủ sản phẩm |
| D2 | PD-004 so với Phase 1 Web/PWA của SRS; phát hành store hay chỉ thiết kế trước; ký release Android (đang dùng khóa debug) | PD-004, REL-017, P1-1 | Chủ sản phẩm |
| D3 | Thứ tự ưu tiên và các đợt phát hành; parity và nền tảng trước tính năng mới | P0-1, REL-010 | Chủ sản phẩm |
| D4 | Thứ tự với refactor SOLID (Slice D, chat và shell) và crosswalk ADR/SRS | P0-2, ARC-001, ARC-022 | Chủ sản phẩm cùng kiến trúc |
| D5 | Ma trận E2EE với AI, khóa hội thoại, tìm kiếm, đồng bộ; không tự hạ cấp E2EE | P0-3, ARC-012, MSG-013 | Bảo mật |
| D6 | Phương án dự phòng nếu FigCraft không đạt ở S05; cập nhật các chuẩn còn ghi Penpot | P1-2, REL-021, [FigCraft spike](../../../proposals/SOVO-MOBILE-v1/FIGCRAFT-SPIKE.md) | Chủ sản phẩm |
| D7 | Ngưỡng tuổi, phạm vi companion, xóa và xuất tài khoản, thời hạn giữ vị trí | P1-6, TRV-007, TRV-008 | Sản phẩm cùng pháp chế |
| D8 | Phiên bản app tối thiểu, header phiên bản client, chính sách ngừng hỗ trợ, kill switch | P1-5, ARC-019, ARC-020 | Sản phẩm, kỹ thuật |
| D9 | Duyệt từng package mới (router, lưu cục bộ, LiveKit, crash reporting) theo ADR riêng | P1-3, ARC-005, ARC-006, ARC-009, ARC-017 | Chủ repo |
| D10 | Nhà cung cấp AI, bản đồ, thời tiết, tỷ giá; quota, chi phí, điều khoản | P1-7, ARC-010, AI-016 | Sản phẩm, tài chính |
| D11 | Danh sách locale hỗ trợ, có RTL hay không; ma trận thiết bị và percentile cho mục tiêu hiệu năng | P2-3, P3-4, ARC-014, REL-013 | Sản phẩm, QA |

## Lịch sử thay đổi

- 1.0.0 (2026-12-20) — Chuẩn bị trình duyệt: thêm metadata và mốc `refactor/solid`, làm rõ PD-004 và IA-001 so với code và SRS, thống nhất cách viết FigCraft, thêm bảng quyết định cần chốt. Không đổi nội dung yêu cầu.
