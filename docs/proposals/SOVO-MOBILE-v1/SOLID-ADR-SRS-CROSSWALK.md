# Crosswalk Sovo Mobile và refactor SOLID Slice D

Trạng thái DRAFT, chờ Product và Architecture duyệt thứ tự. SOCCO-249, ARC-001/022. Source `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`.

Nguồn: [Master Spec](MASTER.md), [SRS hiện hành](../../01-product/SOFTWARE_REQUIREMENTS_SPECIFICATION.md), [ADR index](../../09-decisions/README.md), [quy tắc ownership](../../engineering/AGENT_FILE_OWNERSHIP.md). Các ADR hồi cứu vẫn có trạng thái Draft theo index. Bảng này xác định nội dung cần đối chiếu theo gate, chưa xác nhận nghiệm thu.

## Crosswalk gate

| Gate | ADR và SRS liên quan | Kết quả cần có trước khi đi tiếp |
| --- | --- | --- |
| S01 Baseline | ADR-0001–0006; SRS §8 quyết định mở | Đối chiếu phase Web/PWA, E2EE, AI provider và thứ tự Slice D; approval register |
| S02 AS-IS | ADR-0002/0004/0006; REQ-AUTH-003/008, REQ-CHAT-001–016, NFR-SEC-001 | Inventory route, API, state, quyền và source; ảnh hoặc test chưa chạy ghi NOT RUN |
| S03 Gap | ADR-0001/0002/0005; REQ-CHAT-003/009/012/014, NFR-REL-001/002 | Phân loại parity và architectural gaps, ưu tiên giữ hành vi hiện tại |
| S04 IA/flow | ADR-0002/0006; REQ-AUTH-001–009, REQ-CHAT-004/012, NFR-ACC-001–003 | Route/entry/back/deep link, trạng thái offline và quyền; mở rộng tiêu chí accessibility cho mobile |
| S05 Foundations | ADR-0001; NFR-ACC-001–003, NFR-MAINT-001 | FigCraft spike và tokens, kiểm design-system reuse; phạm vi mobile cần tiêu chí riêng |
| S06 Shell | ADR-0002/0006; REQ-AUTH-002/006/007, REQ-CHAT-004/006/014 | Giữ session, unread, refresh và state navigation, chốt tab cùng ownership |
| S07 Module design | ADR-0002/0003/0005/0006; REQ-CHAT, REQ-ID, REQ-FEED, REQ-CALL, REQ-AI, REQ-MKT | Thiết kế theo quyền từng module, không mở E2EE, AI hoặc payment ngoài phạm vi duyệt |
| S08 Design QA | ADR-0001/0005; NFR-ACC-001–003, NFR-PRIV-001 | Parity, responsive, accessibility, locale/RTL, thông báo quyền và review design |
| S09 Contracts | ADR-0002–0006; REQ-AUTH-003/008/009, REQ-CHAT-003/009/014, REQ-CALL-003/004, NFR-DATA-001/002 | Contract, schema, threat model, migration và test plan được duyệt, không làm yếu auth |
| S10 Implementation | ADR-0002–0006; REQ-CHAT/FEED/CALL/AI/MKT, NFR-REL-001/002 | Module có phê duyệt, test fixture, policy, analyzer, contract gate, rollback |
| S11 Release | ADR-0001/0004/0005/0006; NFR-DATA-001/002, NFR-OBS-001/002, REQ-ECON-001 | Staging, signing và device evidence, compatibility, rollback, security và owner approval |

Các mã REQ/NFR trên là tham chiếu SRS gốc. Các yêu cầu mới dành riêng cho native mobile cần được chốt trong Master Spec/ADR trước triển khai.

## Xung đột và thứ tự đề xuất

