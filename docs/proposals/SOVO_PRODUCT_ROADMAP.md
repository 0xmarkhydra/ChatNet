# Sovo — Định hướng sản phẩm và lộ trình phát triển

> Tài liệu định hướng dài hạn, bổ sung cho [kế hoạch kỹ thuật Phase 1](./SOVO_TOPIC_FEED_PHASE1.md).
> Cập nhật: 2026-12-15. Trạng thái: đề xuất để thống nhất ưu tiên; không phải cam kết lịch phát hành.
> Nhánh làm việc tại thời điểm lập tài liệu: `feat/sovo-topic-feed-v2`.

## 1. Tầm nhìn sản phẩm

Sovo là mạng xã hội lấy du lịch và khám phá làm trọng tâm, đồng thời phục vụ cả người dân địa phương và người dùng muốn chia sẻ cuộc sống thường ngày. Sovo kết nối con người thông qua địa điểm, trải nghiệm, sở thích và cộng đồng, thay vì chỉ thông qua danh sách bạn bè.

**Định vị:** Một nơi để khám phá điều thú vị quanh mình, tìm hiểu điểm đến, kết nối với những người có cùng sở thích và lưu giữ hành trình cá nhân.

**Không định vị Sovo chỉ là ứng dụng đặt tour, bản đồ, nhật ký du lịch hoặc ứng dụng nhắn tin.** Các tính năng đó là những thành phần bổ trợ cho trải nghiệm mạng xã hội chung.

### Nhóm người dùng

| Nhóm | Nhu cầu chính | Giá trị Sovo cung cấp |
| --- | --- | --- |
| Người đi du lịch | Tìm điểm đến, kinh nghiệm, người đồng hành | Feed theo sở thích, bản đồ trải nghiệm, hỏi đáp |
| Người dân địa phương | Khám phá quanh mình, chia sẻ cuộc sống và hiểu biết địa phương | Feed gần bạn, Topic địa phương, cộng đồng |
| Người sáng tạo | Chia sẻ ảnh/video, bài đánh giá, hành trình | Hồ sơ, phân phối nội dung, phản hồi và thống kê |
| Người dùng phổ thông | Kết nối, trò chuyện, giải trí, cập nhật bạn bè | Feed, Story, chat, nhóm, chủ đề đời sống |
| Cộng đồng và đơn vị địa phương | Tổ chức hoạt động, cung cấp thông tin hữu ích | Cộng đồng, sự kiện, hồ sơ tổ chức ở giai đoạn sau |

### Vòng lặp giá trị cốt lõi

Khám phá nội dung → tìm được địa điểm/chủ đề thú vị → lưu hoặc tương tác → trải nghiệm thực tế → đăng bài/check-in → giúp người khác khám phá → quay lại Sovo.

Mỗi tính năng mới phải đóng góp vào ít nhất một mắt xích của vòng lặp này, hoặc cải thiện độ tin cậy, khả năng tiếp cận và sự an toàn của sản phẩm.

## 2. Nguyên tắc thiết kế

- Du lịch là thế mạnh, không phải điều kiện bắt buộc để tham gia. Không ép người dùng đăng nội dung du lịch hay bật định vị.
- Nội dung và con người đi trước công cụ. Ưu tiên để người dùng tìm thấy bài viết hữu ích nhanh nhất.
- Giao diện đăng bài đơn giản; ảnh, video, Topic, vị trí là thành phần hỗ trợ chứ không làm gián đoạn thao tác đăng.
- Quyền riêng tư mặc định an toàn: không suy ra vị trí chính xác của người khác từ nội dung hoặc tín hiệu nền.
- Một hợp đồng API thống nhất cho Web/PWA và Flutter. Backend chịu trách nhiệm kiểm tra quyền truy cập.
- Không tạo thống kê, thành viên, lượt tương tác hay nội dung thịnh hành giả để lấp đầy giao diện.
- Ưu tiên phát triển theo lát cắt hoàn chỉnh (database → API → UI → test → quan sát vận hành) thay vì mở rộng hàng loạt tính năng chưa dùng được.
- Giữ tính năng cũ hoạt động trong thời gian chuyển đổi; tránh thay đổi dữ liệu phá hủy hoặc migration không có phương án phục hồi.

