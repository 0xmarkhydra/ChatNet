# Đối chiếu nhánh task/* và worktree trước khi dọn (SOCCO-218)

- **Ngày lập:** 20/12/2026, theo `origin` lúc 10:00 UTC.
- **Mốc so sánh:** `refactor/solid` tại `0a3d88cf`.
- **Không xóa nhánh nào.** Tài liệu này chỉ đề xuất; việc xóa cần người có quyền trên repo duyệt.
- **Worktree cục bộ:** các worktree nằm trên máy của Master (DESKTOP-HND1TIN), phiên làm việc trên cloud không xem được. Trước khi dọn, cần chạy `git worktree list` trên máy đó và đối chiếu với bảng dưới.

## Nhánh task/* và codelocal/task/*

| Nhánh | Đầu nhánh | Đã nằm trong refactor/solid | Còn lại | Đề xuất |
|---|---|---|---|---|
| `task/socco-222-gates` | `780d8695` (18/12) | Có, toàn bộ | Không | Xóa được |
| `task/socco-222-runner` | `219d2149` (18/12) | Có, toàn bộ | Không | Xóa được |
| `task/sovo-mobile-figcraft-20261219` | `0dde2556` (20/12) | Có, toàn bộ (merge `0a3d88cf`) | Không, tại thời điểm lập | Giữ: Master vẫn đang đẩy commit lên nhánh này |
| `task/sovo-mobile-integration-20261219` | `5e0d96a3` (20/12) | Có, toàn bộ (merge `8d04b7fb`) | Không | Giữ đến khi Master xác nhận không làm tiếp |
| `codelocal/task/037c53fb389a` | `150f5855` (15/12) | Không | 1 commit checkpoint của CodeLocal: log Playwright và tệp tạm | Xóa được, không gộp |
| `codelocal/task/b7e09d696ac9` | `7cdada51` (14/12) | Không | 1 commit checkpoint của CodeLocal: log Playwright và tệp tạm | Xóa được, không gộp |

Ở refactor/solid, nhánh integration và FigCraft là hai bản chuyển cùng thiết kế FigCraft. Khi gộp, refactor/solid giữ tương tác FigCraft (ghim inline, sheet hành động tin nhắn) theo quyết định ngày 19/12, lấy các sửa lỗi, bản dịch và test của integration; test `pinned_messages_sheet_test.dart` được viết lại cho bảng ghim inline.

## Các nhánh khác trên GitHub chưa có trong refactor/solid

Ngày 20/12 có 164 nhánh có commit chưa nằm trong refactor/solid. Kết quả đối chiếu:

| Nhóm | Số nhánh | Kết luận |
|---|---|---|
| Đã gộp vào main cũ trước khi lịch sử main được tạo lại ngày 4/12 (main mới bắt đầu từ `dd2c78e5`, không có commit cha) | 82 | Nội dung đã nằm trong main nên đã có trong refactor/solid. Không gộp. Xóa được. |
| Nhánh cũ (11/10 đến 4/12) không vào main cũ: PR đóng không gộp, hoặc đã được thay bằng việc khác | 34 | Không gộp: dựa trên lịch sử cũ, gộp vào sẽ đưa lại code đã bị thay. Xóa được sau khi người tạo xác nhận. |
| `codelocal/archive/*` và `codelocal/task/*` | 26 | Checkpoint tự động của CodeLocal, chủ yếu là log Playwright, tệp `.idea`, tệp rác. Không gộp. Xóa được. |
| PR đã gộp vào main dạng squash (fix/meeting-latency, fix/meeting-audio, fix/meeting-accuracy, feat/trip-companion-label, audit/story-reply-web) | 5 | Nội dung đã có trong main. Không gộp. Xóa được. |
| Việc đang làm của người khác, chưa có PR hoặc PR đang mở | 8 | Chưa gộp, chờ Master quyết định (xem bảng dưới). |
| Nhánh của Master đã gộp | 7 | main, task/sovo-mobile-figcraft-20261219, task/sovo-mobile-integration-20261219, toan-nguyen-dev (qua FigCraft), codex/socco-252-figcraft-spike, codex/socco-262-feature-tabs (gồm 258, 259, 261), claude/project-thread-xl5w01. |

### Việc của người khác chưa gộp

