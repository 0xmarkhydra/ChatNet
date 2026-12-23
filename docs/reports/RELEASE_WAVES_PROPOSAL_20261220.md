# Đề xuất đợt tích hợp refactor/solid vào main (SOCCO-248)

Trạng thái: **đề xuất, chờ chủ dự án duyệt**. Tài liệu này chỉ chia việc và nêu rủi ro. Việc mở PR vào main (SOCCO-184), deploy (SOCCO-244) và chọn bản phát hành vẫn do chủ dự án quyết.

Cơ sở: refactor/solid tại efbeaae6 chứa đủ commit của main fc932eb0, migration giống hệt main, khác main ở 601 file. Bằng chứng test ở `REFACTOR_SOLID_EVIDENCE_20261220.md`.

## Cách chia

Đề xuất chia theo mức rủi ro khi chạy thật. Mỗi đợt là một PR riêng, tạo từ main và lấy đúng các file của đợt đó từ refactor/solid, để người review chỉ đọc một mảng.

| Đợt | Nội dung | Ảnh hưởng người dùng | Kiểm tra trước khi gộp |
|---|---|---|---|
| 0 | CI và script: runner 6 luồng, cổng kích thước file, quét bảo mật, kiểm tra API contract, Go integration, seed dev, tài liệu | Không | Runner chạy đủ 6 luồng trên máy CI có mạng (govulncheck cần vuln.go.dev) |
| 1 | Sửa bảo mật backend: marketplace dùng phiên có kiểm tra thu hồi, giới hạn lượt dịch và trả 429, nâng vite 7.3.8 | Nhỏ: người dùng dịch quá nhanh sẽ thấy báo chờ | Go integration, test route contract |
| 2 | Backend SOLID: tách store cho auth, call, chat, feed; test route contract; test sở hữu bảng | Không đổi API, trừ câu báo lỗi 500 khi lưu bài giờ là "cannot save" | Go integration, race detector |
| 3 | Web: gom luồng bình luận, mutation engine cho lưu bài và đăng lại, dọn ảnh xem trước khi gửi nhiều tệp lỗi | Có: đăng lại khi mất mạng giờ tự xác minh, bài trích dẫn thì nhắc kiểm tra | lint, typecheck, 1.753 test, build, kiểm tra tay trên trình duyệt |
| 4 | Flutter: tách file, repository, i18n tách nhỏ, giao diện FigCraft đã gộp | Có, lớn nhất: giao diện chat và điều hướng | 801 test, analyze, build Android, nghiệm thu giao diện của chủ dự án |
| 5 | Desktop (Electron) | Nhỏ | Đóng gói và smoke test trên máy có màn hình (SOCCO-129) |

Thứ tự đề xuất: 0 → 1 → 2 → 3 → 5 → 4. Flutter để cuối vì nặng nhất về giao diện và cần nghiệm thu bằng mắt. Lúc đó đội có thể cân nhắc tách 4 thành 2 PR: tái cấu trúc không đổi giao diện trước, giao diện FigCraft sau.

## Cách khác

Gộp một PR duy nhất từ refactor/solid, review theo từng thư mục. Nhanh hơn, nhưng PR 601 file khó review, và khó quay lại nếu một mảng có lỗi.

## Rủi ro cần quyết trước

1. **File nhị phân 17 MB trong lịch sử:** commit b488dc0c lỡ thêm `backend/auth`, commit sau đã xóa, nhưng file vẫn nằm trong lịch sử nhánh. Nếu chia đợt như trên (PR mới tạo từ main), file này không theo vào main. Nếu gộp nguyên nhánh thì nên squash.
2. **Nhánh của người khác chưa gộp:** 6 nhánh xung đột còn để nguyên (xem `BRANCH_RECONCILIATION_20261220.md`). Cần biết nhánh nào còn sống trước khi gộp đợt 4.
3. **Client cũ:** đợt 1 thêm phản hồi 429 cho API dịch. Bản Flutter và web cũ đã xử lý lỗi chung, nhưng nên kiểm tra trên bản đang phát hành.
4. **Quay lại:** đợt 0–3 không có migration nên revert PR là đủ. Đợt 4 cần giữ bản APK cũ để cài lại nếu phải lùi.
