# Quyết định và ranh giới kiến trúc mobile

Bản DRAFT 0.1 cho AGENT-40. Đối chiếu ARC-001–022 trong [ma trận thiết kế](DESIGN-TRACE-MATRIX.md). Bảng ghi ranh giới đề xuất và nguồn hiện có. ADR đã duyệt giữ nguyên phạm vi. Nguồn hướng dẫn không thay thế ADR còn thiếu. Bảng chưa xác nhận nghiệm thu toàn bộ module.

| Mã | Quyết định và ranh giới | Nguồn đối chiếu |
| --- | --- | --- |
| ARC-001 | Refactor từng feature. Giữ API và dữ liệu, so sánh hành vi trước và sau. | [Cấu trúc Flutter][structure], [chính sách chất lượng][quality] |
| ARC-002 | UI dùng state, state dùng repository, repository gọi API. Feature khác chỉ dùng barrel. | [Cấu trúc Flutter][structure] |
| ARC-003 | Giữ Riverpod hiện có. Tách trạng thái UI khỏi dữ liệu server và vòng đời phiên. | [Cấu trúc Flutter][structure], [dependency](DEPENDENCY-ADR.md) |
| ARC-004 | Dùng token Sovo chung. Không tạo bảng màu hoặc hệ icon riêng cho feature. | [Chuẩn UI][ui], [design system][design] |
| ARC-005 | Giữ năm tab và trạng thái từng tab. Đánh giá Navigator hiện tại trước khi thêm router. | [Luồng điều hướng](IA-ROUTES-FLOWS.md), [dependency](DEPENDENCY-ADR.md) |
| ARC-006 | Cache và dữ liệu chờ thuộc phiên. Repository quản lý vòng đời và không chuyển dữ liệu giữa tài khoản. | [Hợp đồng offline](OFFLINE-CHAT-CONTRACT.md), [chuẩn dữ liệu][data] |
| ARC-007 | Giữ khóa khi retry. Chỉ bỏ thao tác chờ sau ACK hợp lệ. Không gửi lại khi chưa rõ kết quả. | [Hợp đồng offline](OFFLINE-CHAT-CONTRACT.md), [chuẩn dữ liệu][data] |
| ARC-008 | SSE cũ giữ tương thích. Resume, cursor và chống trùng theo hợp đồng mới tại nơi đã hỗ trợ. | [ADR-0002][sse], [ADR-0008][resume], [ADR-0009][cursor] |
| ARC-009 | Call Service giữ quyền gọi và consent. SDK LiveKit cho Flutter còn chờ duyệt, không đưa khóa vào client. | [Dependency](DEPENDENCY-ADR.md), [chính sách cuộc gọi][privacy] |
| ARC-010 | Provider chỉ ở server. Kiểm quyền, consent, quota và fallback tại ranh giới dịch vụ. Không bật provider mới. | [ADR-0003][provider], [chính sách cuộc gọi][privacy] |
| ARC-011 | Bảo vệ token trong kho an toàn. Mỗi dịch vụ tự kiểm quyền và không ghi nội dung nhạy cảm vào log. | [ADR-0006][auth], [mô hình đe dọa][threat] |
| ARC-012 | E2EE giữ tắt khi chưa duyệt pilot. Không hạ xuống plaintext hoặc gửi nội dung cho AI. | [ADR-0005][e2ee], [quyết định E2EE](E2EE-MOBILE-DECISION.md), [mô hình E2EE](E2EE-MOBILE-THREAT-MODEL.md) |
| ARC-013 | Tái sử dụng luồng media, thumbnail và quyền truy cập. Không mở URL ngoài quyền đối tượng. | [Quyền media][media], [hợp đồng kỹ thuật](MOBILE-TECHNICAL-CONTRACTS.md) |
| ARC-014 | Đo frame, cold start và mở chat có cache trên thiết bị đại diện. Ngưỡng chưa có baseline native vẫn là đề xuất. | [Kế hoạch kiểm thử](MOBILE_TEST_PLAN.md) |
| ARC-015 | Giới hạn tải nền theo trạng thái kết nối và pin. Chưa có số đo để xác nhận mức tiết kiệm. | [Chính sách chất lượng][quality], [kế hoạch kiểm thử](MOBILE_TEST_PLAN.md) |
| ARC-016 | Dùng bản dịch và định dạng theo locale chung. RTL cần quyết định danh sách locale cụ thể. | [Phạm vi locale](LOCALE-RTL-SCOPE.md), [chuẩn UI][ui] |
| ARC-017 | Giữ log có cấu trúc và loại dữ liệu nhạy cảm. Telemetry mới cần duyệt trước khi gửi ra ngoài. | [Mô hình đe dọa][threat], [dependency](DEPENDENCY-ADR.md) |
| ARC-018 | Chạy unit, widget và kiểm tra chính sách trong CI. Golden, thiết bị và performance cần bằng chứng riêng. | [Kế hoạch kiểm thử](MOBILE_TEST_PLAN.md), [chính sách chất lượng][quality] |
| ARC-019 | Cờ mới mặc định tắt. Khi dừng rollout, giữ dữ liệu chờ và đối soát trước khi mở lại. | [Tương thích phát hành](MOBILE-RELEASE-COMPATIBILITY.md), [đợt phát hành](MOBILE-RELEASE-WAVES.md) |
| ARC-020 | Giữ hợp đồng cũ khi mở rộng schema. Kiểm migration và rollback trước khi gỡ trường hoặc route. | [Chuẩn dữ liệu][data], [quản trị hợp đồng][governance], [ADR-0009][cursor] |
| ARC-021 | Backend chỉ thay khi cần hợp đồng đã duyệt. Dịch vụ giữ phân quyền và nghiệp vụ hiện hữu. | [ADR-0004][services], [ADR-0006][auth], [quản trị hợp đồng][governance] |
| ARC-022 | Kiểm đường dẫn, phụ thuộc và lỗi chính sách mới trong CI. Không tăng baseline để bỏ qua lỗi. | [Cấu trúc Flutter][structure], [chính sách chất lượng][quality], [bộ kiểm tra](../../../scripts/mobile-policy-check.mjs) |

