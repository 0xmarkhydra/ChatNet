# Prompt cho GPT — Trang cá nhân du lịch SocCo (desktop + mobile)

> GPT chạy trong CodeLocal nên đọc được repo. Chỉ cần bảo GPT đọc file này (hoặc dán phần dưới dòng `---`). Đính kèm thêm ảnh chụp canvas desktop + mobile + vài ảnh cận cảnh, vì ảnh không nằm trong repo. Hai file nguồn thiết kế ở `docs/design-references/profile-travel/`.

---

## 0. Tài liệu và việc cần đọc trước khi làm

Bạn đang chạy trong repo ChatNet nên **đọc được code thật**. Không có link web nào mở được; thiết kế đích nằm ở file trong repo và ảnh đính kèm. Thứ tự ưu tiên khi có mâu thuẫn: **ảnh chụp design > mã nguồn tham chiếu > văn bản trong prompt này**, riêng mục 3 (ràng buộc kỹ thuật) và mục 6 (logic dữ liệu) luôn thắng.

**Đọc trước khi thiết kế (theo thứ tự):**
1. `AGENTS.md`, `CLAUDE.md` và `docs/engineering/FRONTEND_STANDARDS.md`, `FRONTEND_STRUCTURE.md`, `AGENT_FILE_OWNERSHIP.md`; skill `react-frontend-engineering`, `ios-inspired-ui-design`, `ponytail` (đường dẫn `.agents/skills/<tên>/SKILL.md`).
2. Code trang cá nhân hiện tại: `frontend/src/features/profile/` (nhất là `ProfilePage.tsx`, `ProfileHero.tsx`, `VisitorProfileHero.tsx`, `ProfileTabs.tsx`, `ProfileSidebar.tsx`, `ProfileDetailsCard.tsx`, `ProfileMediaGallery.tsx`, `ProfileFriendsPreview.tsx`, `ProfileSection.tsx`).
3. Địa điểm bài viết: `frontend/src/features/feed/components/PostLocationTag.tsx` và `usePostComposer.ts`.
4. Dịch và ngôn ngữ: `frontend/src/features/i18n/hooks/useLanguagePreferencesLifecycle.ts`, `frontend/src/shared/i18n/` (catalogue `locales/{vi,en,zh,ja,ko}`), `frontend/src/features/chat/api/translation.ts`, `frontend/src/features/feed/components/FeedDiscussion.tsx`.
5. Backend (Go): tìm xem đã có dữ liệu tỉnh/thành, quốc gia, tọa độ của bài viết hay chưa, và API nào trả về.

**Phải kiểm chứng, không tin mù quáng:** các nhận định trong prompt này về code (ví dụ "chưa có dữ liệu địa điểm theo tỉnh", "`/api/translate` chỉ dùng cho chat/cuộc gọi/bình luận", "đã có cài đặt `autoTranslate`/`targetLanguage`") là do người viết đọc lướt. Hãy tự xác minh trong code và **báo rõ chỗ nào đúng, chỗ nào sai** ở đầu câu trả lời. Nếu code thực tế khác prompt, theo code và nói rõ.

**Tái sử dụng trước khi tạo mới:** liệt kê component, hook, token Tailwind/SocCo đã có mà thiết kế này dùng lại được; chỉ đề xuất cái mới khi không có sẵn. Không đụng file đang bị agent khác sở hữu (xem `AGENT_FILE_OWNERSHIP.md`) và chưa sửa code app cho tới khi mình duyệt thiết kế.

**Tham chiếu thiết kế đích:**

1. `ảnh hiện trạng`: trang cá nhân hiện tại (kiểu Facebook). Chỉ để biết cái cần thay, không giữ bố cục.
2. `ảnh GPT cũ`: bản trang khách xem trước đó. Giữ ý tưởng tab "Địa điểm", bỏ phần còn đơn sơ.
3. `ảnh canvas desktop` và `ảnh canvas mobile`: **thiết kế đích**. Bám sát bố cục, tỉ lệ, màu, khoảng cách, hình minh họa.
4. `ảnh cận cảnh`: header, 4 thẻ số liệu, bản đồ dấu chân, thẻ chuyến đi. Dùng để lấy chi tiết nhỏ.
5. `Main.dc.html` và `Mobile.dc.html` (thư mục `docs/design-references/profile-travel/`): mã nguồn của thiết kế đích, **chỉ để đọc giá trị chính xác** (mã màu, cỡ chữ, khoảng cách, đường SVG của cover, bản đồ, icon). Hai file dùng cú pháp riêng của công cụ canvas (`{{...}}`, `<sc-for>`, `<sc-if>`, `onClick="{{...}}"`, `<x-dc>`) và style inline. **Không chép nguyên.** Hãy viết lại bằng React + TypeScript + Tailwind v4 theo mục 3, và đưa style inline về class/token.