## 3. Nền tảng hiện có và khoảng trống

Đây là ảnh chụp phạm vi theo các công việc đã biết trên main và nhánh Phase 1, không phải kiểm kê toàn bộ repository hoặc xác nhận tất cả tính năng đã phát hành.

| Trụ cột | Nền tảng đã có | Hướng cải thiện |
| --- | --- | --- |
| Mạng xã hội | Bài viết, ảnh/video, bình luận, reaction, repost, lưu bài, Story | Phân phối nội dung phù hợp, composer gọn, kiểm soát spam |
| Topic | Nhiều Topic trên bài viết, tìm kiếm, cộng đồng chủ đề; Topic V2 đang triển khai | Chuẩn hóa danh mục, quản trị tên trùng, follow/mute, điều hướng thống nhất |
| Feed & Khám phá | Feed, tìm kiếm, bài viết/người dùng gần bạn, đề xuất cộng đồng | Cá nhân hóa, ranking ổn định, trải nghiệm khám phá theo điểm đến |
| Du lịch | Travel Passport, check-in, dữ liệu địa lý và định tuyến trong main | Kết nối bài viết với địa điểm chuẩn, bộ sưu tập, nhật ký hành trình |
| Kết nối | Bạn bè, nhắn tin, nhóm/cộng đồng, gọi và dịch | Hỏi đáp địa phương, tìm bạn đồng hành, hoạt động nhóm an toàn |
| Nền tảng | Go backend, PostgreSQL, Web/PWA React, Flutter | Đồng bộ tính năng, API contract, test tích hợp, quan sát vận hành |

Phase 1 đang được kiểm thử trên nhánh `feat/sovo-topic-feed-v2`. Các kiểm tra PostgreSQL độc lập đã qua. Còn kiểm thử thiết bị, kiểm tra tải, review và CI trước khi phát hành.

## 4. Kiến trúc thông tin mục tiêu

Giữ navigation hiện có làm điểm xuất phát; chỉ thay đổi các tab chính sau khi kiểm thử khả năng sử dụng. Các khu vực chức năng mục tiêu:

- **Bảng tin:** Dành cho bạn, Đang theo dõi, Mới nhất, Gần bạn; truy cập bài đã lưu.
- **Khám phá:** Chủ đề, điểm đến, bài viết, con người và cộng đồng; bản đồ khi phù hợp.
- **Đăng bài:** Bài thường, ảnh/video, trải nghiệm tại địa điểm, hỏi đáp; không bắt buộc khai báo hành trình.
- **Tin nhắn:** Chat cá nhân, nhóm, hoạt động cộng đồng; tận dụng hệ thống hiện có.
- **Hồ sơ:** Bài viết, giới thiệu, Travel Passport, bộ sưu tập, quyền riêng tư.
- **Hành trình:** Tổ chức nhật ký và kế hoạch du lịch trong khu vực phù hợp của hồ sơ/khám phá; chưa mặc định thêm tab chính.

### Mô hình nội dung và dữ liệu

| Khái niệm | Vai trò |
| --- | --- |
| Post | Đơn vị nội dung chính, giữ cơ chế quyền xem và tương tác hiện có |
| Topic | Chủ đề quan tâm, ví dụ ẩm thực, phượt, đời thường, văn hóa |
| Category | Nhóm Topic do hệ thống quản lý, không đồng nhất với nhóm chat |
| Place | Địa điểm định danh có tọa độ/tên chuẩn, tùy nguồn dữ liệu được phép sử dụng |
| Trip | Hành trình có các chặng, ngày, địa điểm và nội dung liên quan |
| Collection | Tập bài viết/địa điểm người dùng lưu |
| Community | Không gian kết nối con người; độc lập với bộ lọc Topic |
| Event | Hoạt động có thời gian, địa điểm, người tổ chức và quyền tham gia |