## Kiểm tra

Chạy `node --test scripts/mobile-policy-check.test.mjs` và `node scripts/mobile-policy-check.mjs origin/main` từ gốc repo. Chạy `flutter analyze --no-fatal-infos` và `flutter test` trong `mobile`. Kết quả trên máy phát triển không thay bằng chứng CI hoặc thiết bị thật.

Các quyết định mới về SDK, E2EE, quyền riêng tư và rollout cần phê duyệt riêng trước triển khai. Mục nào chưa có ADR chính thức giữ trạng thái đề xuất.

[structure]: ../../engineering/FLUTTER_STRUCTURE.md
[quality]: ../../engineering/AGENT_QUALITY_GATES.md
[ui]: ../../engineering/FLUTTER_UI_STANDARDS.md
[design]: ../../engineering/DESIGN_SYSTEM.md
[data]: ../../03-interfaces/DATA_CONTRACT_STANDARD.md
[governance]: ../../03-interfaces/CONTRACT_GOVERNANCE.md
[sse]: ../../09-decisions/0002-sse-realtime-delivery.md
[provider]: ../../09-decisions/0003-server-side-ai-provider-secrets.md
[services]: ../../09-decisions/0004-multi-process-backend-container.md
[e2ee]: ../../09-decisions/0005-mls-e2ee-opt-in-pilot.md
[auth]: ../../09-decisions/0006-per-service-authorization.md
[resume]: ../../09-decisions/0008-realtime-resume-and-outbox.md
[cursor]: ../../09-decisions/0009-cursor-pagination-standard.md
[privacy]: ../../06-security/AI_AND_CALL_TRANSLATION_PRIVACY.md
[threat]: ../../06-security/THREAT_MODEL.md
[media]: ../../06-security/MEDIA_ACCESS_CONTROL.md

## Mã nguồn và bằng chứng kiểm thử

Các liên kết chỉ xác định bằng chứng theo phạm vi ghi ở từng dòng. Hồi quy local và giới hạn nằm trong [baseline QA](../../archive/quality/INTEGRATED_QA_BASELINE_20261230.md). Bảng chưa xác nhận toàn bộ ARC hoặc phê duyệt S09.

