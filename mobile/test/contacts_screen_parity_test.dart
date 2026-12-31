import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/api.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/demo.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/core/api/entity_store.dart';
import 'package:soco/features/contacts/data/live_contacts_repository.dart';
import 'package:soco/features/contacts/state/entity_store_providers.dart';
import 'package:soco/widgets.dart';
import 'package:soco/presentation/friend_list_presenter.dart';

Future<void> openContacts(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-contacts')));
  await tester.pumpAndSettle();
  final friend = find.byKey(const ValueKey('friend-row-2'));
  // The directory awaits friends, suggestions, invitations and metadata.
  for (var step = 0; step < 12 && friend.evaluate().isEmpty; step++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(friend, findsOneWidget);
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pumpAndSettle();
}

Future<void> selectContactSection(WidgetTester tester, int index) async {
  const moreLabels = {
    1: 'Nhóm chat',
    3: 'Cuộc gọi',
    4: 'Khám phá',
    5: 'Dịch AI',
  };
  if (moreLabels.containsKey(index)) {
    final more = find.byWidgetPredicate(
      (widget) => widget is PopupMenuButton<int> && widget.tooltip == 'Thêm',
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    final option = find.widgetWithText(PopupMenuItem<int>, moreLabels[index]!);
    expect(option.hitTestable(), findsOneWidget);
    await tester.tap(option);
  } else {
    final segment = find.byKey(ValueKey('contacts-tab-$index'));
    expect(segment.hitTestable(), findsOneWidget);
    await tester.tap(segment);
  }
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pumpAndSettle();
}

class _IsolatedInvitesApi extends DemoApi {
  int invitationGets = 0;
  int friendWrites = 0;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final route = Uri.parse(path).path;
    if (route == '/api/friends/requests' && method == 'GET') {
      invitationGets++;
      if (invitationGets == 1) throw StateError('fixture-only invite failure');
    }
    if (method != 'GET' && route.startsWith('/api/friends/')) friendWrites++;
    return super.request(method, path, body);
  }
}

class _NormalizedPresenceFixtureApi extends Api {
  _NormalizedPresenceFixtureApi(this.now);
  final DateTime Function() now;
  final paths = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    paths.add(path);
    if (path.startsWith('/api/v1/entities/contacts?')) {
      return {
        'schema': 'chatnet.entities.v1',
        'object': {
          'user': {
            '4': {
              'id': 4,
              'version': 1,
              'username': 'fixture',
              'displayName': 'Fixture',
            },
          },
          'contact': {
            '4': {'id': 4, 'version': 1, 'nickname': '', 'favorite': false},
          },
        },
        'has': {
          'contact:all': [4],
        },
        'state': {
          'presence:4': {
            'online': true,
            'expiresAt': now()
                .add(const Duration(seconds: 4))
                .toIso8601String(),
          },
        },
        'meta': {
          'revisions': {'contact:all': 1},
          'hasMore': false,
        },
      };
    }
    return <Json>[];
  }
}

