import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/profile_qr.dart';
import 'package:soco/call_surface.dart';
import 'package:soco/api.dart';

Future<void> openCompactNearby(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('nav-chat')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-discover')));
  await tester.pumpAndSettle();
  final overview = find.byKey(const ValueKey('explore-compact-all'));
  expect(overview.hitTestable(), findsOneWidget);
  await tester.fling(overview, const Offset(-220, 0), 1000);
  await tester.pumpAndSettle();
  final strip = find.byKey(const ValueKey('explore-horizontal-tabs'));
  await tester.drag(strip, const Offset(-500, 0));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byKey(const ValueKey('explore-tab-recent')).hitTestable(),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('real mobile calls do not show a simulated connection', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showCallSurface(
                context,
                api: Api(),
                conversation: const {},
                video: true,
              ),
              child: const Text('Call'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Call'));
    await tester.pump();
    expect(find.textContaining('chưa được hỗ trợ'), findsOneWidget);
    expect(find.text('Sovo SECURE CALL'), findsNothing);
  });

  testWidgets('demo opens responsive Sovo shell', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('mobile-avatar-rail')), findsOneWidget);
    expect(find.byKey(const ValueKey('shell-global-search')), findsNothing);
    expect(find.byKey(const ValueKey('header-search-open')), findsOneWidget);
    expect(find.byKey(const ValueKey('web-appbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-navigation')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-chat')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-contacts')), findsNothing);
    expect(find.byKey(const ValueKey('header-contacts')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-discover')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-market')), findsNothing);
    expect(find.byKey(const ValueKey('header-explore')), findsNothing);
    expect(find.byKey(const ValueKey('nav-feed')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-profile')), findsOneWidget);
    // Allow pending demo requests to finish independently of dock animations.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  });

  testWidgets('mobile header search opens and closes across primary tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('shell-global-search'));
    for (final entry in [
      ('nav-chat', 'header-search-open', 44.0),
      ('header-contacts', 'contacts-search-open', 44.0),
      ('nav-feed', 'header-search-open', 44.0),
      ('nav-profile', 'header-search-open', 44.0),
    ]) {
      await tester.tap(find.byKey(ValueKey(entry.$1)));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
      final open = find.byKey(ValueKey(entry.$2));
      expect(open.hitTestable(), findsOneWidget);
      expect(tester.getSize(open).height, entry.$3);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(tester.getSize(search).height, 44);
      expect(open, findsNothing);
      await tester.tap(find.byKey(const ValueKey('header-search-close')));
      await tester.pumpAndSettle();
      expect(search, findsNothing);
    }
    // IA-001: the market opens from inside Khám phá.
    await tester.tap(find.byKey(const ValueKey('nav-discover')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('explore-market')));
    await tester.pumpAndSettle();
    // Phones search the market from the header icon, not a fixed field.
    expect(find.byKey(const ValueKey('market-local-search')), findsNothing);
    expect(search, findsNothing);
    expect(find.byKey(const ValueKey('market-header-explore')), findsNothing);
    final marketSearch = find.byKey(const ValueKey('market-header-search'));
    expect(tester.getSize(marketSearch), const Size.square(44));
    await tester.tap(marketSearch);
    await tester.pumpAndSettle();
    expect(tester.getSize(search).height, 44);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-discover')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('explore-compact-search')), findsNothing);
    expect(
      find.byKey(const ValueKey('explore-search')).hitTestable(),
      findsOneWidget,
    );
    expect(search, findsNothing);
    for (var step = 0; step < 3; step++) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('chat header and channel search are on demand at 320 pixels', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('shell-global-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shell-global-search')),
      'Linh',
    );
    await tester.pumpAndSettle();
    expect(find.text('Sovo Design Team'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-channel-search')), findsNothing);
    expect(
      tester.getSize(find.byKey(const ValueKey('channel-search-open'))),
      const Size(42, 42),
    );
    await tester.tap(find.byKey(const ValueKey('channel-search-open')));
    await tester.pumpAndSettle();
    expect(
      tester
          .getSize(find.byKey(const ValueKey('mobile-channel-search')))
          .height,
      44,
    );
    await tester.tap(find.byKey(const ValueKey('channel-search-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-channel-search')), findsNothing);
  });

  testWidgets('desktop keeps web appbar and bottom navigation', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('web-appbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-navigation')), findsOneWidget);
    expect(find.byKey(const ValueKey('web-appbar')), findsOneWidget);
    expect(find.byKey(const ValueKey('connect-action')), findsOneWidget);
    for (var step = 0; step < 3; step++) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('web parity controls stay visible across primary tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('header-contacts')));
    await tester.pumpAndSettle();
    expect(find.text('Bạn bè'), findsWidgets);
    expect(find.text('Lời mời'), findsWidgets);
    final friend = find.byKey(const ValueKey('friend-row-2'));
    for (var step = 0; step < 12; step++) {
      if (friend.evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(friend.hitTestable(), findsOneWidget);
    await tester.tap(find.byType(PopupMenuButton<int>).hitTestable());
    await tester.pumpAndSettle();
    expect(
      find.widgetWithText(PopupMenuItem<int>, 'Nhóm chat'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    // Contacts uses the shared header search rather than a duplicate input.
    expect(find.byKey(const ValueKey('friends-local-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('shell-global-search'));
    expect(search, findsOneWidget);
    await tester.enterText(search, 'không có ai');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-composer-open')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('feed-composer-open')));
    await tester.pumpAndSettle();
    // The compact composer exposes labeled action chips.
    final tag = find.text('Gắn thẻ');
    final location = find.text('Vị trí');
    expect(tag.hitTestable(), findsOneWidget);
    expect(location.hitTestable(), findsOneWidget);
    await tester.tap(tag);
    await tester.pumpAndSettle();
    expect(find.text('Gắn thẻ bạn bè'), findsOneWidget);
    await tester.tap(find.text('Xong'));
    await tester.pumpAndSettle();
    await tester.tap(location);
    await tester.pumpAndSettle();
    expect(find.text('Gắn thẻ vị trí'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Đóng').last);
    await tester.pumpAndSettle();

    await openCompactNearby(tester);
    expect(
      find.byKey(const ValueKey('explore-nearby-scanner')),
      findsOneWidget,
    );
    expect(find.text('5 km'), findsOneWidget);
    expect(find.text('Bật và tìm người').hitTestable(), findsOneWidget);
    // Explore overview searches from its header icon, like every tab.
    final tabs = find.byKey(const ValueKey('explore-horizontal-tabs'));
    await tester.drag(tabs, const Offset(500, 0));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('explore-tab-all')).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('explore-compact-search')), findsNothing);
    expect(
      find.byKey(const ValueKey('explore-search')).hitTestable(),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('shell-global-search')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('open chat survives mobile to tablet resize', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-channel-picker')), findsOneWidget);
    expect(find.byKey(const ValueKey('mobile-channel-search')), findsNothing);
    expect(find.byKey(const ValueKey('channel-search-open')), findsOneWidget);
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Sẵn sàng!'), findsOneWidget);
    expect(find.byKey(const ValueKey('web-appbar')), findsNothing);
    expect(find.byKey(const ValueKey('bottom-navigation')), findsNothing);
    tester.view.physicalSize = const Size(900, 1100);
    await tester.pumpAndSettle();

    expect(find.textContaining('Sẵn sàng!'), findsOneWidget);
    expect(find.byTooltip('Gọi video'), findsOneWidget);
  });

  testWidgets('contact message opens matching conversation', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('header-contacts')));
    await tester.pumpAndSettle();
    final friend = find.byKey(const ValueKey('friend-row-2'));
    for (var step = 0; step < 12; step++) {
      if (friend.evaluate().isNotEmpty) break;
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(friend.hitTestable(), findsOneWidget);
    await tester.tap(friend);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('friend-profile-content')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Nhắn tin'));
    await tester.pumpAndSettle();

    expect(find.text('Linh Nguyễn'), findsWidgets);
    expect(find.textContaining('Bản dịch minh họa.'), findsOneWidget);
    expect(find.text('Hiện bản gốc'), findsNothing);
    await tester.longPress(find.textContaining('Bản dịch minh họa.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('message-context-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('message-context-translate')));
    await tester.pumpAndSettle();
    expect(find.text('Mình vừa cập nhật bảng màu mới.'), findsOneWidget);
    expect(find.textContaining('Bản dịch minh họa.'), findsNothing);
    await tester.longPress(find.text('Mình vừa cập nhật bảng màu mới.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('message-context-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('message-context-translate')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Bản dịch minh họa.'), findsOneWidget);
    expect(find.text('Hai bạn đã là bạn bè'), findsNothing);
  });

  testWidgets('mobile chat exposes translation and shared content actions', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat-more-actions')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-translation-action')), findsNothing);
    expect(
      find.byWidgetPredicate((widget) {
        final key = widget.key;
        return key is ValueKey<String> &&
            key.value.startsWith('conversation-day-divider-');
      }),
      findsWidgets,
    );
    expect(
      find.byKey(const ValueKey('global-interpretation-shortcut')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dịch AI'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('chat-auto-translate')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat-translation-language')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('chat-auto-translate')));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(16, 180));
    await tester.pumpAndSettle();
    expect(find.text('Mình vừa cập nhật bảng màu mới.'), findsOneWidget);
    expect(find.textContaining('Bản dịch minh họa.'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    expect(find.text('File phương tiện'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('chat-info-panel'))),
      const Size(350, 844),
    );
    expect(
      tester.getSize(find.byKey(const ValueKey('chat-info-avatar'))),
      const Size(92, 92),
    );
    expect(
      find.byKey(const ValueKey('chat-info-shared-preview')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('chat-info-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-info-panel')), findsNothing);
  });

  testWidgets('message long press supports copy', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async => null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    await tester.longPress(find.textContaining('Bản dịch minh họa.'));
    await tester.pumpAndSettle();

    expect(find.text('Sao chép'), findsOneWidget);
    await tester.tap(find.text('Sao chép'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Đã sao chép tin nhắn.'), findsOneWidget);
  });

  testWidgets('mobile inbox offers conversation filters', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-avatar-rail')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-folder-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-folder-unread')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-folder-groups')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mobile-chat-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Phân loại'), findsNothing);
    expect(find.text('Quản lý thư mục'), findsOneWidget);
    await tester.tapAt(const Offset(380, 650));
    await tester.pumpAndSettle();
    final direct = find.byKey(const ValueKey('rail-room-2'));
    expect(direct.hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-folder-groups')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('rail-room-1')).hitTestable(),
      findsOneWidget,
    );
    // The independent avatar strip may still show a person's display name.
    expect(direct, findsNothing);
  });

  testWidgets('nearby places has offline demo results', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await openCompactNearby(tester);
    await tester.tap(find.text('Địa điểm'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dùng vị trí hiện tại'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Bếp Nhà Sài Gòn'), findsOneWidget);
    expect(find.textContaining('OpenStreetMap'), findsWidgets);
  });

  testWidgets('video call opens complete demo surface', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Gọi video'));
    await tester.pump(const Duration(milliseconds: 200));

    expect(find.text('Sovo SECURE CALL'), findsOneWidget);
    expect(find.text('Tắt mic'), findsOneWidget);
    expect(find.text('Tắt camera'), findsOneWidget);
    final hangUp = find.widgetWithIcon(IconButton, Icons.call_end_rounded);
    expect(hangUp.hitTestable(), findsOneWidget);
    await tester.tap(hangUp);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('call-control-dock')), findsNothing);
    for (var step = 0; step < 3; step++) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('tablet notification button opens preferences and activity', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(834, 1112);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Thông báo'));
    await tester.pumpAndSettle();

    // The PWA-aligned notification sheet now shows real activity rather than
    // the legacy notification-preferences mock.
    expect(
      find.byKey(const ValueKey('notification-filter-all')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('notification-filter-unread')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('notification-filter-mentions')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('notification-chat:2')), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-friend:5')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notification-mention:60')),
      findsOneWidget,
    );
    // The sheet refreshes the demo activity after opening.
    for (var step = 0; step < 3; step++) {
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
    }
  });

  testWidgets('profile QR dialog renders without camera startup', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('QR của tôi'));
    await tester.pumpAndSettle();

    expect(find.text('Kết nối bằng QR'), findsOneWidget);
    expect(find.text('QR của tôi'), findsOneWidget);
    expect(find.text('Sao chép link hồ sơ'), findsOneWidget);
  });

  testWidgets('profile language picker filters catalog', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-settings-open')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ngôn ngữ ứng dụng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ngôn ngữ ứng dụng'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ja');
    await tester.pumpAndSettle();

    expect(find.text('日本語'), findsOneWidget);
    expect(find.text('Việt Nam'), findsNothing);
  });

  testWidgets('app language preference updates visible UI bundle', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final api = DemoApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-settings-open')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ngôn ngữ ứng dụng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ngôn ngữ ứng dụng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();

    expect(api.preferences['appLocale'], 'en');
    expect(find.byKey(const ValueKey('profile-back')), findsOneWidget);
    expect(find.text('App language'), findsOneWidget);
    expect(find.text('Log out'), findsOneWidget);
  });

  test('profile QR validates same-origin connect links', () {
    final origin = Uri.parse(Api.siteUrl);
    final link = origin.replace(queryParameters: {'connect': 'linh.nguyen'});
    expect(profileFromQr(link.toString(), 'me'), 'linh.nguyen');

    final wrongScheme = link.scheme == 'https' ? 'http' : 'https';
    final wrongPort = link.port == 65535 ? 65534 : 65535;
    final rejected = [
      link.replace(scheme: wrongScheme, port: link.port),
      link.replace(host: 'other-origin.invalid'),
      link.replace(port: wrongPort),
      link.replace(userInfo: 'fixture'),
      link.replace(query: 'connect=linh.nguyen&connect=another.user'),
      link.replace(queryParameters: {'connect': 'ME'}),
    ];
    for (final wrongLink in rejected) {
      expect(
        () => profileFromQr(wrongLink.toString(), 'me'),
        throwsFormatException,
        reason: wrongLink.toString(),
      );
    }
  });
}