Các thực thể mới ngoài Topic/quan hệ đang triển khai là thiết kế mục tiêu, chưa được coi là bảng hay API đã tồn tại. Trước mỗi phase phải rà soát domain sẵn có để tái sử dụng thay vì tạo bảng trùng.

## 5. Lộ trình phát triển

Thứ tự dưới đây là đề xuất ưu tiên, không áp đặt thời hạn. Mỗi phase chỉ được coi là hoàn thành khi qua tiêu chí nghiệm thu, không phải khi số lượng tính năng tăng.

| Phase | Trọng tâm | Ưu tiên | Trạng thái |
| --- | --- | --- | --- |
| 1 | Topic V2, Feed và cá nhân hóa | P0 | Đang kiểm thử |
| 2 | Khám phá địa điểm và nội dung du lịch | P0/P1 | Đề xuất |
| 3 | Nhật ký, hành trình và bộ sưu tập | P1 | Đề xuất |
| 4 | Cộng đồng, người địa phương, bạn đồng hành | P1 | Đề xuất |
| 5 | Chất lượng nội dung, tìm kiếm, sáng tạo và mở rộng | P1/P2 | Đề xuất |
| 6 | Dịch vụ địa phương và mô hình doanh thu | P2 | Có điều kiện |

### Phase 1 — Topic, Feed & Personalization

**Mục tiêu:** Người dùng mới có nội dung để khám phá; người dùng hiện tại có thể điều chỉnh bảng tin theo sở thích, không phụ thuộc hoàn toàn vào bạn bè.

- [x] Viết migration Topic V2 và seed 12 danh mục/26 Topic.
- [x] Viết API follow/unfollow/mute, thống kê 7 ngày, tìm kiếm và lọc danh mục.
- [x] Viết giao diện Topic, liên kết bài viết, Topic liên quan và onboarding trên Web.
- [x] Viết scoring V1 trên tập ứng viên đã tải; mở rộng Following Feed.
- [x] Viết bộ lọc Dành cho bạn/Mới nhất/Đang theo dõi trên Flutter.
- [x] Kiểm thử migration 029 và 030 trên PostgreSQL độc lập, gồm dữ liệu cũ, quyền xem, block và chạy lại migration.
- [x] Cho phép kiểm duyệt viên gộp tên tùy chỉnh vào Topic chuẩn, giữ liên kết cũ, hợp nhất follow/mute và ghi nhật ký.
- [x] Bổ sung chọn hoặc bỏ qua sở thích, chủ đề liên quan, điều hướng nội bộ và cập nhật Feed trên Flutter.
- [x] Mở bài viết Gần bạn từ Feed, chỉ lấy vị trí khi người dùng yêu cầu.
- [x] Thu gọn bộ chọn chủ đề, thêm liên kết từ chi tiết bài viết, kiểm thử bàn phím và bấm Đăng khi gợi ý mở trên Web.
- [x] Xếp hạng trên máy chủ trong từng trang theo cursor ID, thêm tín hiệu lưu bài và giảm bài liên tiếp từ cùng tác giả.
- [x] Cập nhật danh mục API và tài liệu kỹ thuật, thêm kiểm thử hồi quy Web và Flutter.
- [ ] Kiểm tra liên kết mở từ hệ điều hành, bàn phím, cấp/từ chối vị trí và đổi tài khoản trên thiết bị thật.
- [ ] Đo hiệu năng truy vấn và khóa khi gộp với tập dữ liệu lớn. Đánh giá nhu cầu cố định thứ tự toàn phiên khi làm mới.
- [ ] Xử lý các ca hồi quy còn đỏ, rà soát tệp tự sinh, hoàn thành review và CI.


