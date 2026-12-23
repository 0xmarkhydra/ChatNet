# SOC-014 — Hợp đồng sự kiện riêng tư (AGENT-51)

Trạng thái: đặc tả để duyệt và triển khai ở AGENT-42, **chưa phải API đang chạy**.
Mốc đối chiếu: `4b5a61e61eb16685c574cf6f235186a87ac64eae`. Phạm vi: quyền xem, RSVP và liên kết chat; không thiết kế UI, không lập cơ chế mời qua URL, không tự thêm người vào chat.

## 1. Hiện trạng và tương thích

- Feed sở hữu `GET /api/feed/events`, `POST /api/feed/events`, `POST /api/feed/events/{id}/rsvp` (backend/cmd/feed/events.go). GET trả mảng tối đa 100, sắp xếp startsAt tăng, id giảm; POST tạo và RSVP going của tác giả; RSVP upsert theo event/user. Hiện GET và RSVP chưa phân quyền sự kiện. Migration 042 chưa có visibility hay danh sách mời.
- Web `frontend/src/features/feed/api/events.ts` và Flutter `mobile/lib/features/feed/presentation/events_screen.dart` đang gửi title, description, location, startsAt và Web có conversationId tùy chọn. Không đổi tên trường, kiểu ID, cấu trúc mảng hoặc response RSVP hiện có. `GET /api/events` là SSE chat khác hoàn toàn, không sửa.
- `visibility` mới mặc định `public` khi client cũ bỏ qua. Event cũ không có phạm vi riêng tư đã khai báo giữ public (không đoán ý định từ conversationId). Liên kết chat vẫn phải kiểm quyền riêng của chat. Không làm tăng khả năng xem chat.

## 2. Quyền truy cập (server là nguồn sự thật)

Với event public: mọi tài khoản đã xác thực xem và RSVP khi chưa bắt đầu, trừ quy tắc chặn người dùng áp dụng chung bên dưới.
Với event private: cho phép tác giả **HOẶC** thành viên hiện tại của nhóm liên kết **HOẶC** người có ID trong danh sách mời. Không yêu cầu khách mời trở thành thành viên nhóm. Quyền tính lại mỗi request. Không dùng trạng thái RSVP cũ làm quyền xem. Người rời nhóm còn lời mời thì vẫn xem event nhưng không mở chat; nếu không còn cả hai quyền thì bị chặn ngay. Nhóm bị xóa không làm event tự chuyển public.

| Vai trò ở event private | List/detail | RSVP trước giờ bắt đầu | conversationId trong response / mở chat |
|---|---|---|---|
| Tác giả | Có | Có | Chỉ nếu còn quyền thành viên chat |
| Thành viên nhóm liên kết | Có | Có | Có, chat kiểm lại quyền |
| Khách mời ngoài nhóm | Có | Có | Không; không tự join chat |
| Người ngoài/đã rời không còn lời mời | Không | Không, 404 | Không |
| Viewer và tác giả có chặn nhau (bất kỳ chiều nào) | Không, kể cả public/member/invitee | Không, 404 | Không |
| Chưa đăng nhập | 401 | 401 | Không |

Nếu event public liên kết nhóm, người ngoài chỉ thấy thông tin event, không thấy ID chat. Không đưa danh sách ID người được mời vào response thường; không mở quyền quản trị/chat, danh bạ hoặc hồ sơ qua event. `cmd/feed/events.go` hiện chưa áp dụng kiểm tra chặn người dùng. AGENT-42 phải bổ sung quy tắc đối xứng dưới đây, không được bypass bằng invite hoặc membership. Khi không có quyền, detail/RSVP dùng cùng lỗi 404 như ID không tồn tại, không lộ title/count/visibility.

## 3. API mục tiêu cho AGENT-42

Tất cả route dùng bearer auth, JSON, Cache-Control: no-store cho dữ liệu event. Gateway giữ prefix /api/feed; không thêm tuyến SSE.

### Quy tắc chặn người dùng (bổ sung sau duyệt)