| Nhánh | Người làm | Ngày | Tình trạng | Gộp thử vào refactor/solid |
|---|---|---|---|---|
| `feat/mobile-travel-navbar` | Trung | 18/12 | PR #529 đang mở, WIP | Xung đột 6 tệp |
| `feat/travel-passport-page-20261211` | Trung | 18/12 | WIP, chưa có PR | Sạch, 7 tệp |
| `docs/profile-travel-gpt-prompt` | Trung | 18/12 | 1 commit WIP sau PR #469 đã gộp | Sạch, 3 tệp |
| `feat/discover-feed-travel` | backoi | 18/12 | 1 commit sau PR #514 đã gộp (xếp hạng, gộp trùng repost ở backend) | Xung đột 3 tệp |
| `feat/place-discovery` | backoi | 16/12 | 1 commit sau PR #504 đã gộp | Xung đột 9 tệp |
| `feat/travel-community` | backoi | 15/12 | Chưa có PR | Xung đột 27 tệp |
| `codex/mobile-parity-wip-20261217` | monkeybnb | 17/12 | WIP, chưa có PR | Xung đột 60 tệp |
| `feat/mobile-story-web-parity` | Trung | 7/12 | Chưa có PR, có thể đã được thay bằng các PR Story sau | Xung đột 6 tệp |

### Snapshot worktree trên máy phát triển

Kiểm tra ngày 2026-12-20 với `origin/refactor/solid` tại `8fd4c409`. Snapshot gồm 182 worktree: 124 sạch, 58 có thay đổi, 39 detached. Số đếm gồm các checkout kiểm tra tạm và có thể thay đổi khi người khác làm việc.

Trong 98 worktree thuộc `task/*`, 29 đầu nhánh nằm trong `refactor/solid`. Có 17 worktree đã nằm trong nhánh này nhưng còn thay đổi. Giữ nguyên các worktree đó. 12 nhánh còn lại có worktree sạch tại thời điểm kiểm tra. Trước khi đề xuất dọn, xác nhận người đang dùng từng worktree và kiểm tra PR đang mở. Chưa có nhánh nào được phép xóa.

| Nhánh sạch đã nằm trong refactor/solid | SHA | Trạng thái |
|---|---|---|
| `task/cn-offline-scope-ready` | `a0070d98` | Chờ xác nhận người dùng worktree |
| `task/cn-t05-contacts-fixture` | `d8e32082` | Chờ xác nhận người dùng worktree |
| `task/cn-t05-discover-ink` | `9fa20d85` | Chờ xác nhận người dùng worktree |
| `task/cn-t05-feed-demo-clock` | `75966926` | Chờ xác nhận người dùng worktree |
| `task/cn-t07-session-flow` | `68d92249` | Chờ xác nhận người dùng worktree |
| `task/cn-t09-feed-create-normalization` | `116b727b` | Chờ xác nhận người dùng worktree |
| `task/cn-t17-friend-presence-batch` | `3a480e1a` | Chờ xác nhận người dùng worktree |
| `task/solid-flutter-sse-fake-clock` | `d89536ce` | Chờ xác nhận người dùng worktree |
| `task/socco-217-review` | `d8e32082` | Chờ xác nhận người dùng worktree |
| `task/socco-222-gates` | `780d8695` | Giữ. SOCCO-222 đang xử lý. |
| `task/socco-222-runner` | `219d2149` | Giữ. SOCCO-222 đang xử lý. |
| `task/socco-226-prepush` | `d8e32082` | Chờ xác nhận người dùng worktree |

## Danh sách chi tiết

<details><summary>Nhánh đã nằm trong main cũ (82)</summary>

- `chore/remove-unused-scroll-hide-hook`
- `docs/activity-report`
- `docs/mobile-js-to-dart-prompts`
- `feat/channel-avatar-parity`
- `feat/chat-folders`
- `feat/chat-inbox-topics`
- `feat/chat-rich-composer-parity`
- `feat/chat-sticker-library`
- `feat/collapsed-rail-unread-badge`
- `feat/composer-like-send`
- `feat/conversation-actions`
- `feat/discover-content`
- `feat/explore-layout-live-translation-20261204`
- `feat/feed-communities`
- `feat/flutter-chat-compact-chrome`
- `feat/flutter-chat-contacts-explore-parity`
- `feat/flutter-header-search-scope-parity`
- `feat/flutter-mobile-auth-parity`
- `feat/flutter-mobile-chat-parity`
- `feat/flutter-mobile-feed-parity`
- `feat/flutter-mobile-friends-parity`
- `feat/flutter-mobile-navigation-parity`
- `feat/flutter-newsfeed-completion`
- `feat/flutter-profile-pwa-parity`
- `feat/flutter-pwa-mobile-header-explore-parity`
- `feat/flutter-web-railway-deployment`
- `feat/interpretation-speaker-awareness`
- `feat/live-conversation-translation`
- `feat/live-interpreter-audio-20261204`
- `feat/mobile-profile-settings`
- `feat/mobile-subtab-chat-filter-parity`
- `feat/mobile-swipe-back`
- `feat/newsfeed-camera-first`
- `feat/newsfeed-fullscreen-camera`
- `feat/newsfeed-public-location`
- `feat/newsfeed-snap-location`
- `feat/notification-center-20261204`
- `feat/public-post-live-badge`
- `feat/quick-like-message`
- `feat/simplify-live-interpretation-20261204`
- `feat/sovo-rebranding`
- `feat/story-music-backend`
- `feat/story-viewer-redesign`
- `feat/unify-conversation-info`
- `feat/unread-message-navigation`
- `fix/app-language-settings`
- `fix/chat-composer-duplicate-key`
- `fix/chat-reliability-parity`
- `fix/conversation-avatar-channel-slide`
- `fix/conversation-hover-menu`
- `fix/conversation-unified-mute`
- `fix/conversation-unread-badge-alignment`
- `fix/explore-ios-card-clipping-20261204`
- `fix/feed-post-detail-scrollbar`
- `fix/flutter-avatar-parity`
- `fix/flutter-chat-menu-search-parity`
- `fix/frontend-railway-build`
- `fix/interpretation-railway-origin`
- `fix/minor-improvements`
- `fix/mobile-chat-friends-scroll-footer`
- `fix/mobile-inbox-header-icon-order`
- `fix/mobile-scroll-navigation-visibility`
- `fix/newsfeed-location-horizontal`
- `fix/newsfeed-location-one-line`
- `fix/newsfeed-location-plain`
- `fix/notification-consistency`
- `fix/pwa-mobile-scoped-header-search`
- `fix/quick-reply-dismiss`
- `fix/repost-comment-layout`
- `fix/revert-pr-292`
- `fix/socco-116-call-focus`
- `fix/socco-117-profile-mobile`
- `fix/socco-153-disclosure`
- `fix/socco-189-hooks-chat`
- `fix/story-music-migration`
- `perf/conversation-switch`
- `refactor/chat-presentation-cleanup`
- `refactor/css-token-literals`
- `refactor/frontend-mutation-foundation`
- `refactor/message-ui-shared`
- `refactor/story-tailwind-tokens`
- `test/chat-browser-checks-current-layout`

