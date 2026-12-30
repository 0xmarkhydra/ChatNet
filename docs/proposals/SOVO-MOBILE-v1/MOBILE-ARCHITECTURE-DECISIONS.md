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
