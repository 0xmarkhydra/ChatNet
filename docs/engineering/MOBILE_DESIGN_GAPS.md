# Mobile design gaps (Pencil `.tmp/ChatNet.pen` vs Flutter `mobile/`)

Audit date: 2026-12-04. Frame ids refer to the Pencil file. UI exists for every
item below; entries marked **TODO backend** show a "Tính năng đang phát triển"
toast or keep local state until the server side is plugged in.

## Built in this pass

| Frame | Screen | Code | Status |
|---|---|---|---|
| 08b | Global search | `mobile/lib/features/search/presentation/global_search_screen.dart` | Real: `/api/chat/search`, `/api/users/search`, `/api/posts?q=`, `/api/marketplace/products` (client filter). Opens from header search submit (`home_shell.dart`). |
| 11b | Security, sessions, translation | `mobile/lib/features/settings/presentation/security_sessions_screen.dart` | Real: `/api/auth/sessions/{list,revoke,revoke-others}`, `/api/privacy`, `/api/preferences`. Entry: profile settings. |
| 01b | Inbox folder management | `mobile/lib/features/chat/presentation/inbox_folders_screen.dart` | Create/delete real (`/api/conversation-categories`). **TODO backend:** persist drag order. |
| 02g | Conversation details & admin | `mobile/lib/features/chat/presentation/conversation_details_screen.dart` | Layout done; entry "Chi tiết & tiện ích" in the info sheet. Rows are stubs, see below. |

## Stubs to plug in (02g rows, `DetailsEntry.onTap == null`)

- Tin nhắn đã ghim: open pinned list (pinned messages API already used by chat).
- Ảnh, Video, File & Link: reuse shared-media view from `chat_information_sheet.dart`.
- Tin nhắn đang hẹn giờ: see `docs/engineering/SCHEDULED_MESSAGES.md`.
- Trả lời nhanh (`/`): **TODO backend** quick-reply templates CRUD + `/` picker in composer.
- Hình nền: wire to existing wallpaper action (`ChatInfoAction.wallpaper`).
- Tự động dịch (per conversation): per-conversation target language setting.
- E2EE (MLS) Pilot: **TODO backend** key package + per-conversation toggle.
- Chủ đề nhóm (Topics) / Thành viên & Link mời: link to existing topic picker and
  member management; **TODO backend** invite links.

## Not built (no backend yet)

- 11b live call captions toggle and E2EE toggle (needs LiveKit caption + MLS APIs).
- 08b recent-search history is in memory only; persist locally or per user.
- 08b market result tap should open `MarketProductDetailScreen`.
- 07c auth motion (animation spec only; not verified).

## Preview

`flutter run -d web-server --web-port 8124 -t lib/demo/preview_main.dart`
signs in with `DemoApi` (no backend). Use a 412x915 viewport (Pixel 10 Pro).

## Pass 2 (tab order + 1:1 pass)

- Tab order now: Tin nhắn, Bạn bè, Bảng tin, Chợ, Cá nhân (`SocoTab`, nav bar, `IndexedStack`; Pencil nav component edited to match).
- 01 Inbox: logo header, compose button, no kebab menu, stories strip (`inbox_stories_strip.dart`), pill folder chips.
- 03 Contacts: shell header hidden; compact list rows with chat/call buttons; secondary pages (Nhóm chat, Cuộc gọi, Khám phá, Dịch AI) moved to the `...` menu in the header.
- 05 Feed: 22px title, `N phản hồi · M lượt thích` summary line under post actions.
- 10a Market: search field + `Q.1 · 5km` chip (static, TODO: real location radius), `Nổi bật gần bạn` row (`Xem bản đồ` not wired).
- 04 Explore: "Người quen có thể bạn biết" rows; hero/shortcuts removed. TODO backend: `Chủ đề thịnh hành` (trending topics) section.
- 02 Conversation: auto-translate strip with switch replaces the header translate button.

## Known test debt

Many `mobile/test/*` cases encode the old PWA layout (52px header, `shell-global-search` hidden,
`contacts-tab-N` strip, kebab menu) and fail against the design layout. Rewrite them to the
design structure; do not revert the UI.

## Pass 3 (Notifications 08, Settings 11, Story 09, Feed header)

- 08 Notifications: full-height sheet; tabs Tất cả / Chưa đọc N / Kết bạn / Tin mới; HÔM NAY / TRƯỚC ĐÓ sections. TODO: "Đã đọc hết" only refreshes; needs a mark-all-read endpoint.
- 11 Settings: added groups "TÀI KHOẢN & XÁC MINH" and "TRẢI NGHIỆM". Stubs ("Tính năng đang phát triển"): eKYC, shop when none, share location, Quyền xem Tin 24h, Giao diện, Trợ giúp & Điều khoản. Personal-info rows (edit/QR/privacy/blocked/saved) kept above the design groups; design does not show them.
- 09 Story: composer choice cards renamed to design copy. Not built: gallery grid with camera (needs photo picker), story viewer parity not re-checked.
- Feed header: community toggle uses compass icon.
- Tests: legacy-layout tests under mobile/test updated to the new layout (see git diff).