</details>

<details><summary>Nhánh cũ không gộp (34)</summary>

- `agent2/chat-group-management-quality-20261116`
- `agent2/community-join-unmount-20261116`
- `chore/agent04-public-gates-20261113`
- `chore/agent04-public-gates-fresh-20261113`
- `feat/desktop-auto-update`
- `feat/distributed-media-storage-demo`
- `feat/explore-v2-complete-preview`
- `feat/feed-text-stories-20261116`
- `feat/feed-threads-audit-20261111`
- `feat/flutter-mobile-ui-redesign`
- `feat/personal-profile-timeline`
- `feat/router-deeplink-navigation-20261114`
- `fix/agent01-app-platform-final-20261113`
- `fix/app-agent1-final-qa-20261116`
- `fix/chat-route-selection-reset-20261116`
- `fix/discover-remove-marketplace-entry`
- `fix/feed-sidebar-search-alignment-20261120`
- `fix/live-interpreter-fullscreen-audio-20261204`
- `fix/mobile-post-card-search-20261120`
- `integration/react-shell-layout-20261118`
- `integration/socco-116-117-main`
- `redesign/contacts-directory`
- `refactor/agent01-app-platform-20261113`
- `refactor/agent02-chat-architecture-20261113`
- `refactor/app-router-quality-batch-20261118`
- `refactor/authed-controller-boundaries-20261118`
- `refactor/chat-group-settings-lifecycle-20261123`
- `refactor/feed-tailwind-migration-20261120`
- `refactor/frontend-profile-settings-contacts`
- `refactor/profile-editor-tailwind-round2-20261123`
- `refactor/react-route-page-composition-20261118`
- `refactor/ui-controls-rollout-20261114`
- `review/agent07-integration-20261113`
- `test/route-not-found-shell-20261118`

</details>

<details><summary>Nhánh CodeLocal (26)</summary>

- `codelocal/archive/01e6e7e4c966`
- `codelocal/archive/19ecc08d633c`
- `codelocal/archive/24eb44d59238`
- `codelocal/archive/308bdc23a7aa`
- `codelocal/archive/350f7c3460e5`
- `codelocal/archive/364d28d0a77d`
- `codelocal/archive/3799f070f34a`
- `codelocal/archive/42dc5f413d9a`
- `codelocal/archive/4799072e8d39`
- `codelocal/archive/4e4337a86472`
- `codelocal/archive/547a6d72c0d5`
- `codelocal/archive/65f5b811e040`
- `codelocal/archive/69ed6681f6c7`
- `codelocal/archive/721db99c0359`
- `codelocal/archive/82bd29bdb961`
- `codelocal/archive/b86db4eaf202`
- `codelocal/archive/beb4ae7e8a04`
- `codelocal/archive/c555bd4b03ef`
- `codelocal/archive/cc096eb611be`
- `codelocal/archive/d8871f29d7c4`
- `codelocal/archive/d8a3547282c1`
- `codelocal/archive/dd67a94ef536`
- `codelocal/archive/ef2e75a31ec9`
- `codelocal/archive/fce569de74a7`
- `codelocal/task/037c53fb389a`
- `codelocal/task/b7e09d696ac9`

</details>
