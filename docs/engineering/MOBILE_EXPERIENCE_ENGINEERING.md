# Mobile experience engineering

## Scope and ownership

Branch `nguyentoanC`, worktree `.worktrees/nguyentoanC`, starting commit `b1012a15`.
The reference branch `refactor/solid` initially pointed to `36815f45` and advanced
to `0a7acb19` during verification. The task branch remained at `b1012a15`. The checked
`origin/main` was `992408c8`. Its merge base with the task branch was `65d18fca`.
No integration was performed.

The Mobile Experience Engineering owner edits `mobile/lib/chat_screen.dart`,
`mobile/lib/chat_mentions.dart`, `mobile/lib/api.dart`, `mobile/lib/widgets.dart`,
`mobile/lib/home_shell.dart`, `mobile/lib/core/shell/home_shell/home_shell_navigation.dart`,
`mobile/lib/features/chat/presentation/chat_screen/chat_screen_{composer,conversation,inbox_rail,loading,timeline}.dart`,
`mobile/lib/features/search/presentation/global_search_screen.dart`,
`mobile/lib/features/feed/presentation/feed_screen/feed_screen_body.dart`, the related
Mobile tests, `mobile/tool/mention_benchmark.dart`, `mobile/tool/experience_benchmark_test.dart`, and this report. Other worktrees
were checked for changes to these paths before editing. The existing FigCraft change
belongs to the design owner and remains untouched. No backend or frontend changes.

## Baseline and evidence

Flutter 3.50.0, Dart 3.14.0, Windows host. `adb devices -l` returned no devices.
The SDK lists `ChatNet_API36` as an available AVD. No physical device profile,
GPU, battery, frame timing, retained memory, startup latency, or iOS measurements
are available. Widget tests use local fixtures. They do not establish production FPS.

Run `dart tool/mention_benchmark.dart` from `mobile/`. It filters seven queries
against each fixture, then reports one initial batch and the mean of five warm
batches. The same Windows Dart JIT command was used before and after. Times are
microseconds. The initial batch includes JIT and cache population. Results are
host measurements and can vary between runs.

| Members | Before initial | After initial | Before warm | After warm |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 58,561 | 43,490 | 11,490 | 1,919 |
| 1,000 | 124,221 | 38,192 | 108,595 | 7,388 |
| 5,000 | 674,186 | 139,926 | 737,268 | 58,110 |
| 10,000 | 1,476,273 | 297,459 | 1,477,906 | 136,597 |

The 10,000-member warm batch fell by about 91% in this run. Candidate names are
immutable. Folded text is cached by candidate identity, so replacing a member
also replaces its search text. This measurement covers mention filtering only.

## Findings and changes

- Chat read receipts, `chat_screen_timeline.dart` and `chat_screen_loading.dart`.
  At `chat_screen_timeline.dart:179`, two unknown readers scheduled two member requests. The fixture measured three
  requests including the initial load. The change batches the refresh and guards
  an active load. The same fixture now measures two. Reader lookup uses an ID map
  rebuilt with each member response. `chat_review_regressions_test.dart` covers
  both a newly joined reader and multiple unknown readers.
- Chat composer, `chat_screen_composer.dart` and `chat_screen_conversation.dart`.
  At `chat_screen_conversation.dart:419` and `chat_screen_composer.dart:744`,
typing rebuilt the chat screen and did not capture the draft until another action.
  The input now captures the draft and schedules existing persistence. A value
  listener rebuilds the composer on text changes. `chat_review_regressions_test.dart`
  reproduced the missing draft before the fix.
- Group mentions, `chat_mentions.dart`. Filtering repeatedly folded every name.
  The composer also ran the filter twice. Cache immutable candidate search text,
  compute suggestions once, and skip member scans for ordinary messages without
  `@`. `chat_mentions_test.dart` covers member replacement and existing Unicode cases.
- Global search, `global_search_screen.dart`. At `global_search_screen.dart:76`, a response could appear during the
  next query's debounce. Invalidate it immediately on input changes and clear
  results when the query clears. `global_search_market_detail_test.dart` reproduced the race.
- Home shell, `home_shell.dart` and `home_shell_navigation.dart`. At `home_shell_navigation.dart:9` and `home_shell.dart:91`, background timers
  continued waking, and typing events scheduled notification refreshes. Stop polling
  outside foreground, resume it with a refresh, and ignore typing events for
  notifications. Remove the duplicate chat retry timer; the shell owns periodic
  outbox retries. `soco_dark_shell_test.dart` verifies pause and resume.