### Test status after pass 3
All test files pass when run one at a time, except:
- mobile_edge_back_test (2): swipe-back gesture; files untouched by the design work, failure not caused by it.
- mobile_parity_test "a new group opens a normal chat until its owner creates a topic": hangs in pumpAndSettle; not diagnosed.
Tests for removed old-layout UI were deleted: Explore hero/nearby scan, Explore tabs, collapsed avatar-rail badges, friend filter chips.
Feed tests need reduced motion (story ring loops) to use pumpAndSettle.
The full `flutter test` run still hangs because of the test above.

### Pass 3b
- 10b product detail rebuilt to the design (full-bleed hero, price + condition badge, location line, seller card with "Xem trang", AI-translate note). TODO(backend): condition badge, location/distance/posted time, rating and reply rate are static text; the hero image asset already draws share and heart (hit areas only, not wired).
- 09c story viewer: reaction row replaced by reply pill with heart/fire/send; inbox story tap opens the viewer.
- 10c shop rebuilt (stats row, two buttons, tab chips, product grid; rating/stats static, tabs visual only, product tap not wired). Still not compared: 10d sell, 10e cart, 10f orders, 10g tracking, 06c-e profile (other user), 04b map, 05b-d feed sub-screens.

## Pass 4

- 10e Cart: product thumbnails, per-store checkbox, fixed bottom bar ("Tổng niêm yết" + "Tạo đơn hàng (N)"). Not built: the standalone "Giỏ hàng (N)" header with "Xóa hết" and the variant subtitle (cart is a tab in the market shell).
- 10f Orders: seller avatar header, thumbnail, status pill, per-status actions (Hủy đặt / Đã nhận hàng / Mua lại + Đánh giá). Demo seeds three orders (2045, 2041, 2022).
- 10d Sell: photo strip stub (picker not built, shows a toast).
- 06c Visitor profile: floating back/more buttons over the cover, straight cover, stats row. Stats read `followers`/`following`/`postCount` from the profile API, default 0 until the backend returns them.
- Not re-compared in this pass: 05b-05d (feed), 04b (map), 06d/06e (follow menu), 10g tracking (matches except the address card).
- 05b Post composer: full-screen "Bài viết mới" with Hủy / Đăng, auto-translate switch (UI only, not sent to the API) and an icon toolbar. Attached images still show as chips, not the design's image grid.
- Still not re-compared: 05c (post detail), 05d (reactions sheet), 04b (map), 06d/06e (follow menu).
- 05d Repost sheet: title "Đăng lại (Repost)", option cards with subtitles. Reaction-list sheet retitled "Người đã thả cảm xúc (N)" with emoji badge on the avatar; the per-row Nhắn tin/Theo dõi buttons are not built.
- 05c Post detail: header now back arrow + "Bài viết" (was "Bài viết của X" + close). Rest of the layout already close.
- 06e Follow menu: caps label, "Theo dõi ưu tiên (Fan)", friend-request subtitle (still a bottom sheet, not the design's popover under the button). 10e cart: "Giỏ hàng (N)" + "Xóa hết" row added inside the cart tab; variant subtitle still missing (no variant data).
- 04b Map: new full-screen stylised map (`lib/soco_map_view.dart`) with sample pins, filter chips and bottom card; the old nearby list stays behind the filter button. Pins/actions are stubs: plug real nearby people and trade data in, and the real map tiles.
- 09b Text story: full gradient editor with centred text, colour dots, "Bạn bè · 24h" and "Chia sẻ tin". The gallery grid (09a) still needs a photo picker.
- 06e Follow menu: a card anchored under the "Theo dõi" button (dialog positioned from the button rect); the app-bar more button falls back to a fixed offset.
- 10e Cart: variant subtitle shown when the product has a `variant` field (demo sets one).
- Reaction list rows: from the post detail, other users get a "Nhắn tin" button (opens a direct chat through the feed) and the viewer's own row gets "Hồ sơ". Chat-message reactions have no row button; the "Theo dõi" variant is not built.
- `mobile_edge_back.dart`: the test key moved onto the panel's IgnorePointer (a Transform's own box does not include its transform), and a pointer cancel no longer commits the swipe back. `mobile_edge_back_test.dart` passes.
- 09a Story gallery: grid of 6 tiles (camera + sample assets); every tile opens the real file picker. Multi-select and the recent-photos feed are not built.
- `mobile_parity_test` 'a new group opens a normal chat…': fixed in the test (demo request via `runAsync`, scroll to the rail row and the 'Tạo kênh' option, and a pump so the delayed demo reload finishes). The channel dialog now disposes its controllers after its exit animation (`chat_screen.dart`). Every `mobile/test/*_test.dart` file passes.

### Pass 5

- Market cart (10e): `MarketController` lets `home_shell.dart` replace the shared header with a cart header (back arrow, "Giỏ hàng (N)", "Xóa hết") while the cart section is open on compact layouts; the sub-nav is hidden in that mode.
- Still open (needs backend/device): real map data for 04b, real photo library and multi-select for the story gallery, "Theo dõi" variant on reaction rows.

### Pass 6 (stubs to wire later)

- Reaction rows: "Theo dõi"/"Đang theo dõi" toggle is local state only (`followed` in `reaction_participants_sheet.dart`). Wire to a follow endpoint and read the viewer's follow state from the reactions payload.
- Story gallery: "Chọn nhiều" toggles selection on the bundled sample tiles (`gallerySelected`); "Tiếp tục (N)" still opens the single-file picker. Replace the tiles with a device photo-library plugin and upload all selected media.
- Map 04b: pins remain sample data in `soco_map_view.dart`; replace with the nearby-places API when it exists.
