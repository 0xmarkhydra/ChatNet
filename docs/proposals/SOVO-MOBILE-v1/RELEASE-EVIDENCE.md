# SOVO Mobile — bằng chứng nghiệm thu REL

Đối chiếu REL-001–021 theo [MASTER](../../archive/proposals/SOVO-MOBILE-v1/MASTER.md#10-release--acceptance) và [ma trận thiết kế](DESIGN-TRACE-MATRIX.md). Trạng thái đánh giá toàn bộ yêu cầu, dựa trên tài liệu và bằng chứng được dẫn theo commit. Các bản thiết kế và kết quả trên nhánh riêng cần được kiểm tra lại tại SHA tích hợp trước khi nghiệm thu.

| Mã | Trạng thái | Bằng chứng hiện có và phần còn thiếu |
| --- | --- | --- |
| REL-001 | BLOCKED | [63adbed7](https://github.com/0xmarkhydra/ChatNet/commit/63adbed7): 19 màn, API route PASS; ảnh thiết bị và quyền chưa kiểm. |
| REL-002 | NOT RUN | [e3ef5aba](https://github.com/0xmarkhydra/ChatNet/commit/e3ef5aba): spike công cụ; chưa xác nhận đủ màn, sheet, dialog, ngoại lệ. |
| REL-003 | NOT RUN | [Ma trận thiết kế](DESIGN-TRACE-MATRIX.md) liên kết đặc tả; cần kiểm wireframe, high fidelity và prototype. |
| REL-004 | NOT RUN | [50f9b574](https://github.com/0xmarkhydra/ChatNet/commit/50f9b574): token tối còn lệch; chưa kiểm đầy đủ trên màn. |
| REL-005 | NOT RUN | [dd5e06b5](https://github.com/0xmarkhydra/ChatNet/commit/dd5e06b5): kế hoạch ma trận thiết bị; chưa đo đủ kích thước và hướng màn hình. |
| REL-006 | NOT RUN | [49dfc672](https://github.com/0xmarkhydra/ChatNet/commit/49dfc672): sơ đồ điều hướng; chưa chạy prototype toàn bộ. |
| REL-007 | NOT RUN | [Ma trận thiết kế](DESIGN-TRACE-MATRIX.md) có đặc tả trạng thái; chưa kiểm mọi màn và trường hợp recovery. |
| REL-008 | BLOCKED | [fd08964a](https://github.com/0xmarkhydra/ChatNet/commit/fd08964a): đã ghi quyết định phạm vi thiết kế; còn duyệt foundations, shell, module, tích hợp. |
| REL-009 | BLOCKED | S07, S09 và S10 còn mở; cần phê duyệt thiết kế, nghiệp vụ và contract theo module. |
| REL-010 | BLOCKED | SOCCO-248, 255 còn mở; release wave và cơ chế kiểm soát rollout chờ quyết định. |
| REL-011 | NOT RUN | [66aff022](https://github.com/0xmarkhydra/ChatNet/commit/66aff022): bảng parity; chưa xác nhận giữ đủ chức năng qua kiểm thử tích hợp. |
| REL-012 | NOT RUN | [50f9b574](https://github.com/0xmarkhydra/ChatNet/commit/50f9b574): đối chiếu token; golden, responsive và accessibility toàn bộ chưa chạy. |
| REL-013 | BLOCKED | [dd5e06b5](https://github.com/0xmarkhydra/ChatNet/commit/dd5e06b5): test plan và ngân sách đề xuất; SOCCO-268 chưa chốt và đo thiết bị. |
| REL-014 | NOT RUN | Kế hoạch test locale trong dd5e06b5; cần chạy toàn bộ locale, scaling và RTL theo quyết định SOCCO-260. |
| REL-015 | NOT RUN | Chưa có bằng chứng usability, beta hoặc feedback. |
| REL-016 | NOT RUN | Source có `backend/internal/database/migrate_test.go`; chưa kiểm migration và recovery của bản tích hợp. |
| REL-017 | BLOCKED | [37d27bbf](https://github.com/0xmarkhydra/ChatNet/commit/37d27bbf): đã lập bảng môi trường; QA, alpha, beta, RC và ký release chưa đủ bằng chứng. |
| REL-018 | NOT RUN | [cff9dba2](https://github.com/0xmarkhydra/ChatNet/commit/cff9dba2): 140 mã có dòng; API/ADR, node FigCraft và test riêng từng mã chưa xác minh. |
| REL-019 | BLOCKED | Bảng DoD dưới đây còn mục cần nghiệm thu. |
| REL-020 | BLOCKED | Quy tắc trong [MASTER](../../archive/proposals/SOVO-MOBILE-v1/MASTER.md#traceability-và-definition-of-done); các quyết định nghiệp vụ, kiến trúc và dữ liệu còn mở. |
| REL-021 | BLOCKED | [e3ef5aba](https://github.com/0xmarkhydra/ChatNet/commit/e3ef5aba): đã khảo sát FigCraft; nguồn thiết kế và tài liệu cũ cần thống nhất. |

## Definition of Done

| Hạng mục | Trạng thái | Điều kiện hoàn tất |
| --- | --- | --- |
| Spec | BLOCKED | Master và scope module được duyệt. |
| Parity | NOT RUN | Kiểm chứng mọi tính năng được duyệt giữ lại. |
| Design và tokens | BLOCKED | Duyệt từng module, các state, token sáng/tối và thiết kế tích hợp. |
| Code | BLOCKED | Triển khai module theo contract đã duyệt và đúng phạm vi. |
| Test | NOT RUN | Chạy bộ hồi quy trên cùng SHA tích hợp, lưu kết quả. |
| Security | BLOCKED | Duyệt E2EE, quyền và quy tắc dữ liệu; có kết quả kiểm tra. |
| Performance | BLOCKED | Duyệt ngân sách, đo baseline và hồi quy. |
| Accessibility và localization | NOT RUN | Kiểm tra công cụ hỗ trợ, scaling và các locale đã duyệt. |
| Migration | NOT RUN | Kiểm tra nâng cấp và recovery nếu áp dụng. |
| Docs | NOT RUN | Kiểm tra traceability đầy đủ, ADR và tài liệu vận hành. |
| Acceptance | BLOCKED | Có bằng chứng các mục trên và quyết định nghiệm thu từ owner. |

Chưa có kết quả nghiệm thu release. Bảng cập nhật theo bằng chứng ngày 2026-12-20.
