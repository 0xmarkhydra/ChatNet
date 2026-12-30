# Đề xuất nâng cấp kiến trúc và bộ tài liệu thống nhất ChatNet

Trạng thái: Draft, chưa duyệt. Mốc source: `sub-main` tại `5e23db61`. Nhánh chuẩn dữ liệu: `origin/docs/api-data-standard` tại `1cc9da1d` (PR #633, OPEN).

Tài liệu này đọc cùng [báo cáo phân tích kiến trúc dữ liệu chuẩn hóa](ENTITY_DATA_ARCHITECTURE_REVIEW.md). Báo cáo đó đánh giá PR #633. Tài liệu này đánh giá kiến trúc toàn dự án, đề xuất nâng cấp và xác định bộ tài liệu bắt buộc khi phát triển phần mềm.

## 1. Kết luận

1. Hướng Has + Object + State + Sync đúng với mục tiêu scale, giảm tải và giảm trùng lặp. Hiện trạng mới đạt bước đầu: route snapshot cho danh bạ. Phần lớn lợi ích (cache, delta, resume realtime) chưa có hạ tầng backend để thực hiện.
2. Điểm nghẽn thật không nằm ở hình dạng JSON. Hệ thống thiếu ba nền móng: phiên bản bản ghi, thứ tự sự kiện realtime có thể resume, phân trang cursor thống nhất. Cần xây ba nền móng này trước khi chuyển màn hình sang store chung.
3. Dự án đã có bộ tài liệu theo khung ISO (`docs/00`–`09`). Không cần dựng bộ mới. Cần đưa chuẩn dữ liệu vào bộ này, sửa mâu thuẫn, cập nhật baseline và thêm các tài liệu còn thiếu theo danh mục ở mục 5.

## 2. Hiện trạng kiến trúc (đối chiếu source)

### 2.1 Backend

| Chủ đề | Hiện trạng | Bằng chứng |
|---|---|---|
| Quy mô API | Khoảng 575 khai báo route `mux.Handle` trên 5 dịch vụ: Chat 273, Feed 202, Auth 62, Call 34, Translate 3. | `backend/cmd/*` |
| Phiên bản bản ghi | Chỉ `travel_trip_stages`, `travel_expenses`, `travel_trip_budgets`, `trusted_contacts` có cột `version` (`migrations/033`, `066`, `071`; bản đầu của tài liệu này ghi thiếu, đã sửa). `messages` có `edited_at`, `friend_connections` có `updated_at`. `users`, `posts`, `conversations` không có cột phiên bản dùng được cho delta. | `backend/internal/database/migrations/033_travel_journal.sql:11`, `schema.sql` |
| Phân trang | Mỗi endpoint một kiểu: `offset`, `before`, `after`, `cursor`. Đã có cursor ở Feed xếp hạng, Comments và Notification center, nhưng mỗi nơi một định dạng. | `backend/cmd/feed/posts.go:256`, `:349`; `backend/cmd/feed/comment_pages.go:28`; `notification_center.go` |
| Danh sách không giới hạn | `GET /api/conversations` mặc định `limit = 2147483647` để giữ tương thích, kèm `offset`. `GET /api/friends` đọc toàn bộ danh sách. Stories cố định `LIMIT 100`. | `backend/cmd/chat/conversations.go:234`, `backend/cmd/chat/friends.go:115`, `backend/cmd/feed/stories.go:45` |
| Dữ liệu lồng trùng lặp | Mỗi tin nhắn trả kèm `username`, `display_name` của người gửi. Đây đúng là kiểu trùng lặp mà mô hình Object muốn bỏ. | `backend/cmd/chat/messages.go:221`, `:310` |
| Cache HTTP | Chỉ travel offline dùng `ETag`/`If-None-Match`. Gateway đã cho phép header này. Các route khác không trả `304`. | `backend/cmd/feed/travel_offline.go:265` |
| Idempotency | Feed có `Idempotency-Key` cho post, comment, story. Tin nhắn dùng `client_id`. Chat, Contacts, Profile chưa có chuẩn chung. | `backend/cmd/feed/idempotency.go`, `messages.go:221` |
| Realtime | SSE qua Redis Pub/Sub theo kênh người dùng. Frame `update` không có trường `id:` và không có sequence. Server không đọc `Last-Event-ID`. Mất kết nối thì client phải tải lại. Một số frame chỉ báo `{type, conversationId}`, buộc client gọi lại API. | `backend/cmd/chat/realtime.go:53`, `:102`, `:161` |
| Trộn object và quan hệ | Danh sách bạn ghép hồ sơ `users` với quan hệ `friend_connections`, nhưng `updatedAt` lấy từ quan hệ. Người dùng đổi tên không làm đổi phiên bản quan hệ. Cần tách User Object khỏi Friend Relationship. | `backend/cmd/chat/friend_store.go:56–63` |
| Nguồn thông báo | Backend có `/api/feed/notifications`. Web vẫn tự tổng hợp từ requests, conversations, mentions. Chưa có nguồn chuẩn. | `backend/cmd/feed/main.go:110`, `frontend/src/features/notifications/NotificationsPage.tsx:58` |
| Ranh giới dữ liệu | Nhiều dịch vụ đọc/ghi trực tiếp bảng của nhau. Đã có kế hoạch giai đoạn 3. | `docs/02-architecture/SERVICE_DATA_OWNERSHIP.md` |

### 2.2 Web và PWA

- Không có thư viện state chung. Mỗi tính năng tự giữ mảng dữ liệu và kiểu riêng (`FriendConnection`, `Conversation`, profile types). Cùng một người dùng có nhiều bản sao trên nhiều màn hình.
- Mỗi tab mở hai kết nối SSE tới cùng `/api/events`: `frontend/src/app/hooks/useAppRealtime.ts:163` và `frontend/src/features/calls/components/CallManager.tsx:100`. Kết nối thứ hai nhân đôi tải Redis subscribe và kết nối giữ mở trên server.
- Token nằm trong query string của EventSource. Cần đánh giá rủi ro lộ qua log proxy (thuộc phạm vi Security).
- Client tự chống phát lại bằng cửa sổ ID và poll danh bạ mỗi 60 giây khi nghi thiếu sự kiện (`useAppRealtime.ts:151–175`). Đây là biểu hiện trực tiếp của việc server thiếu sequence.
- Đã có outbox và mutation runtime cho chat (`features/chat/lib/chatOutbox.ts`, `useChatMutationRuntime.ts`). Cần tái sử dụng khi áp dụng Sync, không viết mới.
- `localStorage` được dùng rải rác cho cài đặt, nháp, sticker. Chưa có IndexedDB cho entity. Service worker chỉ cache tài nguyên tĩnh.

### 2.3 Flutter

- Riverpod + Dio. Không có lưu trữ bền vững (không sqflite/drift/hive).
- Repository chuyển JSON thành model riêng. `ContactsRepository` gọi route entity mới nhưng không đưa vào `EntityStore`.
- Nhiều màn hình vẫn nằm ở gốc `mobile/lib/`. Cấu trúc đích đã quy định trong `FLUTTER_STRUCTURE.md`.

## 3. Đánh giá bộ chuẩn Has + Object

### 3.1 Điểm mạnh

- Tách rõ bốn lớp. Server giữ quyền quyết định. Store theo phiên. Áp dụng nguyên khối. Tombstone chặn dữ liệu cũ.
- Chủ trương bổ sung route mới, giữ route cũ, có fallback. Hướng này đúng với yêu cầu tương thích client cũ.
- SDK Web và Dart có test và cùng ngữ nghĩa.

### 3.2 Mâu thuẫn cần sửa trước khi áp dụng rộng

| # | Mâu thuẫn | Nơi | Đề xuất |
|---|---|---|---|
| M1 | Hai envelope khác nhau. BA dùng `schema/objects/state/sync`, ID chuỗi `user:2`. DATA_STANDARDS và SDK dùng `object/changes/removed/meta`, ID số. | `ENTITY_DATA_BA.md`, `DATA_STANDARDS.md` | Chọn một envelope duy nhất (đề xuất: dạng SDK đang chạy, bổ sung `schema`, `state`, `sync.sequence`). Đưa vào ADR. |
| M2 | DATA_STANDARDS ghi cách đàm phán `Accept: ...; profile=entities-v1` trên `GET /api/friends`. Code ở commit `1cc9da1d` dùng route mới `/api/v1/entities/friends`. Tài liệu chưa cập nhật theo commit cuối. | `DATA_STANDARDS.md` mục Rollout, `backend/cmd/chat/main.go:113` | Sửa tài liệu theo route thực tế, hoặc chọn lại cơ chế và ghi lý do. |
| M3 | BA nói "REST và WebSocket dùng chung applier". Hệ thống dùng SSE (ADR-0002). | `ENTITY_DATA_BA.md` | Ghi SSE là transport hiện hành. WebSocket chỉ là phương án tương lai cần ADR riêng. |
| M4 | `has` không có revision. Hai lần tải chồng nhau có thể ghi đè danh sách mới bằng danh sách cũ. | SDK | Thêm `revision` cho list hoặc generation phía adapter. Xem ví dụ ở báo cáo PR. |
| M5 | `State` và `Sync` được mô tả nhưng SDK chưa đọc. | SDK | Đánh dấu "chưa hỗ trợ" trong chuẩn cho tới khi có code và test. |

### 3.3 Hạn chế về giảm tải

Đổi envelope không giảm tải. Báo cáo PR đã đo mẫu: 100 bạn bè, snapshot gzip 1.379 byte so với mảng cũ 919 byte. Giảm tải chỉ đến từ ba cơ chế: (a) không gửi lại object client đã có (version/ETag), (b) chỉ gửi thay đổi (delta theo cursor), (c) realtime mang dữ liệu đủ để không phải gọi lại API. Cả ba cần thay đổi backend ở mục 4.

## 4. Đề xuất nâng cấp kiến trúc

Thứ tự theo phụ thuộc. Mỗi bước bổ sung, không đổi hành vi route cũ.

### Giai đoạn A — Nền móng

A1 là điều kiện của mọi bước. Thí điểm Contacts chạy song song với A2–A6, nhưng giữ `readSnapshot`: cache snapshot riêng theo phiên và truy vấn, thay toàn bộ khi generation hợp lệ. Chưa đưa snapshot vào live store và chưa sửa SDK (`DATA_STANDARDS.md` dòng 28, 34–35). Live store, delta, `304` và replay chỉ bật khi A2/A3 đủ tin cậy. Chat và Feed (giai đoạn C) cần A2–A5.

| ID | Hạng mục | Nội dung | Rủi ro chính |
|---|---|---|---|
| A1 | ADR chuẩn dữ liệu | ADR-0007 "Normalized entity contract": lấy envelope SDK (`has`, `object`, `changes`, `removed`, `meta`) làm nền, bổ sung schema version, list revision, quy tắc thu hồi quyền và phạm vi người xem. State và Sync tùy chọn, không bắt buộc trong mọi response. Chốt envelope duy nhất, kiểu ID, quy tắc version, tombstone, thu hồi quyền, transport SSE. Hợp nhất BA và DATA_STANDARDS thành một nguồn. | Thiếu quyết định của owner |
| A2 | Cột phiên bản | Tách ba khái niệm: `version` của object, `revision` của danh sách/quan hệ, `syncCursor` của luồng sự kiện. Giữ `updated_at` cho nghiệp vụ, không dùng làm cursor đồng bộ vì transaction có thể commit ngược thứ tự thời gian. Thêm `version BIGINT` cho `users`, `posts`, `comments`, `conversations`, `messages`, `friend_connections`. Tăng trong cùng transaction với thay đổi. | Migration bảng lớn; cần backfill không khóa bảng |
| A3 | Sequence realtime | Redis Streams theo kênh người dùng, có trần độ dài. SSE gửi `id: <stream id>`. Server nhận `Last-Event-ID` và phát lại. Ngoài cửa sổ thì trả frame `resync`, client tải lại đúng phạm vi bị ảnh hưởng. Hiện có khoảng trống giữa commit và publish (`backend/cmd/chat/message_send.go:383`, `:403`). Phân loại theo hậu quả khi mất sự kiện. Bắt buộc dùng transactional outbox: gửi, sửa, thu hồi tin nhắn; thay đổi thành viên nhóm; quan hệ bạn bè; chặn và thu hồi quyền. Mỗi thay đổi nghiệp vụ ghi một outbox event, không ghi theo từng người nhận. Cho phép resync, kèm đối soát khi reconnect hoặc refresh: Feed, Stories, lượt thích, thông báo, hồ sơ thông thường. Không replay: typing, presence, tiến độ upload (dùng TTL). | Bộ nhớ Redis; độ phức tạp của outbox |
| A4 | Một kết nối SSE mỗi tab | Gộp `CallManager` vào luồng realtime chung qua bộ phát sự kiện nội bộ. Một kết nối cho nhiều tab cần cơ chế phối hợp riêng, để sau. | Hồi quy luồng gọi; cần test call |
| A5 | Chuẩn phân trang | Cursor mờ (keyset trên `(sort_key, id)`), `limit` có trần, `nextCursor`/`hasMore`. Áp cho route mới. Route cũ giữ nguyên. | Index phải khớp keyset |
| A6 | Chuẩn lỗi và idempotency | Envelope lỗi `{error:{code,message,requestId}}`. `Idempotency-Key` cho mọi thao tác ghi có thể gửi lại. Tái sử dụng `backend/cmd/feed/idempotency.go`. | Thay đổi mã lỗi ảnh hưởng client cũ; chỉ áp cho route mới |

### Giai đoạn B — Thí điểm có đo

| ID | Hạng mục | Nội dung |
|---|---|---|
| B1 | Contacts end-to-end | Route entity có version, `ETag`/`304`, store theo phiên trên Web và Flutter, sự kiện realtime cập nhật store. Đo trước/sau theo bảng ở báo cáo PR mục 6. |
| B2 | Batch lấy object | `POST /api/v1/entities/users/batch` có giới hạn số ID, lọc quyền từng ID. Dùng khi tin nhắn/bài viết chỉ còn `authorId`. |
| B3 | Chủ sở hữu store | Web: một provider ở cấp `app/` tạo store theo phiên, hủy khi logout (`createAppLogout.ts`). Flutter: provider Riverpod gắn với `api.generation`. |

### Giai đoạn C — Mở rộng

| ID | Hạng mục | Nội dung |
|---|---|---|
| C1 | Chat | Tin nhắn chỉ mang `userId`. Lịch sử phân trang theo `id`. Realtime mang object tin nhắn có version. Nối vào outbox hiện có. |
| C2 | Feed | Ranked Feed: `replace` trang đầu, `append` các trang sau trong cùng generation. Cursor giữ mốc `at` từ trang đầu, hết hạn sau 7 ngày (`backend/cmd/feed/ranking.go:31–51`), phân trang theo `(priority, id)` (`posts.go:108`, `:312`, `:349`). Rủi ro: quan hệ bạn bè đổi giữa hai lần tải làm đổi `priority` (`posts.go:63–70`). Loại trùng theo ID, chỉ nhận trang đúng cursor đang chờ. Quan hệ hoặc quyền đổi thì hủy generation và tải lại từ đầu, vì loại trùng không bù được bài bị sót. ADR ghi rõ: cursor cố định thời điểm không có nghĩa là snapshot cố định toàn bộ dữ liệu. Bài viết và tác giả lấy qua Object. |
| C3 | Offline có kiểm soát | IndexedDB (Web/PWA) và SQLite (Flutter) cho tập dữ liệu được phép. Có TTL, trần dung lượng, xóa khi logout hoặc mất quyền. Cần duyệt Security. |
| C4 | Ranh giới dịch vụ | Thực hiện giai đoạn 3 của `SERVICE_DATA_OWNERSHIP.md` trước khi tách dịch vụ ra triển khai riêng. |

### Không đề xuất lúc này

- Chuyển sang WebSocket, GraphQL hoặc thư viện state mới. Chưa có số đo chứng minh cần.
- Đổi ID số sang chuỗi. Chi phí migration lớn, chưa có nhu cầu.
- Cache API chung trong service worker. Trái nguyên tắc store theo phiên.

## 5. Bộ tài liệu thống nhất

Giữ khung `docs/00`–`09`. Mỗi tài liệu có front matter (`document_id`, `version`, `status`, `owner`, `baseline_commit`), có hàng trong sổ duyệt và một nguồn sự thật duy nhất.

### 5.1 Danh mục tài liệu và hành động

| Nhóm | Tài liệu | Chuẩn tham chiếu | Hiện trạng | Hành động |
|---|---|---|---|---|
| 00 Quản trị | DOCUMENT_CONTROL, APPROVAL_REGISTER, STANDARDS_REGISTER, TERMS_GLOSSARY | ISO/IEC/IEEE 15289 | Có, Draft. Chưa ai duyệt. | Thêm thuật ngữ Has/Object/State/Sync, version, sequence, tombstone. Cập nhật baseline. |
| 01 Sản phẩm | PRODUCT_OVERVIEW, SRS, USE_CASES, FEATURE_STATUS_REGISTER | ISO/IEC/IEEE 29148 | Có. SRS chưa có NFR định lượng (TBD-01). Flutter ngoài phạm vi. | Thêm nhóm NFR-SCALE, NFR-PERF, NFR-NET (băng thông) sau khi đo. Đưa Flutter RC vào phạm vi. |
| 01 Sản phẩm | **BA nghiệp vụ theo miền** (mới) | BABOK (tham khảo) | Chỉ có BA chung cho entity. | Mỗi miền (Contacts, Chat, Feed, Story, Notification, Travel) một mục: actor, quy tắc, vòng đời dữ liệu, quyền xem. |
| 02 Kiến trúc | SYSTEM_ARCHITECTURE, DATA_ARCHITECTURE, SERVICE_DATA_OWNERSHIP, DEPLOYMENT | ISO/IEC/IEEE 42010 | Có. Baseline lệch: 39 tài liệu ở `16071abb`, 27 ở `40c1f1b`; source đã ở `5e23db61`. | DATA_ARCHITECTURE thêm mục "Mô hình dữ liệu client" (Has/Object/State/Sync), quy tắc version và sequence. |
| 03 Giao diện | CONTRACT_GOVERNANCE, API_CATALOG, ERROR_CATALOG, REALTIME_EVENT_CATALOG, openapi.json, realtime.asyncapi.json | OpenAPI 3.x, AsyncAPI, RFC 9110 | OpenAPI đặc tả chi tiết 3 thao tác. Số thao tác còn lại mâu thuẫn giữa các tài liệu: `docs/README.md` và API_CATALOG ghi 177, CONTRACT_GOVERNANCE ghi 216. | Chuyển DATA_STANDARDS vào đây thành **DATA_CONTRACT_STANDARD.md**. Mọi route mới phải có OpenAPI đầy đủ trước khi merge. Bổ sung dần route cũ theo miền thí điểm. |
| 04 Backend | Theo miền (CHAT_AND_GROUPS, IDENTITY_AND_CONTACTS, SOCIAL_FEED…), DATABASE_SCHEMA, DATABASE_MIGRATIONS | — | Có. | Mỗi miền thêm bảng "entity, version, list, sự kiện, phân trang". |
| 05 Client | FRONTEND_ARCHITECTURE, WEB_PWA, MOBILE_FLUTTER | ISO/IEC/IEEE 42010 | Có. | Thêm mục "Entity store theo phiên": chủ sở hữu, vòng đời, giới hạn bộ nhớ, offline. |
| 06 Bảo mật | THREAT_MODEL, IDENTITY_PRIVACY_AND_BLOCKING… | OWASP ASVS | Có. | Thêm mối đe dọa: rò cache giữa tài khoản, dữ liệu thu hồi còn trong store, token trong query SSE. |
| 07 Chất lượng | TEST_STRATEGY, TRACEABILITY_MATRIX, ACCEPTANCE_CASES, CI_QUALITY_GATES | ISO/IEC/IEEE 29119 | Có. | Thêm bộ fixture chung Go/TS/Dart cho envelope. Thêm ca đo hiệu năng. |
| 08 Vận hành | RELEASE_MANAGEMENT, DEPLOYMENT_AND_OPERATIONS… | — | Có. | Thêm feature flag route entity, kế hoạch rollback, chỉ số giám sát (byte/response, p95, số resync). |
| 09 Quyết định | ADR-0001…0006 | ISO/IEC/IEEE 42010 | Có. | Thêm ADR-0007 chuẩn dữ liệu, ADR-0008 sequence/resume SSE, ADR-0009 chuẩn phân trang. |

### 5.2 Xử lý tài liệu đang nằm ngoài khung

| Tài liệu | Đích |
|---|---|
| `ENTITY_DATA_BA.md` (nhánh PR) | Gộp vào ADR-0007 phần quyết định, phần nghiệp vụ vào 01 BA theo miền. |
| `DATA_STANDARDS.md` (nhánh PR) | `03-interfaces/DATA_CONTRACT_STANDARD.md`, sau khi sửa M1–M5. |
| `ENTITY_DATA_ARCHITECTURE_REVIEW.md`, tài liệu này | Giữ trong `engineering/` làm hồ sơ đánh giá. Ghi vào `LEGACY_DOCUMENT_REGISTER.md`. |
| `FRONTEND_MUTATION_STAGE*` (7 tài liệu) | Tóm vào 05-clients mục "Mutation và offline". Bản gốc chuyển `archive/`. |

### 5.3 Tài liệu bắt buộc theo giai đoạn phát triển một tính năng

| Giai đoạn | Tài liệu phải có | Cổng kiểm |
|---|---|---|
| Ý tưởng | Mục trong FEATURE_STATUS_REGISTER. Đề xuất trong `proposals/` nếu đổi phạm vi. | Owner đồng ý phạm vi |
| Phân tích | Yêu cầu REQ/NFR trong SRS. BA miền: actor, quy tắc, vòng đời, quyền xem. Thiết kế UI trong `ChatNet-Mobile.figcraft` (mobile). | Mỗi yêu cầu có ID và tiêu chí nghiệm thu |
| Thiết kế | Phân loại dữ liệu Has/Object/State/Sync. Migration và index. OpenAPI cho route mới. AsyncAPI cho sự kiện mới. ADR nếu có quyết định kiến trúc. Cập nhật threat model nếu đổi ranh giới tin cậy. | Review hợp đồng trước khi code |
| Triển khai | Code theo FRONTEND_STANDARDS, FLUTTER_STRUCTURE, chuẩn dữ liệu. i18n đủ 5 ngôn ngữ. | Gate CSS, i18n, mobile policy, lint |
| Kiểm thử | Ca trong ACCEPTANCE_CASES, dòng trong TRACEABILITY_MATRIX. Fixture envelope chung. Số đo trước/sau nếu thay đổi nhằm hiệu năng. | PASS/FAIL/NOT RUN có bằng chứng |
| Phát hành | Ghi chú phát hành, flag, rollback, chỉ số giám sát. | Owner quyết định merge `main` và deploy |

## 6. Quyết định cần owner chốt

1. Envelope chính thức và kiểu ID (M1). Đề xuất: dạng SDK hiện có làm nền, ID số, thêm schema version và list revision. Chưa duyệt nguyên trạng.
2. Cơ chế phiên bản. Đề xuất: `version BIGINT` riêng; tách `version`, `revision`, `syncCursor`.
3. Resume realtime. Đề xuất: Redis Streams, kèm transactional outbox cho dữ liệu quan trọng. Owner chốt cửa sổ phát lại và phạm vi dùng outbox.
4. Ngân sách hiệu năng (p95, byte, RAM) sau khi đo Contacts. Không đặt số trước khi đo.
5. Phạm vi dữ liệu được lưu offline trên Web và Flutter.
6. Ai duyệt các tài liệu đang Draft. Hiện sổ duyệt trống.

## 7. Trạng thái

| Hạng mục | Trạng thái |
|---|---|
| Rà tài liệu `docs/00`–`09` và nhánh chuẩn | Đã đọc. Dẫn chứng ở mục 2–3. |
| Rà code backend, Web, Flutter | Đối chiếu tĩnh bằng grep và đọc file tại `5e23db61`. Không chạy test. |
| Phản biện chéo (Ufo) | Đã nhận. Đã đối chiếu lại `posts.go:256`, `comment_pages.go`, `friend_store.go:56–63`, `NotificationsPage.tsx:58`. Đã cập nhật mục 2, 4 và 6. Vòng 2: chốt Contacts giữ `readSnapshot`, phân loại outbox, quy tắc Ranked Feed. Đã đối chiếu `ranking.go:31–51` và `message_send.go:383,403`. |
| Đo tải, đo payload thực | NOT RUN |
| Sửa code, sửa tài liệu khác | Không thực hiện. Tài liệu này chỉ đề xuất. |