void main() {
  for (final disposeEarly in [false, true]) {
    testWidgets(
      disposeEarly
          ? 'unmount cancels the outstanding normalized presence deadline'
          : 'normalized presence deadline updates the visible directory locally',
      (tester) async {
        final clock = tester.binding.clock;
        final api = _NormalizedPresenceFixtureApi(clock.now);
        final store = EntityStore();
        final live = LiveContactsRepository(api, store, now: clock.now);
        addTearDown(api.dispose);
        addTearDown(store.dispose);
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiProvider.overrideWithValue(api),
              liveContactsRepositoryProvider.overrideWithValue(live),
              sessionEventsProvider.overrideWithValue(
                const Stream<Json>.empty(),
              ),
            ],
            child: MaterialApp(
              home: Scaffold(
                body: ContactsScreen(
                  api: api,
                  query: '',
                  onOpenConversation: (_) {},
                  onAddFriend: () {},
                  onCreateGroup: () {},
                  onScanQr: () {},
                ),
              ),
            ),
          ),
        );
        final row = find.byKey(const ValueKey('friend-row-4'));
        for (var step = 0; step < 10 && row.evaluate().isEmpty; step++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(row, findsOneWidget);
        final avatar = find.descendant(
          of: row,
          matching: find.byType(UserAvatar),
        );
        expect(tester.widget<UserAvatar>(avatar).online, isTrue);
        final calls = api.paths.length;
        final remaining = live.timeUntilPresenceExpiry!;
        if (disposeEarly) {
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
          // The test framework verifies that disposal leaves no pending timer.
          expect(api.paths.length, calls);
          return;
        }
        await tester.pump(remaining - const Duration(milliseconds: 1));
        expect(tester.widget<UserAvatar>(avatar).online, isTrue);
        await tester.pump(const Duration(milliseconds: 1));
        expect(tester.widget<UserAvatar>(avatar).online, isFalse);
        expect(api.paths.length, calls);
        expect(store.getRevision('contact:all'), 1);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      },
    );
  }

  testWidgets('friends controls slide while both tabs stay usable', (
    tester,
  ) async {
    final api = DemoApi();
    addTearDown(api.dispose);
    for (var i = 0; i < 40; i++) {
      api.friends.add({
        ...api.friends.first,
        'id': 1000 + i,
        'name': 'Zed $i',
        'displayName': 'Zed $i',
        'username': 'zed$i',
        'online': false,
      });
    }
    await openContacts(tester, api);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    final list = find.byKey(const ValueKey('contacts-friends-scroll'));
    final search = find.byKey(const ValueKey('contacts-search-open'));
    final friends = find.byKey(const ValueKey('contacts-tab-0'));
    final invites = find.byKey(const ValueKey('contacts-tab-2'));
    final start = tester.getTopLeft(search).dy;
    final dock = find.byKey(const ValueKey('nav-contacts')).hitTestable();
    expect(dock, findsOneWidget);
    await tester.drag(list, const Offset(0, -240));
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final middle = tester.getTopLeft(search).dy;
    expect(middle, lessThan(start));
    expect(friends.hitTestable(), findsOneWidget);
    expect(invites.hitTestable(), findsOneWidget);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getTopLeft(search).dy, lessThan(middle));
    expect(search.hitTestable(), findsNothing);
    expect(friends.hitTestable(), findsOneWidget);
    expect(invites.hitTestable(), findsOneWidget);
    // Only the header hides; the dock stays put.
    expect(dock, findsOneWidget);
    // The header returns at the top of the list.
    await tester.drag(list, const Offset(0, 4000));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.getTopLeft(search).dy, closeTo(start, 0.1));
    expect(dock, findsOneWidget);
    await tester.drag(list, const Offset(0, -240));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(invites);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('invitation-sent')), findsOneWidget);
    await tester.tap(friends);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(list, findsOneWidget);
  });

  testWidgets('Contacts stay usable when invitations need a retry', (
    tester,
  ) async {
    final api = _IsolatedInvitesApi();
    addTearDown(api.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Scaffold(
            body: ContactsScreen(
              api: api,
              query: '',
              onOpenConversation: (_) {},
              onAddFriend: () {},
              onCreateGroup: () {},
              onScanQr: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final friend = find.byKey(const ValueKey('friend-row-2'));
    for (var step = 0; step < 12 && friend.evaluate().isEmpty; step++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(friend, findsOneWidget);
    expect(api.invitationGets, 1);
    await selectContactSection(tester, 2);
    final retry = find.byKey(const ValueKey('invitations-retry'));
    expect(retry.hitTestable(), findsOneWidget);
    expect(find.text('fixture-only invite failure'), findsNothing);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(retry, findsNothing);
    expect(api.invitationGets, 2);
    expect(api.friendWrites, 0);
    expect(
      find.byKey(const ValueKey('contacts-invitation-panel')),
      findsOneWidget,
    );
  });

  testWidgets(
    'DM-02 invitations use OLED panels without changing the selected list',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({'soco.theme.dark': '1'});
      addTearDown(() {
        FlutterSecureStorage.setMockInitialValues({});
        appearanceNotifier.value = SocoAppearance.light;
        darkModeNotifier.value = false;
      });
      final api = DemoApi();
      await openContacts(tester, api);
      await selectContactSection(tester, 2);
      final panel = tester.widget<Container>(
        find.byKey(const ValueKey('contacts-invitation-panel')),
      );
      final decoration = panel.decoration! as BoxDecoration;
      expect(decoration.color, SovoDark.surface);
      expect((decoration.border! as Border).top.color, SovoDark.line);
      final selected = find.descendant(
        of: find.byKey(const ValueKey('invitation-incoming')),
        matching: find.byType(AnimatedContainer),
      );
      expect(
        (tester.widget<AnimatedContainer>(selected).decoration!
                as BoxDecoration)
            .color,
        SovoDark.surface,
      );
      await tester.tap(find.byKey(const ValueKey('invitation-sent')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('contacts-invitation-panel')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('contacts-own-qr')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('invitation-qr')));
      await tester.pumpAndSettle();
      final qr = find.byKey(const ValueKey('contacts-own-qr'));
      expect(qr, findsOneWidget);
      expect(tester.widget<QrImageView>(qr).backgroundColor, Colors.white);
      final shell = tester.widget<Container>(
        find.byKey(const ValueKey('contacts-own-qr-section')),
      );
      expect((shell.decoration! as BoxDecoration).color, SovoDark.surface);
      final mat = tester.widget<Container>(
        find.byKey(const ValueKey('contacts-own-qr-mat')),
      );
      expect((mat.decoration! as BoxDecoration).color, Colors.white);
      expect(mat.padding, const EdgeInsets.all(10));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('FigCraft contact rows preserve actions and fit at 390 px', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    // The shell can settle before DemoApi has returned the contacts.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('friend-row-2'));
    expect(find.byKey(const ValueKey('contacts-search-open')), findsOneWidget);
    expect(tester.getSize(row), const Size(358, 64));
    for (final action in ['chat', 'call']) {
      expect(
        tester.getSize(find.byKey(ValueKey('friend-$action-2'))),
        const Size.square(44),
      );
    }
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-profile-page')), findsOneWidget);
  });

  testWidgets('mobile contacts keeps compact rows and search controls', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    final tab = find.byKey(const ValueKey('contacts-tab-0'));
    expect(find.byKey(const ValueKey('contacts-online-all')), findsNothing);
    expect(find.textContaining('Đang hoạt động ('), findsNothing);
    expect(find.text('Thêm tin'), findsNothing);
    final row = find.byKey(const ValueKey('friend-row-2'));
    final add = find.byKey(const ValueKey('contacts-add-friend'));
    expect(tester.getSize(tab).height, 30);
    expect(
      tester
          .getSize(find.ancestor(of: tab, matching: find.byType(InkWell)).first)
          .height,
      36,
    );
    expect(tester.getSize(row), const Size(358, 64));
    expect(tester.getSize(add), const Size.square(44));
    expect(find.byKey(const ValueKey('friends-local-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('shell-global-search'));
    expect(tester.getSize(search).height, lessThanOrEqualTo(48));
    await tester.enterText(search, 'hoang');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'hoang');
    expect(
      tester.widget<ContactsScreen>(find.byType(ContactsScreen)).query,
      'hoang',
    );
    expect(row, findsNothing);
    expect(find.byKey(const ValueKey('contact-search-4')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('online and favorite filters preserve PWA server order', () {
    final people = [
      <String, dynamic>{
        'displayName': 'Z',
        'username': 'z',
        'online': true,
        'favorite': true,
      },
      <String, dynamic>{
        'displayName': 'A',
        'username': 'a',
        'online': true,
        'favorite': true,
      },
    ];
    expect(filterFriends(people, filter: FriendListFilter.online), people);
    expect(filterFriends(people, filter: FriendListFilter.favorites), people);
    expect(filterFriends(people), people.reversed.toList());
  });

  testWidgets('contacts subpages omit redundant page headers', (tester) async {
    await openContacts(tester, DemoApi());
    final headers = [
      'Danh sách bạn bè',
      'Danh sách nhóm',
      'Lời mời kết bạn',
      'Lịch sử cuộc gọi',
      'Kết nối, trò chuyện và gọi cho mọi người',
      'Dịch AI cuộc gọi',
    ];
    for (var tab = 0; tab < 6; tab++) {
      if ([0, 2].contains(tab) &&
          find.byKey(ValueKey('contacts-tab-$tab')).evaluate().isEmpty) {
        // A secondary page replaces the compact segments with Back.
        await tester.tap(find.byTooltip('Quay lại'));
        await tester.pumpAndSettle();
      }
      await selectContactSection(tester, tab);
      if (tab == 5) {
        // Demo settings load can be scheduled after the route transition.
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
      }
      for (final header in headers) {
        // Discovery intentionally retains its invitation section heading.
        if (tab == 4 && header == 'Lời mời kết bạn') continue;
        expect(find.text(header), findsNothing, reason: 'tab $tab: $header');
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('friend profile opens a full page', (tester) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Xem trang cá nhân'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('friend-profile-page'))),
      tester.view.physicalSize / tester.view.devicePixelRatio,
    );
  });
  testWidgets('PWA contacts navigation shows incoming invitation badge', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    final badge = find.byKey(const ValueKey('contacts-invitation-count'));
    expect(badge, findsOneWidget);
    expect(
      find.descendant(of: badge, matching: find.text('1')),
      findsOneWidget,
    );
  });

  testWidgets('DM-02 group directory keeps readable palette without dialing', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'soco.theme.dark': '1'});
    addTearDown(() {
      FlutterSecureStorage.setMockInitialValues({});
      appearanceNotifier.value = SocoAppearance.light;
      darkModeNotifier.value = false;
    });
    final api = DemoApi()..stories.clear();
    addTearDown(api.dispose);
    await openContacts(tester, api);
    await selectContactSection(tester, 1);
    final groups = find.byKey(const ValueKey('contacts-group-directory-panel'));
    final surface =
        tester.widget<Container>(groups).decoration! as BoxDecoration;
    expect(surface.color, SovoDark.surface);
    expect((surface.border! as Border).top.color, SovoDark.line);
    final row = tester.widget<ListTile>(
      find.byKey(const ValueKey('contacts-group-directory-row-1')),
    );
    expect((row.subtitle! as Text).style!.color, SovoDark.text2);
    final audio = find.byKey(const ValueKey('contact-group-call-1-audio'));
    final button = tester.widget<IconButton>(audio);
    expect(
      button.style!.foregroundColor!.resolve(<WidgetState>{}),
      SovoDark.accent,
    );
    expect(button.onPressed, isNotNull);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('group directory exposes voice and video shortcuts', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 1);
    final voice = find.byKey(const ValueKey('contact-group-call-1-audio'));
    final video = find.byKey(const ValueKey('contact-group-call-1-video'));
    expect(find.textContaining('Nhóm của bạn ·'), findsOneWidget);
    expect(voice, findsOneWidget);
    expect(video, findsOneWidget);
    expect(tester.widget<IconButton>(voice).onPressed, isNotNull);
    expect(tester.widget<IconButton>(video).onPressed, isNotNull);
  });

  testWidgets('mobile directory opens AI call settings from the More menu', (
    tester,
  ) async {
    await openContacts(tester, DemoApi()..stories.clear());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
    for (final tab in [0, 2]) {
      expect(find.byKey(ValueKey('contacts-tab-$tab')), findsOneWidget);
    }
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is PopupMenuButton<int> && w.tooltip == 'Thêm',
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Nhóm chat', 'Cuộc gọi', 'Khám phá', 'Dịch AI']) {
      expect(find.widgetWithText(PopupMenuItem<int>, label), findsOneWidget);
    }
    await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Dịch AI'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('call-translation-screen')),
      findsOneWidget,
    );
    expect(find.text('Dịch thời gian thực'), findsOneWidget);
    expect(find.text('Chế độ phụ đề'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-translation-save')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Xem trước phụ đề'),
      250,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('call-translation-screen')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Xem trước phụ đề'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('Live interpretation is no longer a Contacts tab', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    expect(find.byKey(const ValueKey('contacts-tab-6')), findsNothing);
    expect(
      find.byKey(const ValueKey('ambient-interpretation-screen')),
      findsNothing,
    );
  });

  testWidgets(
    'tap friend opens icon-only contact profile, never jumps to chat',
    (tester) async {
      await openContacts(tester, DemoApi());
      await tester.tap(find.byKey(const ValueKey('friend-row-2')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('friend-profile-content')),
        findsOneWidget,
      );
      expect(find.byTooltip('Nhắn tin'), findsOneWidget);
      expect(find.byTooltip('Gọi thoại'), findsOneWidget);
      expect(find.text('Đặt biệt danh'), findsOneWidget);
      expect(find.text('Ghim'), findsOneWidget);
      expect(find.text('Chặn'), findsOneWidget);
      expect(find.text('Báo cáo tài khoản'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Hủy kết bạn'),
        180,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('friend-profile-content')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Hủy kết bạn'), findsOneWidget);
      expect(find.byKey(const ValueKey('mobile-avatar-rail')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('friend-profile-close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('friend-profile-content')),
        findsNothing,
      );
    },
  );

  testWidgets('nickname saves to server and favorite filter uses metadata', (
    tester,
  ) async {
    final api = DemoApi();
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Đặt biệt danh'));
    await tester.tap(find.text('Đặt biệt danh'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('contact-edit-nickname')),
      'Bạn Linh',
    );
    await tester.tap(find.text('Lưu').last);
    await tester.pumpAndSettle();
    expect(api.contactMetadata[2]?['nickname'], 'Bạn Linh');
    // Once in the list and once on the flight path above it.
    expect(find.text('Bạn Linh'), findsNWidgets(2));

    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ghim'));
    await tester.pumpAndSettle();
    expect(api.contactMetadata[2]?['favorite'], isTrue);
    // Favorites filtering is exposed by the wide directory, not the mobile header.
    tester.view.physicalSize = const Size(1024, 844);
    await tester.pumpAndSettle();
    final favorites = find.widgetWithText(TextButton, 'Yêu thích');
    expect(favorites.hitTestable(), findsOneWidget);
    await tester.tap(favorites);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-3')), findsNothing);
  });

  testWidgets('invitation subpage has incoming, sent, QR, and own QR card', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 2);
    expect(
      find.byKey(const ValueKey('friend-invitation-screen')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('invitation-incoming')), findsOneWidget);
    expect(find.byKey(const ValueKey('contacts-own-qr')), findsNothing);
    expect(find.byKey(const ValueKey('invitation-sent')), findsOneWidget);
    expect(find.byKey(const ValueKey('invitation-qr')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invitation-sent')));
    await tester.pumpAndSettle();
    expect(find.text('Đã gửi'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('invitation-qr')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('contacts-own-qr')), findsOneWidget);
    expect(find.byKey(const ValueKey('invitations-scan-qr')), findsOneWidget);
    expect(find.byKey(const ValueKey('contacts-copy-qr-link')), findsOneWidget);
  });

  testWidgets('friend discovery has stats and invitation summary', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 4);
    expect(
      find.byKey(const ValueKey('contacts-discovery-stats')),
      findsOneWidget,
    );
    expect(find.text('Gợi ý kết nối hiện có'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('discover-open-invitations')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('discover-open-invitations')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('friend-invitation-screen')),
      findsOneWidget,
    );
  });

  testWidgets('Contacts search resets on subpage change and filters Groups', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    final compactSearch = find.byKey(const ValueKey('shell-global-search'));
    await tester.enterText(compactSearch, 'không có ai');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);

    // The open search covers the header actions.
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    await selectContactSection(tester, 1);
    expect(compactSearch, findsNothing);
    expect(find.byKey(const ValueKey('contacts-group-search')), findsNothing);
    expect(
      find.byKey(const ValueKey('contacts-groups-screen')),
      findsOneWidget,
    );
    expect(find.text('Sovo Design Team'), findsOneWidget);

    // The wide shell offers a shared search while the Groups page is active.
    tester.view.physicalSize = const Size(1024, 844);
    await tester.pumpAndSettle();
    final search = find.descendant(
      of: find.byKey(const ValueKey('web-appbar')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tester.enterText(search, 'không có nhóm nào');
    await tester.pumpAndSettle();
    expect(find.text('Sovo Design Team'), findsNothing);
    expect(find.text('Không có kết quả phù hợp'), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);
  });

  testWidgets('call history shows mobile stats and filters from wide search', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 3);
    expect(find.byKey(const ValueKey('calls-statistics')), findsOneWidget);
    expect(find.text('Tháng này'), findsOneWidget);
    expect(find.text('Gần nhất'), findsOneWidget);
    expect(find.text('Gọi nhỡ'), findsWidgets);
    expect(find.byKey(const ValueKey('calls-local-search')), findsNothing);

    tester.view.physicalSize = const Size(1024, 844);
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('web-appbar'));
    final search = find.descendant(
      of: header,
      matching: find.byType(TextField),
    );
    await tester.enterText(search, 'không có ai');
    await tester.pumpAndSettle();
    expect(find.text('Không có kết quả phù hợp'), findsOneWidget);
    expect(find.text('Mở danh bạ'), findsOneWidget);
    await tester.tap(
      find.descendant(of: header, matching: find.byIcon(LucideIcons.x)),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('call-history-row-demo-call-1')),
      findsOneWidget,
    );
  });

  testWidgets('tapping a call opens a centered PWA popup', (tester) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 3);
    final row = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListTile &&
              widget.key is ValueKey<String> &&
              (widget.key as ValueKey<String>).value.startsWith(
                'call-history-row-',
              ),
        )
        .first;
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey('call-details-dialog'));
    expect(dialog, findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.getSize(dialog).width, lessThanOrEqualTo(354));
    expect(tester.getCenter(dialog), const Offset(195, 422));
    expect(find.text('Chi tiết cuộc gọi'), findsOneWidget);
    expect(find.text('Thời điểm bắt đầu'), findsOneWidget);
    expect(find.text('Thời lượng'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-audio')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-video')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-chat')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('call-details-close')));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });
}