1. S01–S05 thực hiện tài liệu và kiểm kê có điều kiện đồng thời với Slice D. S06 trở đi chờ xử lý P0 và phê duyệt scope theo Master.
2. Ưu tiên hoàn tất characterization và refactor chat hiện có (SOCCO-135, 149, 159, 240) trước khi làm lại cấu trúc shell/chat của Sovo. Baseline đã có các part chat và commit `6831feab` chuyển forward vào repository. Điều này chưa chứng minh các ticket đã nghiệm thu.
3. S06 dùng shell đã ổn định theo SHA được duyệt, giữ session, realtime, deep link và state khi chuyển tab. Thay đổi tab hoặc luồng native phải qua quyết định Product. Không cho hai nhánh sửa song song cùng file chỉ vì chúng ở worktree khác.
4. S07–S10 chỉ giao từng module đã duyệt. Khi cần sửa file thuộc người khác, gửi patch đề xuất và chờ bàn giao rõ ràng. S11 chỉ sau khi CI, thiết bị và quyết định phát hành có bằng chứng.

## Ownership chat và shell

Các quyền dưới đây ghi theo Plane SOCCO-199, các cập nhật 28/11 và Stage 2. Phải xác minh còn hiệu lực với coordinator trước khi giao sửa mới. Không tự chuyển quyền.

| File / phạm vi | Người giữ quyền được ghi nhận | Trạng thái cho Slice D / Sovo |
| --- | --- | --- |
| `mobile/lib/chat_screen.dart`, `presentation/conversation_list_presenter.dart` | Florentino, SOCCO-199 | Giữ khóa ghi đến khi bàn giao; SOCCO-165/172 từng ghi xung đột |
| `mobile/lib/home_shell.dart` | Fennik, giới hạn nối hành động tạo Story | Cần xác nhận quyền cho phạm vi shell rộng hơn |
| `mobile/lib/app.dart` | Lorion, giới hạn callback đổi locale | Cần xác nhận quyền cho route và session ngoài phạm vi cũ |
| `mobile/lib/presentation/soco_bottom_navigation.dart` | Chưa xác nhận chủ ghi hiện tại | BLOCKED, không giao sửa khi chưa chốt |
| `mobile/lib/presentation/mobile_shell_state.dart` | Chưa có bàn giao rõ ràng được xác minh | BLOCKED, cần một người giữ quyền |
| `mobile/lib/features/chat/presentation/screens/chat_screen_*.dart` | Chưa xác nhận từng file sau khi tách part | BLOCKED; coordinator cần giao cụ thể, không suy từ quyền file gốc |
| `mobile/lib/data/chatnet_repositories.dart` | SOCCO-149/159 liên quan, quyền chuyển chưa xác nhận | BLOCKED, không sửa song song read receipt và forwarding |
| `mobile/lib/localization.dart` | Liliana, quyền giới hạn key đã duyệt | Chờ bàn giao khi cần sửa locale chung |

Điểm cần duyệt: tên người chịu trách nhiệm cho từng file còn mở, phạm vi và thời điểm bàn giao, SHA baseline khi Slice D kết thúc, thứ tự S06/S10. Không có xác nhận owner trong đợt tài liệu này. Runtime NOT RUN.

## Cập nhật ownership 2026-12-28

Nguồn: `f9400a02`. Trạng thái vẫn là DRAFT.

Bảng ownership ở trên ghi quyền từ tháng 11. Công việc hiện chia theo nhánh, nên bảng đó chỉ còn giá trị lịch sử. Các file `chat_screen_*.dart` không còn tồn tại.

| File / phạm vi | Người ghi hiện tại |
| --- | --- |
| `mobile/lib/chat_screen.dart` | `nguyentoanA`, từ 2026-12-24 |
| `mobile/lib/localization.dart` | Mỗi lần một nhánh, ghi trong comment nhận việc |
| `home_shell.dart`, `app.dart`, `presentation/soco_bottom_navigation.dart`, `presentation/mobile_shell_state.dart`, `data/chatnet_repositories.dart` | Chưa giao cố định. Nhánh nhận việc khai báo trước khi sửa |

Chờ chủ sản phẩm duyệt:

1. Thứ tự Slice D và Sovo. Đề xuất: hoàn tất Sovo Mobile trước, Slice D bắt đầu sau từ SHA được duyệt. Lý do: giao diện chat và shell đã đổi nhiều so với baseline của bảng, còn nhánh refactor SOLID đang để riêng, chưa gộp. Đề xuất này thay mục 2 ở phần "Xung đột và thứ tự đề xuất".
2. Bảng ownership trên đây.