Trong hai file đó, mọi số liệu (14/63, 22%, 38, +4, huy hiệu, chuyến đi, bio) là **dữ liệu mẫu**; câu dịch trong bản mobile chỉ minh họa, hãy lấy từ catalogue i18n và dữ liệu thật.

## 1. Vai trò và bối cảnh

Bạn là Senior Product Designer + Frontend Engineer. Hãy thiết kế lại **trang cá nhân (Profile)** của SocCo, một mạng xã hội **du lịch dành cho khách nước ngoài** (web + PWA, giai đoạn 1). Trang hiện tại bám quá sát Facebook (cover + avatar + tab Bài viết/Ảnh/Video/Giới thiệu/Bạn bè). Mục tiêu: một trang "hộ chiếu du lịch", hiện đại, chuyên nghiệp, giúp khách quốc tế hiểu ngay *người này là ai, đã đi đâu, có thể kết nối thế nào*.

Người dùng chính: du khách nước ngoài (en, zh, ja, ko) và người địa phương Việt Nam (vi). Giao diện phải hỗ trợ **vi, en, zh (Giản thể), ja, ko**.

## 2. Ý tưởng thiết kế (bắt buộc giữ)

1. **Hộ chiếu du lịch**: hồ sơ nhấn vào hành trình (tỉnh thành, quốc gia, chuyến đi, bản đồ dấu chân, huy hiệu) thay vì chỉ bài viết.
2. **Trạng thái chuyến đi hiện tại** ngay dưới tên: ví dụ "Đang ở Sapa · 12–18/12 · Tìm bạn đồng hành".
3. **Nhãn vai trò + ngôn ngữ nói**: "Hướng dẫn viên địa phương", "Tiếng Việt · English · 中文".
4. **Khối số liệu dạng 4 thẻ màu** (xem mục 5), không dùng hàng số kẻ vạch kiểu cũ.
5. **Bản đồ dấu chân** (route nét đứt nối các điểm đã đến) + **Chuyến đi nổi bật** + **Huy hiệu hành trình**.
6. **Hai góc nhìn**: chủ trang (có Chỉnh sửa hồ sơ, Đổi ảnh bìa) và khách xem (có Theo dõi, Nhắn tin, Kết bạn).

## 3. Ràng buộc kỹ thuật của dự án (không thương lượng)

- Stack: React + TypeScript + Vite/PWA. **Tailwind v4 + token SocCo**. **Không viết CSS tay** (không file `.css` mới, không `<style>` tùy biến, không inline style trừ giá trị động như % tiến độ). Dùng class utility và token.
- **i18n bắt buộc**: mọi chuỗi hiển thị đi qua catalogue có kiểu, đủ **vi, en, zh, ja, ko** ngay từ bản đầu. Định dạng số, ngày theo locale (`Intl`). **Không dịch dữ liệu người dùng** (tên, bio gốc, tên file) như chuỗi UI.
- **Tự động dịch**: đã có cài đặt `autoTranslate` + `targetLanguage` theo tài khoản (API `/api/preferences`). Không tạo bộ chọn ngôn ngữ riêng ở header hồ sơ. Bio và bài viết của người khác hiển thị bản dịch theo `targetLanguage` nếu `autoTranslate` bật, kèm dòng nhỏ "Đã dịch tự động từ {ngôn ngữ} · Xem bản gốc". Nếu tắt: hiện bản gốc và nút "Dịch". Chủ trang xem nội dung của chính mình luôn là bản gốc.
- Không đưa khóa AI, lời gọi Gemini hay logic dịch phía server vào bundle client.
- Accessibility: `button`/`a` thật (không `div onClick`), `aria-label` cho nút chỉ có icon, `role="tablist"` cho tab, chữ tối thiểu 4.5:1 (chữ phụ dùng `#5B6482` trở lên đậm), touch target ≥ 44px, focus ring rõ, tôn trọng `prefers-reduced-motion`.
- Layout ổn định, không nhảy layout (CLS): đặt kích thước cho ảnh cover/avatar/map trước khi tải.
- Icon: một bộ nét (stroke) đồng nhất kiểu Lucide, **không emoji** làm icon.

