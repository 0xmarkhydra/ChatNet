# Quyền sở hữu bảng theo dịch vụ

Phạm vi SOCCO-231, đối chiếu source tại `fc932eb0`. Bảng xác định một dịch vụ
chịu trách nhiệm cho mỗi bảng. Các truy cập SQL trực tiếp từ dịch vụ khác vẫn
đang tồn tại và cần xử lý trong giai đoạn 3.

| Bảng | Dịch vụ sở hữu | Bằng chứng ghi | Truy cập chéo cần xử lý |
| --- | --- | --- | --- |
| `users` | Auth | `backend/cmd/auth/main.go:328` tạo tài khoản | Chat cập nhật hồ sơ và quyền riêng tư tại `backend/cmd/chat/profile.go:167`, `backend/cmd/chat/privacy.go:68`. Chat và Feed đọc hồ sơ. |
| `auth_sessions` | Auth | `backend/cmd/auth/session.go:51` tạo và cập nhật phiên | `backend/internal/authx/session.go:46` đọc phiên cho các dịch vụ. Giữ kiểm tra phiên khi thay đổi đường truy cập. |
| `conversation_members` | Chat | `backend/cmd/chat/groups.go:269` thêm thành viên | Auth, Call, Feed và Translate đọc tư cách thành viên. Ví dụ `backend/cmd/call/main.go:362`, `backend/cmd/feed/activity_notifications.go:22`. |
| `user_blocks` | Chat | `backend/cmd/chat/moderation.go:105` ghi quan hệ chặn | Call và Feed đọc để thực thi quyền truy cập. Ví dụ `backend/cmd/feed/activity_notifications.go:16`. |
| `push_subscriptions` | Chat | `backend/cmd/chat/main.go:323` đăng ký thiết bị | Call và Feed đọc thiết bị nhận thông báo. Ví dụ `backend/cmd/feed/mentions.go:218`. |
| `activity_notifications` | Feed | `backend/cmd/feed/activity_notifications.go:34` tạo thông báo bài viết | Chat ghi thông báo hoạt động nhóm tại `backend/cmd/chat/group_activities.go:433`. |

## Xử lý trong giai đoạn 3

1. Chuyển cập nhật hồ sơ và quyền riêng tư sang hợp đồng do Auth sở hữu.
2. Cung cấp kiểm tra tư cách thành viên và quan hệ chặn từ Chat cho các bên đọc.
   Giữ kiểm tra quyền tại dịch vụ nhận yêu cầu.
3. Cung cấp truy vấn thiết bị nhận từ Chat cho Call và Feed.
4. Chuyển ghi thông báo nhóm sang hợp đồng do Feed sở hữu. Giữ tính chống trùng
   và tính nhất quán khi giao dịch tạo hoạt động hoàn tất.
5. Thay truy cập phiên qua SQL chung bằng hợp đồng Auth sau khi kiểm tra độ trễ
   thu hồi phiên. Giữ hành vi từ chối khi không xác minh được phiên.

Các bước là phạm vi thiết kế cho giai đoạn 3. Chưa thay đổi schema, API hoặc
quyền PostgreSQL. Foreign key và migration vẫn dùng schema chung hiện tại.