**Tiêu chí nghiệm thu:** Không rò rỉ bài riêng tư/bị chặn; follow/mute ảnh hưởng đúng Feed; phân trang không mất hoặc lặp bài; người dùng có thể bỏ qua onboarding; Web/PWA và Flutter hoạt động nhất quán. Migration đã test, không còn lỗi chặn phát hành.

Lưu ý: dấu [x] ở phase này nghĩa là đã viết mã theo tài liệu kỹ thuật, không đồng nghĩa đã nghiệm thu production.

### Phase 2 — Place & Local Discovery

**Mục tiêu:** Tìm được nơi đáng đến và nội dung có ích về nơi đó, cả khi đi du lịch lẫn ở khu vực sinh sống.

- P0: rà soát dữ liệu Travel Passport, check-in, nearby và bản đồ; thống nhất định danh địa điểm (tỉnh/thành, khu vực, POI) và quy tắc quyền riêng tư.
- P0: gắn địa điểm vào bài viết theo lựa chọn chủ động; chuẩn hóa tìm kiếm không dấu, tên thay thế và ngôn ngữ.
- P1: trang điểm đến gồm thông tin cơ bản, bài viết công khai gần đây, Topic phù hợp, địa điểm liên quan và nút lưu.
- P1: khám phá dạng danh sách/bản đồ, lọc bán kính hoặc khu vực, có trạng thái khi không cấp quyền vị trí.
- P1: bộ lọc loại nội dung: trải nghiệm, ăn uống, lưu trú, cảnh đẹp, hỏi đáp; sử dụng Topic và metadata thay vì tạo hệ thống đăng bài mới cho mỗi loại.
- P2: thông tin do cộng đồng đóng góp, cơ chế sửa sai địa điểm và báo cáo nội dung không liên quan.

**Tiêu chí nghiệm thu:** Bài viết gắn đúng địa điểm, không suy ra tọa độ riêng tư; tìm được nơi theo tên và khu vực; bản đồ/danh sách đồng nhất; dữ liệu địa lý có nguồn và giấy phép rõ ràng; API có giới hạn truy vấn.

**Phụ thuộc:** Phase 1 đạt nghiệm thu cốt lõi; hợp đồng dữ liệu Place được thống nhất.

### Phase 3 — Travel Journal, Trip & Collections

**Mục tiêu:** Biến những thứ người dùng khám phá trên Feed thành trải nghiệm thực tế và nội dung có giá trị lâu dài.

- P1: mở rộng Travel Passport hiện có theo hướng nhật ký, lịch sử check-in, điểm đã đến và quyền hiển thị từng mục.
- P1: bộ sưu tập bài viết/địa điểm (muốn đến, quán yêu thích, chuyến đi sắp tới); mặc định riêng tư, chia sẻ theo lựa chọn.
- P1: hành trình đơn giản theo ngày/chặng, thêm địa điểm, ghi chú, bài viết và ảnh; không bắt buộc công khai lịch trình.
- P1: xuất bản recap hành trình, liên kết với bài viết/feed; người xem có thể lưu địa điểm từ recap.
- P2: chia sẻ kế hoạch với thành viên được mời, chỉnh sửa cộng tác, offline cho thông tin đã lưu.

**Tiêu chí nghiệm thu:** Tạo/lưu/sửa hành trình và bộ sưu tập; giữ quyền truy cập đúng khi chia sẻ hoặc thu hồi; không mất dữ liệu khi mạng chập chờn; có thể đi từ bài viết → địa điểm → lưu → hành trình → recap.

**Phụ thuộc:** Place chuẩn hóa ở Phase 2; Travel Passport không bị tách thành hai domain trùng chức năng.