- Dùng `user_blocks`: nếu có dòng `(blocker_id=viewer, blocked_id=creator)` **hoặc** chiều ngược lại, viewer không được xem event của creator dù public, là thành viên nhóm hay có lời mời. Creator vẫn xem được event của chính mình. Các event của người thứ ba không tự mất quyền chỉ vì hai khách mời chặn nhau.
- List lọc trước sort/limit; detail và RSVP trả cùng 404 `{"error":"event not found"}` như ID không tồn tại, kiểm lại ở mọi request và trước ghi RSVP. Không lộ title, count, visibility, ID chat hay quan hệ chặn. RSVP đã có không cấp quyền; count chỉ gồm RSVP của người còn quyền xem. Bỏ chặn thì tính lại quyền theo public/member/invitee hiện tại; không tự cấp lời mời mới hay gửi thông báo bù.
- Tạo event private: nếu creator và bất kỳ invitee nào có chặn nhau ở một trong hai chiều, từ chối toàn bộ request bằng 400 `{"error":"invalid event fields"}` như invitee không hợp lệ; không nêu ID hoặc hướng chặn, không ghi event/invite/RSVP. Kiểm trong transaction tạo. Không lặng lẽ bỏ người bị chặn khỏi danh sách. Không có API mời sau khi tạo trong phạm vi này.

### POST /api/feed/events

`title` trim 1–160 rune, `startsAt` RFC3339, `description` và `location` tùy chọn (chuỗi). Giữ giới hạn body 4 KB. `visibility`: public hoặc private, mặc định public. `conversationId`: ID dương của nhóm tùy chọn, người tạo phải là thành viên khi gắn. `inviteeIds`: mảng ID tài khoản dương, tùy chọn, tối đa 100 phần tử, trùng lặp gom một, chỉ dùng khi private; không lưu chủ event thành invitee. Private cần conversationId hợp lệ hoặc ít nhất một khách mời hợp lệ khác tác giả. Nếu nhóm và danh sách đều có, áp dụng OR. Public mà gửi danh sách mời khác rỗng → 400; không silently chuyển private thành public. ID tài khoản/nhóm sai → lỗi chung không lộ người ngoài. Dữ liệu event, invite và RSVP going của creator tạo trong một transaction.

Request mẫu (dữ liệu giả):

```json
{"title":"Gặp gỡ cuối tuần","description":"Buổi giao lưu","location":"Hà Nội","startsAt":"2026-12-27T10:00:00+07:00","visibility":"private","conversationId":123,"inviteeIds":[456,789]}
```

201, response đầy đủ cho creator có quyền chat:

```json
{"id":321,"creatorId":100,"title":"Gặp gỡ cuối tuần","description":"Buổi giao lưu","location":"Hà Nội","startsAt":"2026-12-27T03:00:00Z","visibility":"private","conversationId":123,"goingCount":1,"interestedCount":0,"myRsvp":"going","createdAt":"2026-12-23T09:00:00Z"}
```

### GET /api/feed/events và GET /api/feed/events/{id} (detail mới)

List 200 mảng SocialEvent, filter theo quyền TRƯỚC sort/limit 100; loại event không quyền khỏi toàn bộ response. Detail 200 cùng shape một item; 404 khi mất quyền/ID không tồn tại. `visibility` là trường thêm; `conversationId` chỉ trả nếu viewer có quyền chat (bỏ key nếu không); myRsvp bỏ khi chưa RSVP. Count chỉ từ RSVP đang có quyền xem tương ứng, không trả dữ liệu từng người. Khách mời ngoài nhóm nhận:

```json
{"id":321,"creatorId":100,"title":"Gặp gỡ cuối tuần","description":"Buổi giao lưu","location":"Hà Nội","startsAt":"2026-12-27T03:00:00Z","visibility":"private","goingCount":1,"interestedCount":0,"createdAt":"2026-12-23T09:00:00Z"}
```

### POST /api/feed/events/{id}/rsvp

Request giữ nguyên:

```json
{"status":"going"}
```

Chấp nhận going/interested/declined. Kiểm quyền trong transaction trước upsert; nếu sự kiện đã bắt đầu thì 409 (event vẫn xem được). Lặp cùng giá trị không tăng số lượng, retry an toàn. Response 200:

