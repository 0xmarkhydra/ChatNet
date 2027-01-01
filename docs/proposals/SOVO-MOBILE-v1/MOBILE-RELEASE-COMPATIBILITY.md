# Chính sách tương thích và phát hành mobile

Trạng thái DRAFT, cần Product và Engineering duyệt. SOCCO-255, ARC-019, ARC-020, REL-016. Nguồn `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`.

## Phiên bản hỗ trợ và ngừng hỗ trợ

`mobile/pubspec.yaml` hiện khai báo `1.0.0+1`. Đề xuất `1.0.0` là min supported version cho phạm vi pilot đầu tiên, chỉ có hiệu lực sau nghiệm thu artifact và phê duyệt release. Build number phân biệt artifact cùng phiên bản. Chưa xác nhận bản store nào đang chạy trên thiết bị thật.

- Server công bố phiên bản tối thiểu theo nền tảng và capability của hợp đồng. Header phiên bản client và contract đọc capability là đề xuất, cần đặc tả trong S09. Client cũ thiếu metadata được coi là legacy, giữ hành vi hợp đồng đã công bố. Không dùng phiên bản client để thay thế xác thực hoặc phân quyền.
- Quy trình deprecation đề xuất: công bố hợp đồng thay thế và phiên bản đích, chạy hai hợp đồng song song, cảnh báo người dùng và đo tỷ lệ client còn dùng đường cũ. Thời gian hỗ trợ đề xuất tối thiểu 90 ngày từ thông báo, trừ ngoại lệ bảo mật được duyệt. Gỡ đường cũ sau khi Product/Engineering xác nhận rollout và rollback.
- Khi bị chặn nâng cấp, giữ dữ liệu cục bộ, nháp và thao tác chưa ACK. Client hiển thị yêu cầu cập nhật, cho phép đăng xuất và luồng khôi phục tài khoản. Không phát lại mutation sang contract mới nếu chưa xác minh tương thích.

## Ma trận tương thích API

| Client / backend | Backend cũ | Backend mới |
| --- | --- | --- |
| Client cũ, không có capability | Hành vi baseline | Giữ method, path, auth, payload và mã lỗi cũ. Trường thêm phải tùy chọn. Không đòi header mới cho luồng hiện hữu |
| Client mới | Fallback luồng cũ nếu hợp đồng tương thích. Feature mới không có capability thì tắt. Không gửi payload mới vào đường cũ khi có nguy cơ đổi ngữ nghĩa | Dùng capability đã xác nhận; vẫn xử lý response thiếu trường tùy chọn và mã lỗi hợp đồng |
| Client offline hoặc reconnect | Giữ pending theo phiên và contract đã tạo | Đọc lại capability trước retry. Giữ idempotency key, không phát lại khi trạng thái chưa xác nhận |
| Client dưới min approved | Trạng thái hỗ trợ theo policy của server đang chạy | Hiển thị yêu cầu cập nhật, ngừng thao tác không còn được hỗ trợ theo policy đã duyệt |

Thay đổi breaking cần contract mới và migration kiểu expand/contract. Trước khi loại trường hoặc route cũ, kiểm thử đọc/ghi trên schema cả trước và sau migration. Khi rollback backend, schema và dữ liệu phải còn tương thích với artifact trước. Nếu không, dừng và thực hiện forward recovery theo runbook đã nghiệm thu. Tham chiếu [Contract governance](../../03-interfaces/CONTRACT_GOVERNANCE.md) và [Release management](../../08-operations/RELEASE_MANAGEMENT.md).

## Nghiên cứu cập nhật ứng dụng