**Tiến độ triển khai (2026-12-15):** Đã bổ sung các nhóm tính năng P1/P2 vào checkout phát triển; chưa nghiệm thu production.
- Migration 032–033: bộ sưu tập, chặng, ảnh, nhật ký đồng bộ, liên kết recap với Feed và lời mời cộng tác; mặc định riêng tư, phân quyền phía server.
- Web/PWA: lịch sử check-in, bộ sưu tập, ghi chép theo ngày và quyền chia sẻ từng ghi chép, hành trình theo ngày/chặng, ảnh độc lập, recap gắn Place, quản lý lời mời và sửa chặng cộng tác. Recap công khai sử dụng quy tắc đăng Feed hiện có; không tự công khai lịch trình.
- Flutter: màn Hành trình trong cài đặt hồ sơ, chuyến đi/chặng, ảnh, bộ sưu tập, ghi chép, recap, thành viên và lời mời.
- Offline: bản nháp lưu cục bộ theo tài khoản, retry có định danh ổn định; bản đọc bộ sưu tập/mục đã tải thuộc chủ sở hữu, không lưu bản đọc lịch trình được mời. Không phải đồng bộ chỉnh sửa offline tự động.
- Cộng tác: thành viên đã chấp nhận được đọc và chỉnh ngày/ghi chú/địa điểm của chặng, không thay đổi ảnh hoặc liên kết bài viết của chủ sở hữu; kiểm tra phiên bản chống ghi đè và kiểm tra lại quyền khi thu hồi.
- Kiểm thử: tích hợp PostgreSQL tạm cho phân quyền, migration, recap idempotency, lời mời/thu hồi và xung đột phiên bản; build Web/PWA, architecture và i18n đạt; Dart analyze không có error/warning (còn lint info). Cần UAT toàn luồng trên thiết bị thật, upload kho ảnh thật và triển khai migration trên môi trường đích trước nghiệm thu production.

### Phase 4 — Community, Local & Travel Companions

**Mục tiêu:** Tăng giá trị kết nối thật và giảm rào cản khi đến nơi mới.

- P1: cộng đồng theo điểm đến, sở thích và hoạt động; tận dụng hệ thống nhóm/kênh và kiểm duyệt đã có.
- P1: hỏi đáp du lịch và đời sống địa phương; gắn Topic/Place, đánh dấu câu trả lời hữu ích.
- P1: sự kiện và hoạt động nhóm nhỏ, có đăng ký, hủy, báo cáo và kiểm soát danh sách thành viên.
- P1: tìm bạn đồng hành theo chuyến đi, khoảng ngày, sở thích; tự nguyện công khai thông tin tối thiểu, không lộ vị trí tức thời.
- P2: gợi ý người địa phương hoặc người có kinh nghiệm dựa trên nội dung công khai và sự đồng ý; không gắn nhãn xác thực khi chưa có kiểm chứng.
- P2: tối ưu chuyển đổi từ khám phá → tham gia cộng đồng → nhắn tin; chặn spam và quấy rối.

**Tiêu chí nghiệm thu:** Người dùng có thể tham gia/rời hoạt động và điều chỉnh quyền riêng tư; báo cáo/chặn hoạt động xuyên suốt giữa Feed và chat; có cơ chế xử lý hành vi giả mạo, lừa đảo, quấy rối và an toàn gặp mặt.

**Phụ thuộc:** Topic/Place ổn định; luồng kiểm duyệt và năng lực xử lý báo cáo đủ đáp ứng.

### Phase 5 — Content Quality, Search & Creator Growth

**Mục tiêu:** Tăng khả năng tìm thấy nội dung hữu ích và khuyến khích người dùng đóng góp thường xuyên.

- P1: tìm kiếm thống nhất bài viết, Topic, Place, người dùng và cộng đồng; tôn trọng quyền xem và khả năng tìm kiếm của tài khoản.
- P1: nâng cấp ranking dựa trên phản hồi rõ ràng (lưu bài, follow, ẩn, báo cáo) và chất lượng nội dung; có cơ chế chống thiên lệch vào bài nhiều like.
- P1: đánh giá relevance, đa dạng tác giả, độ mới, chất lượng session và tỷ lệ ẩn/báo cáo; thử nghiệm có nhóm đối chứng.
- P1: kiểm soát bài trùng, spam Topic, tương tác giả và nội dung quảng cáo không minh bạch.
- P2: công cụ creator: thống kê tổng hợp, quản lý bài, bản nháp, bộ sưu tập nội dung; không tiết lộ danh tính người xem ngoài quyền cho phép.
- P2: hỗ trợ đa ngôn ngữ cho nội dung và tìm kiếm; tận dụng hạ tầng dịch hiện có, phân biệt bản dịch với nguyên bản.

