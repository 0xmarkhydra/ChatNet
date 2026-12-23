import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/contact_friend_profile_sheet.dart';

void main() {
  testWidgets('CT-03 profile card keeps identity and existing message action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var messages = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContactFriendProfileSheet(
            person: {'username': 'linh', 'displayName': 'Linh', 'online': true},
            metadata: {'nickname': 'Bạn Linh'},
            api: DemoApi(),
            onMessage: () => messages++,
            onViewProfile: () {},
            onUpdateMetadata: (_) async {},
            onUnfriend: () async {},
            onBlock: () async {},
            onReport: () async {},
          ),
        ),
      ),
    );
    final hero = find.byKey(const ValueKey('friend-profile-hero'));
    final avatar = find.byKey(const ValueKey('friend-profile-avatar'));
    expect(tester.getSize(avatar), const Size.square(76));
    expect(tester.getRect(hero).contains(tester.getCenter(avatar)), isTrue);
    expect(
      find.descendant(of: hero, matching: find.text('Bạn Linh')),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Nhắn tin'));
    await tester.pumpAndSettle();
    expect(messages, 1);
  });

  testWidgets('CT-03 compact profile preserves blocked call state', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Scaffold(
          body: ContactFriendProfileSheet(
            person: {
              'username': 'linh',
              'displayName': 'Tên liên hệ với nội dung đủ dài để xuống dòng',
              'online': true,
              'blockedByMe': true,
            },
            metadata: const {},
            api: DemoApi(),
            onMessage: () {},
            onViewProfile: () {},
            onUpdateMetadata: (_) async {},
            onUnfriend: () async {},
            onBlock: () async {},
            onReport: () async {},
          ),
        ),
      ),
    );
    expect(find.text('Bạn đã chặn người này'), findsOneWidget);
    final call = find.widgetWithIcon(IconButton, LucideIcons.phone);
    expect(tester.widget<IconButton>(call).onPressed, isNull);
    expect(
      tester.getSize(find.byKey(const ValueKey('friend-profile-dialog'))).width,
      lessThanOrEqualTo(288),
    );
  });
}
