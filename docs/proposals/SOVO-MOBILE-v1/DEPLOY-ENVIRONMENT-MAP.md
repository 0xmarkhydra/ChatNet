# Đối chiếu môi trường triển khai

Phạm vi là REL-017 tại `MASTER.md`. Đối chiếu cấu hình trong repository và
deployment records của GitHub cho ChatNet. Ngày kiểm tra 20/12/2026.
Không thay đổi cấu hình hoặc kích hoạt triển khai.

| Môi trường trong spec | Bằng chứng | Kết quả |
| --- | --- | --- |
| Dev | `mobile/RAILWAY.md` mô tả dịch vụ preview trong Railway dev. GitHub có deployment `ChatNet / dev`, commit `6072b3f3`, trạng thái cuối `inactive`. | Có dấu vết triển khai dev. Chưa xác minh dịch vụ đang chạy. |
| QA | Không có cấu hình QA trong repository hoặc deployment record mang tên QA. | Chưa tìm thấy môi trường tương ứng. |
| Staging | Không có cấu hình staging trong repository hoặc deployment record mang tên staging. | Chưa tìm thấy môi trường tương ứng. |
| Alpha | Không có cấu hình alpha trong repository hoặc deployment record mang tên alpha. | Chưa tìm thấy môi trường tương ứng. |
| Beta | Không có cấu hình beta trong repository hoặc deployment record mang tên beta. | Chưa tìm thấy môi trường tương ứng. |
| RC | Không có cấu hình RC trong repository hoặc deployment record mang tên RC. | Chưa tìm thấy môi trường tương ứng. |
| Production | GitHub ghi nhận `ChatNet / production`, commit `fc932eb0`, trạng thái cuối `success`. `mobile/RAILWAY.md` mô tả các bước kích hoạt Flutter Web sau phê duyệt. | Có deployment record production. Trạng thái của từng dịch vụ Flutter chưa xác minh trực tiếp. |

## Docker và CI

`docker-compose.yml` định nghĩa PostgreSQL, Redis, backend và frontend để chạy
cục bộ. `docker compose config --quiet` thành công. Docker Engine trả lỗi 500
khi truy vấn container, nên chưa xác minh container đang chạy.

`.github/workflows/flutter-web-ci.yml` kiểm tra image và HTTP của bản Flutter
Web. Workflow không triển khai. Deployment record `ChatNet / env` tại commit
`348f91d1` có trạng thái cuối `inactive`. Chưa có bằng chứng xác định record
này thuộc môi trường nào trong REL-017.

## Giới hạn xác minh

Danh sách GitHub deployments có tên `ChatNet / dev`, `ChatNet / production`
và `ChatNet / env`. Tên record không xác nhận cấu hình hiện tại trên Railway.
Không truy cập được dashboard Railway qua Chrome. Cần kiểm tra trực tiếp
Railway để xác nhận môi trường và trạng thái dịch vụ hiện tại, nhất là các
môi trường chưa tìm thấy record.