**Tiêu chí nghiệm thu:** Tìm kiếm trả về dữ liệu thật và có liên quan; ranking cải thiện chỉ số mục tiêu mà không làm tăng đáng kể spam/báo cáo; creator có dữ liệu hữu ích, được kiểm soát quyền riêng tư; chi phí và độ trễ nằm trong ngưỡng được thống nhất.

### Phase 6 — Local Services & Sustainable Monetization

**Mục tiêu:** Mở rộng hệ sinh thái theo nhu cầu thực tế sau khi sản phẩm đã có mức sử dụng và khả năng vận hành ổn định.

- P2: hồ sơ địa điểm/doanh nghiệp có cơ chế xác minh và sửa sai.
- P2: giới thiệu dịch vụ địa phương, hoạt động, lưu trú/ẩm thực; phân biệt nội dung tự nhiên và tài trợ.
- P2: thử nghiệm mô hình doanh thu: công cụ nâng cao cho creator/doanh nghiệp, giới thiệu dịch vụ phù hợp, hoặc tính năng tiện ích cao cấp.
- P2: xem xét đặt dịch vụ/giao dịch trực tiếp chỉ khi có nhu cầu đã kiểm chứng, quy trình thanh toán, hỗ trợ, chống gian lận và tuân thủ thích hợp.
- Không ưu tiên xây marketplace hoặc hệ thống đặt tour phức tạp nếu vòng lặp khám phá/chia sẻ chưa bền vững. Đánh giá tính năng marketplace đã có trước khi mở rộng.

**Điều kiện mở phase:** Có dữ liệu cho thấy người dùng cần dịch vụ; kiểm duyệt, xác minh, giải quyết khiếu nại và chi phí vận hành đáp ứng được. Không đánh đổi chất lượng Feed để lấy doanh thu ngắn hạn.

## 6. Định hướng Feed và Topic dài hạn

### Phân phối nội dung

1. Tạo tập ứng viên từ bạn bè/quan hệ hiện có, Topic theo dõi, nội dung công khai mới và nội dung địa phương khi người dùng đồng ý.
2. Lọc quyền xem, user block, moderation, Topic mute và các quy tắc an toàn trước khi xếp hạng.
3. Xếp hạng theo độ liên quan, thời gian, chất lượng, tín hiệu tương tác và đa dạng nội dung.
4. Trả kết quả phân trang ổn định bằng cursor/snapshot; không sử dụng cursor ID với thứ tự score toàn cục một cách tùy tiện.
5. Cung cấp điều khiển cho người dùng: theo dõi, không quan tâm, xem mới nhất, điều chỉnh sở thích và giải thích lý do đề xuất ở mức dễ hiểu.

V1 hiện chỉ xếp hạng tập ứng viên đã tải; đây là bước chuyển tiếp, không phải thuật toán toàn cục. Không cần ML/AI phức tạp trước khi có dữ liệu và baseline đủ tốt.

### Quản trị Topic

- Hệ thống có danh mục chuẩn, Topic do người dùng tạo, alias và trạng thái hoạt động.
- Không nhầm Topic với hashtag trong nội dung, nhóm chat hoặc thực thể Place.
- Khi gộp Topic phải bảo toàn bài viết và preference; định nghĩa quy tắc xử lý xung đột follow/mute (ưu tiên mute để tôn trọng lựa chọn ẩn).
- Cho phép tìm theo tên có dấu/không dấu, nhưng không tự gộp hai Topic khác nghĩa chỉ vì trùng khóa tìm kiếm.
- Số liệu Topic phải dựa trên nội dung mà người xem được phép tiếp cận, không làm lộ hoạt động riêng tư.
- Chống tạo Topic rác bằng giới hạn, kiểm duyệt và quan sát hoạt động, không chặn chủ đề đời sống hợp lệ.