- Avatars, `widgets.dart`. Network avatars previously requested native-size decode.
  Decode near display size with a crop margin. The image URL and web fallback stay
  unchanged. `avatar_image_url_test.dart` checks the requested decode width.
- Inbox rail, `chat_screen_inbox_rail.dart`. The fading text column still laid out
  at compact widths and overflowed by up to 122 pixels at 200% text scale.
  Constrain the timestamp and omit the column when it has less than 96 pixels.
  `a11y_main_tabs_test.dart` covers light and dark themes across all five tabs.
- Startup, `api.dart`. An unavailable secure storage read could prevent `runApp`.
  Restore now leaves the session signed out and preserves credentials for retry.
  `session_revocation_api_test.dart` checks failure without deletion.

## Screen review and remaining verification

| Screen | Code reviewed | Finding or next verification |
| --- | --- | --- |
| Splash and login | `main.dart`, `api.dart`, `auth_screen.dart` | Restore precedes first frame. Verify storage failure and session refresh on device. |
| Home | `home_shell.dart`, `home_shell_screens.dart` | Tabs mount on first visit and preserve state. Test 100 switches and hidden media. |
| Inbox | `chat_screen_inbox_list.dart`, `chat_screen_sync.dart` | Lazy rows; refresh sorts merged conversations. Measure 20–5,000 rows and single-event rebuilds. |
| Direct and group chat | `chat_screen_timeline.dart`, `chat_screen_loading.dart` | Lazy timeline and stable keys. Verify pagination, unread anchor and media height changes on device. |
| Composer | `chat_screen_composer.dart`, `chat_screen_sync.dart` | Draft capture and debounce fixed. Verify native IME composition and process termination. |
| Contacts | `contacts_screen_data.dart` | Presence timer runs only while visible. Test 100–10,000 contacts and Unicode search. |
| Search | `global_search_screen.dart` | Debounced requests now reject old results immediately. Measure request count under rapid input. |
| Feed | `feed_screen_body.dart`, `feed_screen_load.dart` | Lazy slivers and guarded pagination. Measure long-scroll rebuilds and reaction updates. |
| Story and media viewer | `story_viewer_playback.dart`, `feed_video_preview.dart` | Preview decoder budget is three. Verify release after route changes and background. |
| Profile | `profile_screen.dart`, `profile_screen_data.dart` | Verify scroll restoration after edits and navigation. |
| Explore | `explore_screen.dart`, `explore_screen_data.dart` | Verify location release and stale search results. |
| Marketplace | `market_screen_data.dart`, `market_screen_views.dart` | Verify fixture checkout against double taps and failed responses. |
| Travel | `travel_hub_screen.dart`, `travel_itinerary_screen.dart` | Verify form restoration and location lifecycle. |
| Settings and notifications | `notification_store.dart`, `notification_sheet.dart` | Refresh has three sources. Verify foreground request count and partial failures. |
| Calls | `call_history_screen.dart`, call feature screens | Verify audio focus and call continuity on real devices. |

## Backlog by epic