```json
{"eventId":321,"status":"going"}
```

### Mã lỗi

| HTTP | Body ví dụ | Khi nào |
|---|---|---|
| 400 | {"error":"invalid event fields"} | JSON, title/startsAt/visibility, ID định dạng, tập mời không hợp lệ |
| 401 | {"error":"unauthorized"} | Thiếu/sai phiên |
| 403 | {"error":"group membership required"} | Tạo event gắn nhóm không thuộc quyền thành viên (không trả metadata nhóm) |
| 404 | {"error":"event not found"} | ID không tồn tại hoặc viewer ngoài phạm vi; cùng response |
| 409 | {"error":"event already started"} | Event xem được nhưng đã qua thời điểm RSVP |
| 503 | {"error":"cannot save event"} | DB không khả dụng; không trả kết quả giả |

## 4. Dữ liệu, phát hành

AGENT-42 chọn migration số chưa dùng theo điều phối; chỉ thêm `visibility` default public + bảng event_invitees (event_id,user_id khóa ghép, FK cascade); kiểm constraints, chỉ truy vấn theo user và event. Không ghi dữ liệu thật. Kiểm quyền ngay truy vấn list/detail; với RSVP serialize quyền cùng thao tác (row lock và membership lúc cần), không SELECT toàn bộ rồi filter ở client. Lời mời và nhóm không chuyển quyền sang API chat; nếu quyền chat bị thu hồi, ẩn conversationId và chat server từ chối. Thay đổi phạm vi event hoặc thu hồi lời mời sau tạo chưa có route trong phiếu; không thêm UI/route ngoài scope. Triển khai backend và kiểm test trước cho Web/mobile hiển thị private. Không enable gửi private trên client cũ chưa biết phạm vi.

## 5. Ma trận kiểm thử bắt buộc cho AGENT-42 (fixtures)

| Ca | Kết quả |
|---|---|
| Creator tạo public với body cũ, không visibility | 201 public, creator RSVP going, list public |
| Private group A + khách mời B ngoài nhóm | Creator, member A, B thấy; outsider list không có và detail/RSVP 404 |
| Private chỉ invite B | B và creator thấy; member A không có lời mời không thấy |
| Private không group và không khách mời | 400, không tạo hàng event/invite/RSVP |
| Creator không thuộc group được gắn | 403, không ghi dữ liệu |
| B có lời mời nhưng không phải member | Không conversationId; mở chat vẫn 403 |
| Member A rời nhóm (không mời) | list/detail/RSVP mất quyền; 404; không lộ count |
| A rời nhóm nhưng được mời trực tiếp | Còn thấy event và RSVP; không chat |
| Group bị xóa | Private vẫn private; chỉ creator và invitees thấy |
| Body invite trùng lặp / lỗi ID | Trùng gom một; lỗi 400 và rollback |
| RSVP going hai lần; interested; declined | Count 1 rồi chuyển đúng; không trùng |
| RSVP sau startsAt | 409 với người có quyền; outsider vẫn 404 |
| Creator chặn viewer / viewer chặn creator, public và private (member + invitee) | Cả hai chiều: không có trong list, detail/RSVP 404, không trả title/count/chat ID |
| Creator mời người đã chặn mình hoặc mình đã chặn (cùng invitee hợp lệ) | 400 chung; không ghi event, invite hoặc RSVP; không lộ ai chặn |
| Đã RSVP trước khi bị chặn; bỏ chặn sau đó | Khi bị chặn mất quyền, RSVP cũ không giữ quyền hoặc được tính count; bỏ chặn chỉ khôi phục theo quyền hiện tại |
| Hai khách mời chặn nhau trên event của người thứ ba | Không tự thu hồi quyền xem/RSVP nếu creator không chặn họ và họ có quyền theo event |
| 101 event nhưng chỉ có 1 được phép | Filter trước limit, authorized event vẫn thấy |
| Mất DB/phiên không hợp lệ | 503/401, không expose event hay giả success |

Test chạy trên PostgreSQL test riêng (AGENT-72); ghi rõ trạng thái NOT RUN nếu chưa triển khai.