## 7. Yêu cầu xuyên suốt

| Hạng mục | Nguyên tắc thực hiện |
| --- | --- |
| Bảo mật | Xác thực/ủy quyền trên server; kiểm tra quyền từng resource; rate limit; audit hành động quản trị |
| Riêng tư vị trí | Opt-in rõ ràng, lựa chọn độ chính xác, không theo dõi nền mặc định, không công khai nơi ở/lịch trình riêng tư |
| Dữ liệu | Migration bổ sung, backfill có kiểm tra, index theo truy vấn, rollback/forward-fix có tài liệu |
| API | Cập nhật contract, tương thích client cũ, lỗi nhất quán, phân trang đúng, idempotency với hành động phù hợp |
| Web/Flutter | Một nguồn logic nghiệp vụ; loading/empty/error/retry rõ; dark mode, responsive, trợ năng và i18n |
| Hiệu năng | Phân trang, tránh N+1, lazy load media, cache có invalidation theo tài khoản và quyền xem |
| Tin cậy | Test quyền truy cập, chặn người dùng, race condition, retry, network recovery; observability và cảnh báo |
| An toàn cộng đồng | Báo cáo, chặn, kiểm duyệt, chống spam/lừa đảo; thông tin gặp mặt và vị trí do người dùng kiểm soát |

## 8. Đo lường thành công

Chỉ số trung tâm đề xuất: **WAU có hành động giá trị** — số người dùng duy nhất trong 7 ngày có ít nhất một hành động hữu ích như lưu điểm đến/bài, theo dõi Topic, đóng góp bài viết/check-in, hoặc trả lời hỏi đáp. Định nghĩa sự kiện và cách loại trừ bot/test account trước khi dùng để đánh giá.

| Nhóm | Chỉ số gợi ý |
| --- | --- |
| Kích hoạt | Tỷ lệ hoàn tất/skip onboarding; tỷ lệ thực hiện hành động giá trị trong phiên đầu |
| Khám phá | Tỷ lệ mở Topic/Place từ Feed; lưu địa điểm; tỷ lệ tìm kiếm không kết quả |
| Giữ chân | D1/D7/D30 theo cohort; WAU có hành động giá trị; tỷ lệ người đóng góp quay lại |
| Nội dung | Tỷ lệ người đăng; đa dạng tác giả; lượt lưu và phản hồi hữu ích; Topic có bài mới |
| Kết nối | Tham gia cộng đồng, hỏi đáp được phản hồi, hoạt động nhóm có tham gia thật |
| An toàn | Tỷ lệ ẩn/báo cáo; thời gian xử lý báo cáo; tín hiệu spam và vi phạm riêng tư |
| Vận hành | Độ trễ P50/P95 API Feed/Topic; lỗi 5xx; crash-free session; tỷ lệ đăng bài thành công |

Không đặt KPI tăng trưởng định lượng khi chưa có số liệu nền. Thu thập baseline trước, thống nhất mục tiêu và guardrail với từng thử nghiệm; hạn chế lưu dữ liệu nhận dạng hoặc vị trí không cần thiết. Không dùng thời gian cuộn Feed làm thước đo thành công duy nhất.

## 9. Quy trình phát triển và nghiệm thu

### Mức ưu tiên

- P0: chặn release, lỗi dữ liệu/quyền riêng tư hoặc vòng lặp giá trị cốt lõi.
- P1: cải thiện trải nghiệm/giá trị có thể đo lường, phụ thuộc đã sẵn sàng.
- P2: thử nghiệm hoặc mở rộng khi có bằng chứng về nhu cầu.

### Definition of Done