- Android có thể dùng [Google Play In-app Updates](https://developer.android.com/guide/playcore/in-app-updates). Chế độ flexible tải trong nền và cho phép tiếp tục dùng ứng dụng. Chế độ immediate yêu cầu người dùng chấp nhận cập nhật và khởi động lại. Google Play xử lý cài đặt. [Tự cập nhật của Google Play](https://support.google.com/googleplay/answer/113412) phụ thuộc cài đặt thiết bị.
- iOS dùng [App Store Auto Updates](https://support.apple.com/en-us/102629), do người dùng quản lý. Ứng dụng có thể dẫn tới App Store để cập nhật thủ công. [Phát hành theo giai đoạn](https://developer.apple.com/help/app-store-connect/update-your-app/release-a-version-update-in-phases) áp dụng cho cập nhật tự động. [Quy tắc 2.5.2](https://developer.apple.com/app-store/review/guidelines/#software-requirements) hạn chế tải và chạy mã thay đổi chức năng.
- Đề xuất server trả phiên bản mới nhất, phiên bản tối thiểu và liên kết cửa hàng theo nền tảng. So sánh với phiên bản đã cài. Nhắc cập nhật tùy chọn khi còn được hỗ trợ. Chỉ yêu cầu cập nhật khi phiên bản tối thiểu đã được duyệt và bản mới có sẵn cho người dùng.
- Khi offline hoặc không đọc được chính sách, giữ phiên và dữ liệu chờ. Không chặn đăng nhập chỉ vì kiểm tra phiên bản thất bại. Cần duyệt riêng hành vi khi có sự cố bảo mật. Không tự cập nhật mã ứng dụng ngoài cơ chế phân phối được duyệt.
- `pubspec.yaml` cung cấp version và build number khi build theo [Flutter Android](https://docs.flutter.dev/deployment/android). Hiện chưa có bằng chứng cấu hình kiểm tra phiên bản trên server hoặc bản phát hành trên cửa hàng. Đề xuất này chưa kích hoạt cập nhật hay thay đổi cấu hình phát hành.

## Kill switch theo module

Tên module dưới đây là phạm vi điều khiển đề xuất, chưa phải tên biến cấu hình trong repo. Gate server bảo vệ capability có ảnh hưởng dữ liệu, client cập nhật UI từ policy đã xác thực. Mất kết nối policy không tự mở feature mới. Gate không được làm mất dữ liệu, bypass auth hoặc tự giảm mức mã hóa.

| Module | Khi tắt | Rollback / khôi phục |
| --- | --- | --- |
| Auth và session | Tắt đăng ký/luồng mới riêng nếu cần; giữ đăng nhập legacy, đăng xuất, recovery | Khôi phục auth contract đã nghiệm thu, kiểm token và thu hồi phiên |
| Chat, group, attachment | Tắt capability mới, giữ đọc và gửi legacy nếu an toàn; giữ pending | Khôi phục contract, kiểm idempotency, ACK và SSE trước mở lại |
| E2EE và khóa hội thoại | Tắt khởi tạo mới; chặn thao tác E2EE không an toàn, giữ ciphertext | Khôi phục client tương thích hoặc forward recovery, không downgrade |
| Gọi và AI/phiên dịch | Tắt bắt đầu phiên mới; dừng gửi nội dung tới provider theo consent | Kiểm quyền, consent và ticket trước mở lại |
| Feed, Story, Community | Tắt tạo/tương tác mới, duy trì đọc nếu hợp đồng an toàn | Giữ nháp, xác minh journal và ACK trước retry |
| Khám phá, vị trí, bản đồ | Tắt lấy và chia sẻ vị trí mới; giữ dữ liệu đã xác minh theo quyền riêng tư | Kiểm consent, quyền OS và thời hạn chia sẻ |
| Chợ | Tắt checkout mới; giữ đọc đơn và trạng thái đã xác nhận | Đối soát order và idempotency trước mở lại |
| Hồ sơ, cá nhân hóa, cài đặt | Tắt thao tác mới theo capability; giữ đọc, privacy và account recovery | Kiểm quyền sở hữu và cache theo phiên |
| Du lịch và companion | Tắt tạo mới, gợi ý và chia sẻ; giữ đọc dữ liệu được phép | Kiểm membership, consent và expiry trước mở lại |

## Nghiệm thu và rollback

Mỗi rollout ghi SHA, artifact digest, schema, module, cohort, phiên bản tối thiểu và người duyệt. Chạy fixture theo bốn tổ hợp client cũ/mới và backend cũ/mới, gồm offline, lỗi, đổi phiên và replay. Mô phỏng policy bật/tắt mỗi module, xác minh UI và request server tương ứng. Diễn tập rollback với dữ liệu thử nghiệm, giữ bản ghi pending và đối chiếu số lượng trước/sau. Dừng rollout khi có lỗi tương thích ảnh hưởng dữ liệu hoặc quyền. Chỉ mở lại sau khi QA và owner xác nhận.

Runtime, device, migration, rollout và rollback thực tế đều NOT RUN. Không có quyết định nâng min version hoặc gỡ contract trong đợt tài liệu này.

## Thứ tự phát hành đề xuất

AGENT-63 dùng thứ tự dưới đây để chuẩn bị nghiệm thu. Mỗi lần chuyển đợt cần quyết định riêng của chủ phát hành. Chưa bật production hoặc thay đổi phiên bản tối thiểu.

| Đợt | Phạm vi | Điều kiện chuyển tiếp |
| --- | --- | --- |
| 0 · Fixture | Auth, chat, danh bạ, Feed và các luồng quyền riêng tư trên môi trường cô lập | Kiểm hợp đồng cũ/mới, dữ liệu, quyền, offline và rollback. Ghi SHA và kết quả kiểm thử. |
| 1 · Nội bộ | Bản mobile đã ký cho nhóm kiểm thử, giữ Web/PWA hiện hữu | Kiểm iOS và Android trên máy thật, đăng nhập, gửi tin, cuộc gọi, thông báo và khôi phục. Ghi lỗi cùng thiết bị và phiên bản hệ điều hành. |
| 2 · Pilot | Chỉ tài khoản đồng ý tham gia, bật từng capability đã nghiệm thu | Chủ phát hành duyệt cohort, thời gian quan sát và ngân sách đo. Dừng khi có lỗi quyền, mất dữ liệu, lỗi crash hoặc vượt ngân sách đã duyệt. |
| 3 · Mở rộng | Mở theo nhóm sau pilot, giữ khả năng quay lại | Cần bằng chứng QA, Security và Store cho phạm vi tương ứng. Chủ phát hành duyệt từng lần tăng. Chưa có bằng chứng thì giữ nguyên đợt. |

Ưu tiên đăng nhập, chat và khôi phục trước tính năng bổ sung. E2EE, AI mới, tìm bạn đồng hành và xóa tài khoản giữ trạng thái theo quyết định riêng. Không hạ mức mã hóa để khôi phục dịch vụ. Khi dừng, tắt capability mới ở server, giữ dữ liệu đang chờ và kiểm tra hợp đồng trước khi thử lại.