## 4. Hệ thống hình ảnh

- **Font**: tiêu đề/số liệu *Bricolage Grotesque* (600–800); thân *Plus Jakarta Sans* (400–700). Cả hai có Latin + tiếng Việt. Với zh/ja/ko dùng fallback hệ thống (`Noto Sans SC/JP/KR`), kiểm tra không vỡ dòng.
- **Màu** (map về token SocCo, nếu token có sẵn thì ưu tiên token):
  - Ink `#14172B`; chữ phụ `#5B6482`; nền trang `#F4F5FB`; thẻ trắng viền `#E6E8F3`
  - Brand indigo `#4F46E5` (đậm `#3730A3`, nền nhạt `#EEF0FF`), tím `#8B5CF6`
  - Nhấn san hô `#E8573A` (chữ trên nền nhạt `#B3391B`, nền `#FFF1EC`)
  - Xanh lục `#0E9F6E` (chữ `#0B6B4D`, nền `#E6F7F1`); hổ phách `#D98A00` (nền `#FFF6E0`)
- **Bo góc**: thẻ lớn 24–28px, thẻ nhỏ 18–22px, nút 14px, chip full-round. Bóng nhẹ `0 12px 40px rgba(60,50,160,.08)`.
- **Cover**: ảnh bìa người dùng tải lên (placeholder minh họa núi + hoàng hôn gradient indigo→tím→san hô). Cao 300px desktop, 170px mobile. Có overlay tối nhẹ ở góc để chữ/nút luôn đọc được.
- Chuyển động: chỉ fade/translate ngắn (150–200ms), dùng transform/opacity.

## 5. Đặc tả từng khối (desktop ≥ 1180px, nội dung tối đa 1180px, rail icon trái 76px)

**5.1 Header hồ sơ** (thẻ trắng đè lên cover −44px): avatar 160px tròn viền trắng 6px đè cover −76px, chấm online, nút camera nếu là chủ trang. Tên (h1, 40px, 800) + dấu xác minh. Dòng `@handle · địa điểm`. Hàng chip: vai trò, ngôn ngữ nói, trạng thái chuyến đi. Bên phải: nút chính **Chỉnh sửa hồ sơ** (indigo, đặc), **Chia sẻ**, nút ⋯. Khách xem: **Theo dõi** (chính), **Nhắn tin**, **Kết bạn**. Bio tối đa 720px, 16px/1.65.

**5.2 Bốn thẻ số liệu** (grid 4 cột, gap 14px, mỗi thẻ padding 18×20, bo 22px, nền nhạt + viền cùng tông, có ô icon 38px bo 12px, số 38px Bricolage 800, nhãn 14px/600, một dòng phụ):

| Thẻ | Số | Dòng phụ | Màu |
|---|---|---|---|
| Tỉnh thành đã đến | `14 / 63` | thanh tiến độ + `22%` | indigo |
| Quốc gia | `3` | chip mã nước `VN · TH · JP` + tên nước | san hô |
| Chuyến đi đã chia sẻ | `38` | sparkline nhỏ + "+4 trong tháng này" | xanh lục |
| Người bạn | `4` | cụm avatar chồng + "2 người đang hoạt động" | hổ phách |

Dòng phụ ở 4 thẻ cùng chiều cao để thẻ bằng nhau. Bấm vào thẻ mở màn chi tiết tương ứng (bản đồ, danh sách quốc gia, chuyến đi, bạn bè). Tablet: 2×2; mobile: 2×2 hoặc cuộn ngang, nhưng không cắt chữ.

**5.3 Tab**: `Hành trình · Bài viết · Ảnh · Video · Giới thiệu · Bạn bè`, gạch chân indigo 3px, cuộn ngang trên mobile. Khách xem thêm tab **Địa điểm**.

**5.4 Cột trái** (rộng ≤ 400px): *Giới thiệu* (nghề, nơi sống, ngôn ngữ, quyền riêng tư email) + chip *Sở thích du lịch*; *Huy hiệu hành trình* (lưới 2×2, mỗi huy hiệu có icon màu + tên + điều kiện nhận).

**5.5 Cột phải**: ô tạo bài (avatar + "Chuyến đi gần đây của bạn thế nào?" + 3 nút ảnh/video/địa điểm); **Bản đồ dấu chân** (nền `#EEF0FF`, vùng đất `#DDE1FF`, route nét đứt indigo, ghim khác màu theo miền, chú giải); **Chuyến đi nổi bật** (3 thẻ, ảnh/gradient 150px, nhãn số ngày, tên, tuyến); **Bài viết** (tag địa điểm GPS/Check-in, dòng "Đã dịch tự động", hành động thích/bình luận/chia sẻ/lưu).