1. **Baseline.** Capture profile-mode frame timings, startup, heap and network counts on physical Android and iOS devices. Record device, build and refresh rate.
2. **Startup.** Measure credential restoration and first interaction under slow storage, offline startup and account switching. Storage read failure is fixed.
3. **Home.** Verify 100 tab switches, retained drafts, hidden playback and notification navigation. Foreground polling lifecycle is covered by a widget test.
4. **Inbox.** Add fixtures for 20, 100, 500, 1,000 and 5,000 conversations. Count row rebuilds and refresh requests after one message.
5. **Timeline.** Measure 50–10,000 messages, grouping and receipt work. Member lookup and refresh coalescing are fixed.
6. **Scroll anchor.** Test prepend, new messages while reading, keyboard resize, pinned jumps and delayed media on both platforms.
7. **Input.** Test native Vietnamese, Chinese, Japanese and Korean IMEs, selection, multiline paste and draft recovery. Composer rebuild isolation is implemented.
8. **Offline.** Exercise lost acknowledgements, retry, account switch and revoked membership with the existing outbox contract. Verify ordering and no duplicate sends.
9. **Images.** Measure peak and retained memory with 500 avatars and high-resolution feed images. Avatar decode sizing is implemented; native memory remains unmeasured.
10. **Feed.** Measure 100–1,000 posts, single-reaction rebuilds, pagination and filter races. Verify scroll position after detail navigation.
11. **Media lifecycle.** Exercise 50 viewer cycles and 100 stories. Check native player count, audio focus, pause and route visibility.
12. **Contacts and search.** Measure 100–10,000 members. Mention benchmark and stale global search test are implemented. Extend to contact search and pagination.
13. **Product screens.** Test profile, Explore, Marketplace and Travel forms with slow responses and navigation. Use fixtures for checkout.
14. **Background.** Measure idle and background requests, timers and battery. Verify outbox and notification recovery on resume.
15. **Resources.** Capture retained objects and native resources after repeated navigation and garbage collection. Separate cache growth from leaks.
16. **State isolation.** Count rebuilds for typing, one inbox event and one feed reaction before further changes.
17. **Local migration.** Build fixtures for old drafts and outbox formats, interrupted writes, corrupt data and multiple accounts. Preserve unsynced data.
18. **Accessibility.** Test 320–430 px, tablet, landscape, large text, screen readers, reduced motion, both themes and five locales.
19. **Interaction.** Verify gesture conflicts, repeated taps, keyboard focus and motion under reduced-motion settings.
20. **Test lab.** Add device journeys for chat, feed, stories, marketplace, offline, resume, account switch and upgrade. Use fixtures only. Capture profile-mode evidence separately from widget tests.

## Dependencies and release status

No new backend contract is required for the fixes above. A profile device and an
iOS test environment are still needed for native measurements. Backend latency
has not been measured, so no backend change is proposed. No commit, push, merge,
deployment or store submission has been performed.

## Runtime and resource inventory

| Area | Source | Current behavior and evidence |
| --- | --- | --- |
| Startup | `mobile/lib/main.dart:7`, `mobile/lib/api.dart:214` | Binding and credential restore precede `runApp`. Storage read failure now allows signed-out startup. Time to first frame remains unmeasured. |
| Chat requests | `mobile/lib/features/chat/presentation/chat_screen/chat_screen_loading.dart:105` | History and translation reads start together. Preferences may require a second history request when the target language changes. Group membership has a separate request. The reader regression fixture checks request coalescing. |
| Shell polling | `mobile/lib/core/shell/home_shell/home_shell_navigation.dart:7` | Foreground outbox retry runs every 5 seconds. Notification refresh is scheduled every 30 seconds and after relevant events. Background transitions cancel both timers and the pending refresh. Native wake-ups remain unmeasured. |
| Contacts | `mobile/lib/features/contacts/presentation/contacts_screen/contacts_screen_data.dart:26` | Presence timer runs every minute while enabled. The screen cancels the timer on disposal. Verify visibility changes on a device. |
| Feed video | `mobile/lib/features/feed/presentation/widgets/feed_video_preview.dart:25` | Three preview slots limit active controllers. Disposal releases a slot and drains the waiting list. Native decoder and memory use remain unmeasured. |
| Drafts | `mobile/lib/features/chat/presentation/chat_screen/chat_screen_sync.dart:29`, `mobile/lib/chat_screen.dart:217` | Capture changes in session state immediately. Debounce durable writes by 350 ms. Lifecycle and disposal flush pending drafts. |
| Local data | `mobile/lib/data/chat_local_state.dart:39`, `:320` | Session-scoped restore and serialized writes preserve drafts and outbox. `chat_local_state_test.dart` covers session isolation, retry identity, failed writes, and recovery from an interrupted read using an unversioned fixture. Upgrade from actual older app builds remains unverified. |
| Feed reactions | `mobile/lib/features/feed/presentation/feed_screen/feed_screen_actions.dart:205` | Pending IDs prevent duplicate toggles. Failure rolls back and reads canonical state. `feed_post_reaction_optimistic_test.dart` covers optimistic behavior. The synthetic feed workload measures reaction and jump costs. |
| Accessibility | `mobile/test/a11y_main_tabs_test.dart:53` | Widget tests cover 200% text in light and dark modes across five tabs. Native screen readers, system navigation, landscape and device text rendering remain unverified. |

## Verification matrix

