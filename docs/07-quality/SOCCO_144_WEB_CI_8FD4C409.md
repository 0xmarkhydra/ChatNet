# SOCCO-144 — Bằng chứng Web/Tailwind

SHA được kiểm tra `8fd4c40916d707ccbd097bf1e4e0ba552aada2df`, target `origin/main` tại `fc932eb07eed61bf6dadd8e157d0faf0eccbbea9`. Runner xác nhận checkout sạch trước và sau lane. `frontend/src/features/chat/api/avatar.ts` không có khác biệt nội dung so với `origin/main` hoặc SHA chứa fixture `3922d5e3`. Fixture ở SHA đó kiểm hai endpoint nhóm/kênh, GET không cache và PUT đúng payload. `ChatSection.tsx` tại SHA kiểm tra import hai hàm adapter và dùng kết quả theo ID nhóm/kênh.

## Stage 1 Web

Windows, Node v24.21.0, dependency cài theo cùng lockfile, `VITEST_MAX_WORKERS=2`. WSL không khởi động (`Wsl/Service/0x8007274c`). CLI runner ghi `tool-missing` khi spawn `npm` trên Windows. Lượt này gọi `run(['--target', 'origin/main', '--lanes', 'web'], dependencies)` từ `scripts/ci/stage1-runner.mjs` với `createDeps(root)`. Chỉ adapter thực thi được thay ở script tạm ngoài checkout, đổi `npm` thành `node` chạy `node_modules/npm/bin/npm-cli.js` của bản Node hiện tại với cùng args và cwd. Toàn bộ các gate và kiểm SHA/sạch giữ nguyên.

| Command theo runner | Kết quả | Exit |
| --- | --- | --- |
| `frontend:check:i18n` | PASS | 0 |
| `frontend:lint` | PASS | 0 |
| `frontend:check:architecture` | PASS | 0 |
| `frontend:check:tailwind-policy` | PASS, 7/7 test kiểm gate | 0 |
| `frontend:test:unit` | PASS, 429 suite, 1750/1750 test | 0 |
| `frontend:build` | PASS, TypeScript và Vite | 0 |

Runner schema 2, `preflight: []`, `clean: true`, lane Web PASS. Aggregate BLOCKED (exit 2) vì năm lane còn lại được đánh dấu NOT RUN theo lựa chọn chạy riêng Web.

## Gate bổ sung của workflow Web/PWA

| Command | Kết quả | Exit |
| --- | --- | --- |
| `node frontend/scripts/tailwind-css-pr-check.mjs origin/main` | FAIL, 40 dòng CSS mới. Nhiều khai báo token nằm trong `frontend/src/styles/tailwind.css` từ `f5d5b874`, `afcf1687`, `0ad36d1d`. | 1 |
| `npm --prefix frontend run check:design-debt` | FAIL, 37 cặp file/metric tăng baseline. Tổng `tsx.arbitraryPx` 113/100 và `tsx.arbitraryBreakpoint` 111/9. Các nhóm Journey/Profile/Travel chiếm phần lớn số tăng. | 1 |
| Các gate browser, PWA và live call của workflow | NOT RUN | — |
| GitHub Actions workflow Web/PWA | BLOCKED, lần chạy `50595769219` trên main có conclusion failure trước bước kiểm tra theo ghi nhận SOCCO-100. | — |

## Kết luận

Lane Web của runner cục bộ đã PASS tại SHA tích hợp. Hai gate riêng của workflow vẫn FAIL, nên chưa đủ điều kiện đóng SOCCO-144. Cần xử lý các vi phạm hoặc có review CSS hợp lệ đúng commit theo chính sách hiện hành, kiểm lại toàn workflow và giữ nguyên baseline. Không có thay đổi mã ứng dụng hoặc cấu hình CI trong lượt này.