**5.6 Mobile (390px)**: cover 170px, avatar 96px, thẻ header, 3 số liệu gọn, nút Theo dõi + Nhắn tin + Kết bạn (icon), tab cuộn ngang, bản đồ, danh sách chuyến đi dạng hàng, thanh điều hướng dưới 68px với nút tạo bài ở giữa.

## 6. Logic "Tỉnh thành đã đến" (để thiết kế đúng dữ liệu)

- Nguồn: bài viết/check-in có địa điểm (GPS thiết bị hoặc check-in chọn tay). Quy tọa độ → đơn vị hành chính cấp tỉnh bằng tra cứu ngược; đếm số tỉnh **khác nhau**.
- Mẫu số (63 trong thiết kế mẫu) lấy từ danh mục tỉnh thành hiện hành do hệ thống cung cấp, **không gõ cứng** (Việt Nam đã sáp nhập tỉnh năm 2025).
- Quốc gia tính theo mã quốc gia của tọa độ; cùng nguồn với bản đồ dấu chân.
- Chống gian lận: chỉ tính bài đã đăng hoặc GPS thật; địa điểm gõ tay không có tọa độ không tính.
- Quyền riêng tư: chủ trang có thể ẩn chi tiết (chỉ hiện số), khách xem không thấy mẫu số nếu bị ẩn.
- **Đề xuất cần bạn trả lời trong bản giao:** check-in chọn tay (không GPS) có tính không? Mặc định đề xuất: có, vì khách hay đăng sau chuyến đi.

Nếu backend chưa có dữ liệu này, hãy thiết kế **trạng thái trống / đang tải / lỗi** cho từng thẻ và cho bản đồ (xem mục 7), và ghi rõ field cần backend bổ sung. Đừng bịa API đã tồn tại.

## 7. Trạng thái cần thiết kế đủ

Mỗi khối: loading (skeleton giữ đúng kích thước), empty (hồ sơ mới: số `0`, gợi ý "Đăng bài đầu tiên có gắn địa điểm"), lỗi (thử lại), dữ liệu dài (tên 40 ký tự, bio 500 ký tự, tên địa điểm dài, 0 và 999+ bạn bè), RTL không cần. Thêm trạng thái hover/focus/pressed cho nút và thẻ, và trạng thái nút Theo dõi (Đang theo dõi / Bạn bè / Chờ chấp nhận).

## 8. Sản phẩm bàn giao

1. **Một file HTML tự chứa** cho mỗi khung nhìn (desktop 1440, mobile 390), dùng Tailwind v4 class và biến token; kèm bảng chuỗi i18n JSON đủ 5 ngôn ngữ cho **mọi** chuỗi trong thiết kế.
2. **Bảng token** đã dùng (màu, bo góc, bóng, cỡ chữ) và token nào *mới* so với SocCo hiện có.
3. **Cây component** đề xuất (tên + props chính), chỉ rõ cái nào tái sử dụng được từ code hiện có.
4. **Hợp đồng dữ liệu**: field cần cho từng khối (`provincesVisited`, `provincesTotal`, `countries[]`, `tripsCount`, `tripsThisMonth`, `friendsCount`, `activeFriendsCount`, `currentTrip`, `badges[]`) và field nào backend đã có / chưa có.
5. **Danh sách tự kiểm**: tương phản chữ, touch target, tab bằng bàn phím, chuỗi dài zh/ja/ko, không dùng CSS tay.

## 9. Không được làm

- Không copy bố cục Facebook, không dùng emoji làm icon, không dùng ảnh stock có người thật.
- Không thêm màu hoặc font ngoài mục 4 nếu chưa nói rõ lý do.
- Không bịa số liệu như thể là dữ liệu thật: mọi số mẫu phải gắn nhãn "dữ liệu mẫu".
- Không thêm chức năng ngoài phạm vi (marketplace, livestream, quảng cáo).
- Không báo "hoàn thành" nếu chưa liệt kê rõ phần nào đã làm, phần nào chưa, phần nào cần backend.

Trả lời bằng tiếng Việt. Bắt đầu bằng 5 dòng tóm tắt hướng thiết kế và những giả định bạn đã đặt, rồi mới đưa file.