| Environment | Result | Scope |
| --- | --- | --- |
| Windows Flutter widget tests | PASS, 1,544 tests | Local fixtures, no real messages or orders. |
| Android AVD `ChatNet_API36` | Listed by SDK | No device was attached during baseline. Functional verification requires an emulator run. |
| Physical Android | NOT RUN | Profile frame timings, memory, battery and native IME. |
| iOS simulator and device | NOT RUN | Windows host cannot run iOS builds or profile native iOS resources. |

The test suite covers many existing journeys. It does not replace device tests for
keyboard composition, audio focus, system gestures, process death or upgrades.

## Experience workloads

Run `flutter test --no-pub tool/experience_benchmark_test.dart --reporter expanded`
from `mobile/`. The opt-in tests use DemoApi fixtures. They open the real screens,
exercise 100 tab switches, type into the composer and react to feed posts. The
fixture returns all loaded rows in one response to model accumulated history.
This deliberately exceeds the normal page size. No external messages or orders run.

These are Windows debug widget-test wall times in microseconds. They include test
framework work. They do not measure native frame time, raster time or FPS. Each
column is one run, so differences include substantial host and JIT noise.
Baseline is an archive of `b1012a15`. The after run uses the task worktree.

| Messages | Open before | Open after | Input before | Input after |
| ---: | ---: | ---: | ---: | ---: |
| 50 | 803,802 | 751,392 | 204,754 | 152,788 |
| 200 | 694,441 | 601,419 | 151,433 | 60,977 |
| 1,000 | 733,162 | 557,079 | 103,208 | 54,020 |
| 5,000 | 638,549 | 608,322 | 105,406 | 42,669 |
| 10,000 | 603,290 | 601,135 | 128,295 | 37,366 |

Open includes shell startup and navigation. Input includes `enterText` and one
pump. Each fixture made one history request. The 100-switch workload took
14,604,345 us at baseline and 12,409,331 us after. It also checked that the Chat
screen element survived navigation.

| Posts | Open before | Open after | Reaction before | Reaction after |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 771,938 | 669,643 | 190,771 | 166,699 |
| 500 | 694,924 | 642,100 | 183,523 | 110,651 |
| 1,000 | 752,420 | 590,114 | 165,109 | 119,903 |

Feed open includes shell startup. Reaction measures the tap and one pump. The
filter measurement varies across runs and is not evidence of a speedup. Each
fixture made one feed request. Timings do not isolate a single code change.

### Feed row lookup

`mobile/lib/features/feed/presentation/feed_screen/feed_screen_body.dart:126`
previously scanned the visible list for each child-key lookup. The callback now
builds one index per rendered list and reuses it for subsequent lookups. The
regression test in `feed_post_reaction_optimistic_test.dart` checks known, missing
and non-string keys. Row keys and layout remain unchanged.

A separate pair of runs measured a synthetic jump to 80% of the estimated feed
extent before and after the index change. Times include `jumpTo` and settling.
The before run already included the Chat changes.

| Posts | Jump before (us) | Jump after (us) | Deep reaction before (us) | Deep reaction after (us) |
| ---: | ---: | ---: | ---: | ---: |
| 100 | 7,882,885 | 3,147,993 | 278,063 | 130,887 |
| 500 | 19,648,489 | 18,107,366 | 133,431 | 97,697 |
| 1,000 | 57,537,240 | 48,211,374 | 115,720 | 101,234 |

Large synthetic jumps remain expensive. Investigate variable-height sliver
layout with device profiling before changing scrolling behavior. These numbers
cannot establish the cost of normal scrolling on a device.

## Verification results

- Flutter suite: PASS, 1,544 tests, 11 minutes 28 seconds. The first run exposed
  a stale 2026 year in the passport test. The test now uses the current year.
- Android debug APK: PASS, `flutter build apk --debug --no-pub`.
- Android AVD: booted `ChatNet_API36` read-only and launched the APK in an
  isolated test user with airplane mode enabled. Login rendered. Repeated
  `System UI isn't responding` and `Process system isn't responding` dialogs
  blocked reliable journey testing. The emulator was stopped after testing.
- iOS and physical-device profiling: NOT RUN. Windows host has no iOS simulator.
- Mobile policy checks and frontend i18n check: PASS.
- Flutter analyzer: FAIL under default settings. Baseline and task both report 506
  information-level diagnostics, with no warnings or errors. Comparing diagnostic
  messages, files and rules found zero additions. No lint rules or baselines changed.