- [ ] Có user story, phạm vi và tiêu chí nghiệm thu rõ.
- [ ] Rà soát tính năng/domain đã có; mô tả quyết định thiết kế và phần không làm.
- [ ] Migration chạy trên database test; kiểm tra dữ liệu cũ và kế hoạch phục hồi nếu cần.
- [ ] API/authorization, client Web/PWA và Flutter được cập nhật tương thích; ngoại lệ parity được ghi rõ.
- [ ] Unit, integration, regression test phù hợp; test thủ công luồng chính trên desktop/mobile.
- [ ] Có loading, empty, error, retry, accessibility, i18n và xử lý account switch.
- [ ] Kiểm tra quyền riêng tư, block, moderation, rate limit và hiệu năng.
- [ ] Cập nhật tài liệu, metric/telemetry cần thiết, feature flag/rollout khi phù hợp.
- [ ] Review diff, loại thay đổi môi trường/tệp tự sinh không liên quan, commit/PR và CI qua.
- [ ] Chỉ đánh dấu hoàn thành khi đã nghiệm thu, không dựa trên việc code đã được tạo.

### Thứ tự việc tiếp theo

| Thứ tự | Việc | Lý do |
| --- | --- | --- |
| 1 | Đo tải và diễn tập phục hồi trước khi gộp Topic trên dữ liệu lớn | Hạn chế gián đoạn thao tác ghi |
| 2 | Thử trên thiết bị thật và rà lỗi còn lại trong bộ kiểm thử hai client | Đảm bảo hành trình người dùng xuyên nền tảng |
| 3 | Đối chiếu phân trang, quyền vị trí, quyền quản trị và đổi tài khoản trên staging | Xác nhận hành vi với dữ liệu thực tế |
| 4 | Cập nhật contract, hoàn thành review/CI, phát hành Phase 1 có kiểm soát | Ổn định trước khi mở rộng |
| 5 | Phân tích domain Place/check-in/Passport và lập spec Phase 2 | Tránh phát triển trùng hệ thống |
| 6 | Chọn một lát cắt Phase 2: bài viết gắn Place → trang Place → lưu | Kiểm chứng vòng lặp khám phá với phạm vi nhỏ |

## 10. Ngoài phạm vi ưu tiên hiện tại

- Super-app với nhiều tab và dịch vụ chưa có người dùng thực.
- Thay toàn bộ chat, Story, Travel Passport hoặc hạ tầng hiện có chỉ vì xây tính năng du lịch mới.
- AI tạo nội dung hàng loạt, bảng xếp hạng giả, tự động follow hoặc tự bật vị trí.
- Tự xây dịch vụ đặt vé/khách sạn/thanh toán hoàn chỉnh trước khi kiểm chứng nhu cầu.
- Mở công khai dữ liệu vị trí, lịch trình, hoạt động riêng tư để tăng engagement.
- Mở rộng đồng thời nhiều phase khiến phần lõi Feed/Topic chưa được nghiệm thu.

## 11. Quy tắc duy trì tài liệu

- Đây là tài liệu định hướng sản phẩm cấp roadmap; chi tiết từng phase nằm trong file spec/implementation tương ứng.
- Khi đổi ưu tiên, ghi lý do, phụ thuộc, tác động và tiêu chí nghiệm thu mới.
- Khi hoàn thành một phase, cập nhật trạng thái dựa trên kết quả kiểm thử/CI và phát hành thực tế.
- Không coi ước lượng, KPI hoặc các phase đề xuất là cam kết nếu chưa được đội dự án thống nhất.
- Tài liệu hiện hành cho Phase 1: [SOVO_TOPIC_FEED_PHASE1.md](./SOVO_TOPIC_FEED_PHASE1.md).

**Định hướng chung:** Xây Sovo thành mạng xã hội mà người dùng mở mỗi ngày để khám phá cuộc sống và thế giới xung quanh; du lịch tạo bản sắc, cộng đồng và nội dung hữu ích tạo lý do quay lại.