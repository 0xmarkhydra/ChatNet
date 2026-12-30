# Báo cáo phân tích kiến trúc dữ liệu chuẩn hóa ChatNet

## 1. Kết luận

Mô hình Has + Object phù hợp với mục tiêu giảm dữ liệu trùng lặp trên Web, PWA và Flutter. Việc tách quan hệ, đối tượng, trạng thái tạm và đồng bộ giúp nhiều màn hình dùng chung dữ liệu. PostgreSQL và dịch vụ backend vẫn quyết định dữ liệu hợp lệ và quyền truy cập.

[PR #633](https://github.com/0xmarkhydra/ChatNet/pull/633) cung cấp nền tảng ban đầu. Hai route mới trả snapshot cho danh sách bạn bè và lời mời. Web đọc snapshot; Flutter chuyển danh sách bạn bè sang route mới. Route cũ vẫn tồn tại. `EntityStore` và `EntityClient` có test riêng, nhưng các màn hình này chưa dùng store để chia sẻ đối tượng hay đồng bộ delta.

**Khuyến nghị**: giữ hướng kiến trúc và cách bổ sung route. Chưa coi PR là bằng chứng giảm tải hoặc hoàn tất đồng bộ. Chốt một hợp đồng duy nhất, bổ sung kiểm thử tích hợp và đo trước/sau ở Contacts trước khi mở rộng sang Chat hoặc Feed.

## 2. Phạm vi và bằng chứng

- [BA](https://github.com/0xmarkhydra/ChatNet/blob/1cc9da1d4e600c365c4407f40501034172efe3cf/docs/engineering/ENTITY_DATA_BA.md) mô tả nghiệp vụ, vòng đời và lộ trình.
- [Quy chuẩn](https://github.com/0xmarkhydra/ChatNet/blob/1cc9da1d4e600c365c4407f40501034172efe3cf/docs/engineering/DATA_STANDARDS.md) mô tả hợp đồng API, SDK, cache, lỗi và kiểm thử.
- [SDK Web](https://github.com/0xmarkhydra/ChatNet/blob/1cc9da1d4e600c365c4407f40501034172efe3cf/frontend/src/shared/api/entityStore.ts) và [SDK Flutter](https://github.com/0xmarkhydra/ChatNet/blob/1cc9da1d4e600c365c4407f40501034172efe3cf/mobile/lib/core/api/entity_store.dart) được đọc cùng adapter Contacts, route Go và test trong PR.
- Đầu nhánh được xem xét là `1cc9da1d4e600c365c4407f40501034172efe3cf`. PR nhắm `main` tại `bd2063702ad304dda6a45e6528e72a5475d079e6`. Mốc `sub-main` khi xem xét là `5e23db61e7280973fa424dfdce6c4931f87426b4`.
- [Diff PR](https://github.com/0xmarkhydra/ChatNet/pull/633/files) gồm 18 tệp. Báo cáo đánh giá phần thay đổi trong PR. Không suy rộng kết quả sang toàn bộ hệ thống.

## 3. Mô hình nghiệp vụ

| Thành phần | Trách nhiệm | Ví dụ |
|---|---|---|
| Has | ID theo thứ tự và quan hệ thuộc một truy vấn | Danh sách bạn bè, bài đã lưu, tin nhắn trong hội thoại |
| Object | Dữ liệu thực tế theo loại và ID | Hồ sơ người dùng, nội dung bài viết, tin nhắn |
| State | Trạng thái tạm có phạm vi và thời hạn | Đang nhập, đang gọi, tiến độ tải lên |
| Sync | Phiên bản, cursor và kết quả thay đổi | Phiên bản bài viết, thứ tự sự kiện, kết quả mutation |

Một người có thể xuất hiện trong danh bạ, tin nhắn và bài viết. Mỗi màn hình giữ ID và đọc hồ sơ phù hợp từ store. Đổi tên chỉ cập nhật một đối tượng trong cùng phạm vi quyền. Việc bỏ một người khỏi danh sách không có nghĩa là xóa hồ sơ người đó.

Phân biệt dữ liệu công khai, dữ liệu theo người xem và dữ liệu quan hệ. Biệt danh, trạng thái kết bạn, quyền xem và số bạn chung có thể khác theo người xem. Không ghi chúng vào đối tượng `user` toàn cục. Với `friendConnections` hiện tại, `id` lấy từ `users.id` của người còn lại trong quan hệ. Khóa này chỉ có nghĩa trong phạm vi tài khoản đang xem.

### Vòng đời cần giữ

1. **Đọc lần đầu**. Backend kiểm tra quyền, trả danh sách ID và dữ liệu được phép xem. Client áp dụng toàn bộ hoặc từ chối toàn bộ.
2. **Đọc lại**. Khi có hợp đồng phiên bản, client gửi cursor hoặc phiên bản đã biết. Backend trả thay đổi hoặc xác nhận snapshot còn hiệu lực. Snapshot đầy đủ vẫn cần khi cache không còn hợp lệ.
3. **Thay đổi quan hệ**. Cập nhật danh sách tương ứng. Chỉ xóa đối tượng khi có xác nhận xóa hoặc thu hồi quyền phù hợp.
4. **Ghi**. Dùng ID mutation cho thao tác có thể gửi lại. Kiểm tra phiên bản khi có xung đột. Khi mất kết nối sau khi gửi, giữ trạng thái chưa xác nhận và đối soát trước khi thử lại.
5. **Kết nối lại**. Dùng cursor theo phạm vi luồng. Nếu thiếu sự kiện hoặc cursor hết hạn, tải lại phạm vi bị ảnh hưởng.
6. **Đổi tài khoản**. Hủy yêu cầu đang chờ, hủy store cũ và xóa cache nhạy cảm. Không áp dụng phản hồi của phiên trước.

## 4. Những gì PR đã triển khai

### Backend

`backend/internal/httpx/entities.go` tạo `has` và `object` từ danh sách đã được lọc theo người xem. Hàm từ chối ID trùng, ID không dương và ID vượt giới hạn số nguyên an toàn của JavaScript. Phản hồi mới có `Cache-Control: private, no-store`.

`backend/cmd/chat/friends.go` dùng lại truy vấn, xử lý presence và tính số bạn chung. Route mới được đăng ký tại Chat và Gateway. Route `/api/friends` và `/api/friends/requests` giữ dạng mảng. Backend không cấp phiên bản cho snapshot, không trả delta, không phân trang và không nhận danh sách phiên bản đã biết.

Mỗi lần gọi route mới vẫn đọc toàn bộ danh sách, xử lý presence và số bạn chung cho toàn bộ tập kết quả. Presence được gom theo lô 128 phần tử. Thay đổi này không giảm số lần truy vấn khi client tải lại cùng danh sách. Cần đo chi phí SQL, Redis và kích thước phản hồi với danh bạ lớn.

### Web và PWA

`frontend/src/features/contacts/api/contacts.ts` gọi route mới trước. Nếu nhận `404` và yêu cầu chưa bị hủy, adapter gọi route cũ. Lỗi khác được trả về để luồng hiện tại xử lý. Adapter dùng `readSnapshot` để chuyển dữ liệu về mảng theo thứ tự ID. `cache: 'no-store'` vẫn được giữ.

Đường đi này chưa đưa snapshot vào `EntityStore`. Các màn hình vẫn nhận mảng và có thể giữ bản sao riêng. PWA dùng cùng mã Web. Store trong SDK là bộ nhớ của phiên chạy, chưa có cơ chế lưu entity xuống IndexedDB hoặc đồng bộ với service worker.

### Flutter

`mobile/lib/data/chatnet_repositories.dart` gọi route mới cho danh sách bạn bè, dùng route cũ cho chế độ demo hoặc khi route mới trả `404`. Adapter kiểm tra `api.generation` trước khi trả kết quả. Danh sách được chuyển thành `FriendConnection` như trước.

Adapter không đưa dữ liệu vào `EntityStore`. Phạm vi hiện tại chưa bao gồm lời mời kết bạn trên Flutter, lưu SQLite, đồng bộ nền hoặc áp dụng sự kiện realtime qua store.

### SDK

Hai SDK hỗ trợ `has`, `object`, `changes`, `removed`. Chúng kiểm tra ID, phiên bản và danh sách trùng. Store chuẩn bị bản sao trước khi cập nhật, kiểm tra tham chiếu rồi mới công bố trạng thái mới. Xóa thành viên khỏi danh sách không xóa đối tượng. Tombstone ngăn phiên bản cũ làm đối tượng xuất hiện lại.

`EntityClient` gọi adapter do tính năng cung cấp rồi đưa kết quả vào store. Client không tự xác thực, cache HTTP, gộp yêu cầu đồng thời, tải bù ID, quản lý cursor hay đảm bảo idempotency. `sync()` gọi adapter với cursor. Nó chưa tự xử lý khoảng trống sự kiện.

## 5. Khoảng trống cần xử lý

### Ưu tiên cao — chốt hợp đồng và vòng đời

**Hai tài liệu mô tả hai envelope khác nhau.** BA dùng `schema`, `objects`, `state`, `sync`, ID dạng chuỗi có tiền tố loại và `has` chứa `ids`, `mode`, `revision`. Quy chuẩn và SDK dùng `object`, `changes`, `removed`, `meta`, ID số và mảng ID trong `has`. SDK không đọc `schema`, `state` hoặc `sync`. Route Contacts chỉ trả `has` và `object` không có phiên bản. Cần chọn một dạng chuẩn, ghi rõ phiên bản schema và phân biệt snapshot chưa có phiên bản với dữ liệu live. Không gửi ví dụ BA trực tiếp vào SDK hiện tại.

**Phiên bản đối tượng chưa giải quyết thứ tự danh sách.** SDK bỏ qua phiên bản đối tượng cũ, nhưng một `has` đến muộn vẫn có thể thay thế danh sách mới. `meta` và sequence chưa được SDK áp dụng. Cần quy định revision cho từng danh sách hoặc cơ chế thế hệ yêu cầu. Kiểm tra hai lần refresh chồng nhau và sự kiện đến sai thứ tự.

**Thu hồi quyền cần quy tắc riêng.** Tombstone hiện chỉ áp dụng khi version lớn hơn version đang lưu. Một đối tượng có version cao hơn tombstone có thể được thêm lại. Cần phân biệt xóa, thu hồi quyền và cấp lại quyền. Không dựa vào version nội dung để suy ra quyền xem. Khi mất quyền, xóa các projection và cache liên quan, kể cả dữ liệu lưu trên đĩa.

**Phạm vi phiên chưa được cưỡng chế từ nơi khởi tạo.** SDK có `dispose()` và từ chối áp dụng vào store đã đóng. SDK không tự tạo store theo tài khoản, tenant hoặc quyền. Cần xác định nơi sở hữu store, hủy tác vụ đang chờ và kiểm tra đổi tài khoản khi phản hồi cũ đến muộn. Không dùng cache của người xem A cho người xem B.

### Ưu tiên cao — triển khai đúng mục tiêu tải

**Snapshot chưa giảm tải.** `EntityList` gửi lại toàn bộ đối tượng mỗi lần đọc. `readSnapshot` chuyển dữ liệu về mảng, không lưu vào store. Với một danh sách duy nhất, envelope còn thêm mảng ID và khóa JSON. Hiệu quả giảm tải cần đến cache và delta thực sự, không chỉ đổi hình dạng JSON.

**Chưa có giới hạn trang ở route mới.** Truy vấn bạn bè lấy toàn bộ kết quả. Chi phí đọc, presence, số bạn chung, bộ nhớ và phản hồi tăng theo kích thước danh sách. Cần thiết kế giới hạn, cursor và thứ tự ổn định. Đo chi phí truy vấn với dữ liệu lớn trước khi chọn kích thước trang. Không thay đổi ngầm hành vi route cũ.

**Cập nhật store có chi phí theo toàn bộ dữ liệu đang giữ.** Hai SDK sao chép map và duyệt các danh sách đã tải mỗi lần áp dụng. Mỗi lần cập nhật thông báo cho toàn bộ listener. Với lịch sử chat lớn, một thay đổi nhỏ vẫn có thể gây nhiều công việc. Cần giới hạn tập dữ liệu trong bộ nhớ, đo thời gian áp dụng và số lần dựng lại giao diện. Chỉ tối ưu cấu trúc khi số đo chứng minh cần thiết.

### Ưu tiên tiếp theo — tính nhất quán và offline

- Quy định rõ cursor theo truy vấn, bộ lọc, sắp xếp và người xem. Khi refresh, bỏ kết quả trang cũ đến muộn. Không tự đoán vị trí bài trong feed xếp hạng.
- Tách `State` có TTL khỏi dữ liệu bền vững. Presence và số bạn chung không nhất thiết đổi cùng version với quan hệ. Không đưa toàn bộ projection hiện tại vào store có version giả.
- Định nghĩa hành vi `PATCH` trước khi áp dụng. SDK thay thế toàn bộ object, nên gửi bản vá một phần có thể làm mất trường. Phân biệt trường vắng mặt với `null`.
- Xác định giới hạn RAM và bộ nhớ bền vững, TTL, chính sách xóa và vòng đời tombstone. Đánh giá IndexedDB cho Web/PWA và SQLite cho Flutter theo nhu cầu thực tế. Không lưu token, nội dung riêng tư hoặc dữ liệu thu hồi trong cache công khai.
- Làm rõ cách hủy yêu cầu, gộp yêu cầu trùng, retry có giới hạn và xử lý `429`, `503`, timeout. Không tự gửi lại mutation khi chưa biết kết quả.
- `Object.freeze` và `Map.unmodifiable` chỉ bảo vệ lớp ngoài. Dữ liệu lồng nhau cần quy ước bất biến hoặc bản sao phù hợp. Listener ném lỗi sau commit có thể ngắt thông báo cho listener sau. Cần test hành vi này.

### Ví dụ về thứ tự đồng bộ

Giả sử hai lần tải danh bạ cùng bộ lọc. Lần A bắt đầu trước, lần B bắt đầu sau. B trả danh sách `[2, 3]` trước. A trả `[1, 2]` sau. SDK có thể chấp nhận cả hai `has` vì danh sách không có revision. Kết quả cuối có thể sai dù phiên bản từng đối tượng vẫn đúng.

Adapter cần gắn thế hệ cho lần tải và bỏ A khi B đã thay thế A. Với sự kiện realtime, server cần cung cấp thứ tự theo luồng và cách phục hồi khi thiếu sự kiện. Phiên bản đối tượng không thay thế thứ tự của danh sách. Chỉ lưu cursor sau khi áp dụng thành công toàn bộ batch.

Khi một người bị thu hồi quyền xem, client cần xóa projection của người đó khỏi mọi danh sách và cache thuộc phạm vi quyền. Sự kiện nội dung đến muộn không được cấp lại quyền. Việc cấp lại quyền cần xác nhận mới từ server.

### Ranh giới PWA

`frontend/public/sw.js` hiện chỉ lưu tệp ứng dụng công khai có phiên bản. API và nội dung riêng tư đi qua mạng. Đưa entity vào IndexedDB là thay đổi riêng cần thiết kế về quyền, thời hạn và xóa dữ liệu. Không mở cache API chung trong service worker để thay thế store theo phiên.

## 6. Chi phí dữ liệu và cách đo

Với `N` đối tượng duy nhất, `M` vị trí tham chiếu và kích thước trung bình `B`, bản sao đầy đủ có thể tốn khoảng `M × B`. Dạng chuẩn hóa có thể tốn khoảng `N × B` cộng chi phí ID và khóa. Lợi ích phụ thuộc mức trùng lặp, kích thước object, nén và số lần tải. Nếu mỗi route vẫn gửi đủ object, server chưa giảm công việc khi cache phía client đã có dữ liệu.

Ví dụ tổng hợp bằng `JSON.stringify` và `gzipSync` trên Node.js, không phải số đo lưu lượng thực tế. Với 100 bản ghi bạn bè mẫu, mảng legacy có 12.677 byte JSON và 919 byte gzip. Snapshot có 13.532 byte JSON và 1.379 byte gzip. Trường mẫu gồm `id`, `username`, `displayName`, `online`, `status`, `updatedAt`. Kết quả cho thấy chỉ đổi envelope có thể tăng dữ liệu truyền.

Trong ví dụ khác, ba danh sách có tổng 300 vị trí và 200 đối tượng duy nhất. Mỗi đối tượng có tên, ảnh, tiểu sử và thành phố. JSON lặp có 55.301 byte, dạng chuẩn hóa có 39.204 byte. Gzip trên cùng một tài liệu lần lượt là 3.122 và 3.947 byte. Đây là phép so sánh một tài liệu tổng hợp. Các HTTP response riêng có thể nén khác. Không dùng số này làm dự báo cho ChatNet.

Đo trên cùng bộ dữ liệu và cùng điều kiện mạng trước và sau thay đổi.

| Chỉ số | Cách đo |
|---|---|
| Số request và byte truyền | Tách lần đầu, tải lại không đổi, đổi một đối tượng và kết nối lại. Ghi byte nén thực tế. |
| Tải backend | Ghi p50/p95 thời gian phản hồi, số truy vấn SQL/Redis, CPU, RAM và lỗi theo kích thước danh sách. |
| Hiệu năng client | Ghi thời gian áp dụng batch, RAM, số lần render và khung hình chậm trên Web và thiết bị Flutter. |
| Cache và đồng bộ | Ghi tỷ lệ cache hit, số object phải tải bù, số lần resync, số xung đột và phản hồi cũ bị bỏ. |
| Tính đúng | So sánh nội dung, thứ tự, quyền và trạng thái cuối giữa legacy và route mới. |

Chọn ngân sách p95, RAM và lưu lượng theo kết quả đo cùng nhóm vận hành. Chưa có số liệu tải thực trong PR để đặt mục tiêu định lượng đáng tin cậy.

## 7. Lộ trình đề xuất

1. **Chốt hợp đồng**. Thống nhất tên trường, kiểu ID, version, loại projection, quyền, cursor và quy tắc tombstone. Cung cấp cùng fixture cho Go, TypeScript và Dart. Ghi rõ snapshot chưa có version không vào live store.
2. **Kiểm chứng Contacts**. Giữ route cũ. Kiểm tra người xem khác nhau, chặn kết nối, quyền thay đổi, thứ tự, danh sách rỗng và fallback khi backend cũ. Bổ sung phép đo trước/sau. Xác định cơ chế bật/tắt route theo môi trường.
3. **Thử store theo phiên**. Chọn một luồng có nhu cầu chia sẻ dữ liệu thực. Nối store vào các màn liên quan, kiểm tra đổi tài khoản và yêu cầu đến muộn. Chỉ bổ sung delta khi backend có version đáng tin cậy.
4. **Mở rộng Chat và Feed**. Dùng cursor ổn định cho lịch sử và feed. Kiểm tra tin đến trong lúc tải trang, sửa/xóa, thu hồi quyền và thứ tự sự kiện. Dùng lại cơ chế mutation hiện có.
5. **Mở rộng offline có kiểm soát**. Xác định dữ liệu được phép lưu, thời hạn và giới hạn dung lượng. Kiểm tra mất mạng, khởi động lại, đăng xuất và đối soát mutation chưa xác nhận.
6. **Thu hồi đường cũ khi đủ bằng chứng**. Chỉ bỏ cache hoặc API cũ sau khi xác nhận các client đã chuyển, có kế hoạch rollback và đáp ứng thời gian hỗ trợ phiên bản cũ.

## 8. Kiểm thử và trạng thái

| Hạng mục | Trạng thái | Bằng chứng |
|---|---|---|
| Go trên đầu PR | PASS có bỏ qua test | Chạy `go test ./internal/httpx ./cmd/chat ./cmd/gateway` trong `backend/` của commit `1cc9da1d`. Có 209 test hoặc subtest PASS, 64 SKIP. Một số test tích hợp cần PostgreSQL và Redis riêng. |
| Test SDK và adapter trong PR | Có test trong mã | Đã đọc test TypeScript và Dart. Chưa chạy lại trong lần phân tích này. |
| CI PR | FAIL | `gh pr checks 633` báo bốn check thất bại. Không lấy được log job, chưa xác định nguyên nhân. |
| Gộp thử với `sub-main` | PASS bước hợp nhất cây | `git merge-tree --write-tree --messages origin/sub-main 1cc9da1d...` không báo xung đột. Chưa chạy test trên cây hợp nhất. |
| Đo tải, trình duyệt, hai thiết bị | NOT RUN | Chưa có số đo tải hoặc bằng chứng đồng bộ trên nhiều thiết bị. |

Trước khi mở rộng, cần test chung cho ba nền tảng về payload sai, ID trùng, đối tượng thiếu, version cũ, tombstone, thay đổi quyền, danh sách đến sai thứ tự và đổi tài khoản. Với mutation, kiểm tra thành công, từ chối, xung đột và mất phản hồi sau khi server đã ghi. Kiểm tra route legacy và rollback trên cả Web lẫn Flutter.

## 9. Quyết định cần chốt

- Chọn envelope và kiểu ID chính thức. Cách chuyển từ ID số sang chuỗi phải có phiên bản riêng nếu cần.
- Chọn ranh giới version cho dữ liệu hồ sơ, quan hệ và projection theo người xem. Chốt cách biểu diễn thu hồi quyền và cấp lại quyền.
- Chọn luồng thí điểm, ngân sách hiệu năng và tiêu chí dừng rollout. Contacts phù hợp để kiểm tra tương thích; Chat và Feed cần kiểm tra thứ tự phức tạp hơn.
- Xác định nơi sở hữu store theo phiên trên Web/PWA và Flutter. Ghi rõ phạm vi cache bền vững, chính sách xóa và trách nhiệm của từng adapter.
