# Ưu tiên và đợt phát hành mobile

Bản đề xuất 0.1 cho AGENT-63. Đối chiếu 140 mã trong [ma trận thiết kế](DESIGN-TRACE-MATRIX.md). Ưu tiên áp dụng cho phần thay đổi mobile. Mọi đợt phải giữ chức năng hiện hữu theo quyền và hợp đồng hiện tại. Không gỡ tính năng vì mã thuộc đợt sau. Kế hoạch không cấp quyền phát hành, bật provider hoặc thay đổi production.

## Thứ tự

- P0, đợt 0 · Nền và kiểm thử fixture. Chốt quyền, hợp đồng, thiết kế nền và parity trước khi mở tính năng mới. Kiểm dữ liệu, offline và khôi phục trên môi trường cô lập.
- P1, đợt 1 · Nội bộ. Ưu tiên chat, danh bạ, bảng tin, hồ sơ và giao dịch hiện hữu. Cần artifact đã ký, kiểm thử iOS và Android, bằng chứng hồi quy và quyền truy cập.
- P2, đợt 2 · Pilot. Chỉ mở cho nhóm đồng ý tham gia sau khi kiểm thử và duyệt riêng từng capability. Theo dõi lỗi, chi phí, quyền riêng tư và khả năng quay lui.
- P3, đợt 3 · Mở rộng có điều kiện. Không mở tính năng phụ thuộc provider hoặc chính sách chưa duyệt. Mỗi lần tăng nhóm cần quyết định của chủ phát hành.

## Phân bổ mã

Mỗi khoảng gồm cả hai đầu. Mỗi mã xuất hiện đúng một lần. Các yêu cầu an toàn áp dụng từ đợt đầu, kể cả khi tính năng tương ứng chưa mở.

| Ưu tiên | Mã |
| --- | --- |
| P0 | PD-001–004, UX-002, UX-007, IA-001, IA-006, IA-008, DS-001–007, DS-010–012, MSG-013, AI-013, AI-015, ARC-001–008, ARC-011–014, ARC-016–020, ARC-022, REL-001–009, REL-011–014, REL-016, REL-018–021 |
| P1 | UX-003–006, IA-002–005, IA-007, IA-009–010, DS-008–009, MSG-001–010, MSG-012, MSG-014, SOC-001–015, TRV-002–006, TRV-009, TRV-011–013, TRV-016, AI-003, AI-009, AI-014, ARC-009–010, ARC-015, ARC-021, REL-010, REL-017 |
| P2 | UX-001, SOC-016, AI-001–002, AI-004, AI-007, AI-010–012, AI-016, TRV-001, TRV-017, REL-015 |
| P3 | MSG-011, AI-005–006, AI-008, TRV-007–008, TRV-010, TRV-014–015, TRV-018 |

## Điều kiện chuyển đợt

Ghi SHA, artifact, thiết bị, kết quả và người duyệt theo [chính sách tương thích](MOBILE-RELEASE-COMPATIBILITY.md). Dừng mở rộng khi có lỗi quyền, mất dữ liệu, crash hoặc vượt ngân sách đã duyệt. Tắt capability mới, giữ thao tác chờ và đối soát ACK trước khi mở lại. Không hạ mức mã hóa hoặc tự chia sẻ vị trí.

Chủ sản phẩm cần duyệt thứ tự và phạm vi. Chủ phát hành duyệt riêng từng đợt. Chưa có quyết định phát hành trong tài liệu này. Ghi quyết định thực tế vào [sổ phê duyệt](../../00-governance/APPROVAL_REGISTER.md).