| Mã | Nguồn | Kiểm thử | Giới hạn |
| --- | --- | --- | --- |
| ARC-001 | [chat_screen.dart](../../../mobile/lib/chat_screen.dart) | [chat_inbox_realtime_characterization_test.dart](../../../mobile/test/chat_inbox_realtime_characterization_test.dart) | Kiểm hồi quy chat; chưa chứng minh mọi module. |
| ARC-002 | [mobile-policy-check.mjs](../../../scripts/mobile-policy-check.mjs) | [mobile-policy-check.test.mjs](../../../scripts/mobile-policy-check.test.mjs) | Kiểm quy tắc import cho thay đổi mới. |
| ARC-003 | [app_providers.dart](../../../mobile/lib/state/app_providers.dart) | [session_entity_store_test.dart](../../../mobile/test/session_entity_store_test.dart) | Kiểm dữ liệu theo phiên; chưa xác nhận mọi ranh giới Riverpod. |
| ARC-004 | [soco_tokens.dart](../../../mobile/lib/core/theme/soco_tokens.dart) | [soco_dark_shell_test.dart](../../../mobile/test/soco_dark_shell_test.dart) | Kiểm shell tối; chưa đối chiếu toàn bộ màn. |
| ARC-005 | [home_shell_navigation.dart](../../../mobile/lib/core/shell/home_shell/home_shell_navigation.dart) | [global_search_navigation_test.dart](../../../mobile/test/global_search_navigation_test.dart) | Kiểm điều hướng hiện có; typed routes và deep link chưa xác nhận. |
| ARC-006 | [chat_local_state.dart](../../../mobile/lib/data/chat_local_state.dart) | [chat_local_state_test.dart](../../../mobile/test/chat_local_state_test.dart) | Kiểm lưu và khôi phục chat; chưa bao phủ mọi repository. |
| ARC-007 | [chat_local_state.dart](../../../mobile/lib/data/chat_local_state.dart) | [chat_local_state_test.dart](../../../mobile/test/chat_local_state_test.dart) | Kiểm gửi lại, lỗi và thay đổi phiên. |
| ARC-008 | [api.dart](../../../mobile/lib/api.dart) | [realtime_resume_api_test.dart](../../../mobile/test/realtime_resume_api_test.dart) | Kiểm resume; cần xác nhận thứ tự trên môi trường phát hành. |
| ARC-009 | [call_history_details.dart](../../../mobile/lib/features/calls/presentation/call_history_screen/call_history_details.dart) | [call_detail_localization_integration_test.dart](../../../mobile/test/call_detail_localization_integration_test.dart) | Kiểm chi tiết cuộc gọi; SDK LiveKit chưa duyệt. |
| ARC-010 | [interpretation_speech.dart](../../../mobile/lib/features/interpretation/data/interpretation_speech.dart) | [chat_translation_settings_figcraft_test.dart](../../../mobile/test/chat_translation_settings_figcraft_test.dart) | Kiểm cài đặt dịch; chưa xác nhận AI Gateway và quota mới. |
| ARC-011 | [session_credentials.dart](../../../mobile/lib/core/storage/session_credentials.dart) | [session_revocation_api_test.dart](../../../mobile/test/session_revocation_api_test.dart) | Kiểm thu hồi phiên; quyền từng dịch vụ cần kiểm riêng. |
| ARC-012 | [E2EE-MOBILE-DECISION.md](../../../docs/proposals/SOVO-MOBILE-v1/E2EE-MOBILE-DECISION.md) | NOT RUN | E2EE chưa mở. Kiểm mật mã và thu hồi thiết bị chưa chạy. |
| ARC-013 | [shared_media_preview.dart](../../../mobile/lib/features/chat/presentation/chat_information/shared_media_preview.dart) | [chat_upload_discard_test.dart](../../../mobile/test/chat_upload_discard_test.dart) | Kiểm xem trước và hủy tải; chưa xác nhận tải tiếp mọi loại tệp. |
| ARC-014 | [MOBILE_TEST_PLAN.md](../../../docs/proposals/SOVO-MOBILE-v1/MOBILE_TEST_PLAN.md) | NOT RUN | Chưa đo p50/p95 trên máy đại diện. |
| ARC-015 | [home_shell_navigation.dart](../../../mobile/lib/core/shell/home_shell/home_shell_navigation.dart) | [provider_offline_screen_test.dart](../../../mobile/test/provider_offline_screen_test.dart) | Kiểm trạng thái mất mạng; chưa đo pin hoặc lưu lượng. |
| ARC-016 | [locale_number.dart](../../../mobile/lib/core/utils/locale_number.dart) | [locale_number_test.dart](../../../mobile/test/locale_number_test.dart) | Kiểm định dạng số; danh sách locale RTL chưa chốt. |
| ARC-017 | [error_reporting.dart](../../../mobile/lib/core/diagnostics/error_reporting.dart) | [error_reporting_test.dart](../../../mobile/test/error_reporting_test.dart) | Kiểm loại dữ liệu nhạy cảm khỏi dòng lỗi; chưa xác nhận telemetry ngoài. |
| ARC-018 | [mobile-policy-ci.yml](../../../.github/workflows/mobile-policy-ci.yml) | [mobile-policy-check.test.mjs](../../../scripts/mobile-policy-check.test.mjs) | Kiểm policy local; CI và thiết bị cần bằng chứng riêng. |
| ARC-019 | [api.dart](../../../mobile/lib/api.dart) | [feed_create_idempotency_test.dart](../../../mobile/test/feed_create_idempotency_test.dart) | Kiểm cờ tạo bài; chưa xác nhận quy trình rollout. |
| ARC-020 | [DATA_CONTRACT_STANDARD.md](../../../docs/03-interfaces/DATA_CONTRACT_STANDARD.md) | [entity_store_test.dart](../../../mobile/test/entity_store_test.dart) | Kiểm SDK entity; migration và client cũ cần kiểm riêng. |
| ARC-021 | [entities.go](../../../backend/internal/httpx/entities.go) | [entities_test.go](../../../backend/internal/httpx/entities_test.go) | Kiểm envelope; thay đổi backend khác cần review riêng. |
| ARC-022 | [mobile-policy-check.mjs](../../../scripts/mobile-policy-check.mjs) | [mobile-policy-check.test.mjs](../../../scripts/mobile-policy-check.test.mjs) | Kiểm import, đường dẫn và lỗi mới. Workflow Mobile chạy policy. |
